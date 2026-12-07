import {
  AudioCommandResponseSchema,
  AudioStateSchema,
  type AudioCommand,
  type AudioState,
} from "@/lib/contracts";
import { apiGet, apiSend, errorMessage } from "./api";
import { createOverlay } from "./overlay";
import { createThrottle } from "./throttle";
import { browserVisibility, type VisibilityEnv } from "./visibility";

const STREAM_URL = "/api/audio/stream";
const FALLBACK_POLL_MS = 3_000;
const STREAM_RETRY_MS = 30_000;
const VOLUME_SEND_INTERVAL_MS = 250;
const ACTION_ERROR_MS = 6_000;
const KEY = "audio";

type AudioDraft = Pick<AudioState, "playing" | "masterVolume">;

export type AudioViewState = {
  readonly status: "loading" | "ready" | "error";
  readonly data: AudioState | null;
  readonly error: string | null;
  readonly actionError: string | null;
  /** Horloge locale (performance.now) a la reception de l'etat, pour faire avancer la progression entre deux etats. */
  readonly receivedAt: number | null;
  readonly transport: "stream" | "polling" | "idle";
};

export const AUDIO_LOADING_STATE: AudioViewState = Object.freeze({
  status: "loading",
  data: null,
  error: null,
  actionError: null,
  receivedAt: null,
  transport: "idle",
});

export type AudioStore = {
  subscribe(listener: () => void): () => void;
  getState(): AudioViewState;
  refresh(): Promise<void>;
  togglePlay(): void;
  next(): void;
  previous(): void;
  setVolume(volume: number): void;
  commitVolume(): void;
};

type StreamHandle = { close(): void };

type AudioDeps = {
  loadState(): Promise<AudioState>;
  sendCommand(command: AudioCommand): Promise<AudioState>;
  /** Ouvre le flux d'etats. Renvoie null si le navigateur ne sait pas le faire. */
  openStream(handlers: { onState(state: AudioState): void; onOpen(): void; onError(): void }): StreamHandle | null;
  visibility?: VisibilityEnv;
  now?: () => number;
};

export function createAudioStore(deps: AudioDeps): AudioStore {
  const visibility = deps.visibility ?? browserVisibility;
  const now = deps.now ?? (() => performance.now());
  const overlay = createOverlay<AudioDraft>();
  const listeners = new Set<() => void>();
  let server: AudioState | null = null;
  let receivedAt: number | null = null;
  let loadError: string | null = null;
  let actionError: string | null = null;
  let transport: AudioViewState["transport"] = "idle";
  let view: AudioViewState = AUDIO_LOADING_STATE;
  let stream: StreamHandle | null = null;
  let streamToken: object | null = null;
  let pollTimer: ReturnType<typeof setTimeout> | null = null;
  let retryTimer: ReturnType<typeof setTimeout> | null = null;
  let errorTimer: ReturnType<typeof setTimeout> | null = null;
  let stopWatching: (() => void) | null = null;
  let running = false;
  let loading = true;

  function emit() {
    const draft = overlay.get(KEY);
    view = {
      status: server !== null ? "ready" : loading ? "loading" : "error",
      data: server !== null && draft !== undefined ? { ...server, ...draft } : server,
      error: loadError,
      actionError,
      receivedAt,
      transport,
    };
    for (const listener of [...listeners]) listener();
  }

  function accept(state: AudioState) {
    server = state;
    receivedAt = now();
    loadError = null;
    loading = false;
    emit();
  }

  function fail(message: string) {
    actionError = message;
    if (errorTimer !== null) clearTimeout(errorTimer);
    errorTimer = setTimeout(() => {
      actionError = null;
      errorTimer = null;
      emit();
    }, ACTION_ERROR_MS);
  }

  async function pull() {
    try {
      accept(await deps.loadState());
    } catch (error) {
      loadError = errorMessage(error);
      loading = false;
      emit();
    }
  }

  function stopPolling() {
    if (pollTimer !== null) clearTimeout(pollTimer);
    pollTimer = null;
  }

  function startPolling() {
    if (pollTimer !== null || !running) return;
    transport = "polling";
    const tick = async () => {
      await pull();
      if (running && transport === "polling") pollTimer = setTimeout(() => void tick(), FALLBACK_POLL_MS);
      else pollTimer = null;
    };
    pollTimer = setTimeout(() => void tick(), FALLBACK_POLL_MS);
    emit();
  }

  function closeStream() {
    streamToken = null;
    stream?.close();
    stream = null;
  }

  function connect() {
    if (!running) return;
    if (retryTimer !== null) clearTimeout(retryTimer);
    retryTimer = null;
    closeStream();
    const token = {};
    streamToken = token;
    stream = deps.openStream({
      onOpen() {
        if (streamToken !== token) return;
        transport = "stream";
        stopPolling();
        emit();
      },
      onState(state) {
        if (streamToken !== token) return;
        if (transport !== "stream") {
          transport = "stream";
          stopPolling();
        }
        accept(state);
      },
      onError() {
        if (streamToken !== token) return;
        closeStream();
        startPolling();
        retryTimer = setTimeout(connect, STREAM_RETRY_MS);
      },
    });
    if (stream === null && streamToken === token) startPolling();
  }

  function start() {
    if (running || visibility.isHidden()) return;
    running = true;
    connect();
    void pull();
  }

  function stop() {
    running = false;
    closeStream();
    stopPolling();
    if (retryTimer !== null) clearTimeout(retryTimer);
    retryTimer = null;
    transport = "idle";
  }

  /** seq : numero de la modification optimiste liee a cette commande, ou null si elle n'en a pas. */
  async function send(command: AudioCommand, seq: number | null) {
    try {
      const state = await deps.sendCommand(command);
      if (seq !== null) overlay.settle(KEY, seq);
      accept(state);
    } catch {
      if (seq !== null && !overlay.settle(KEY, seq)) return;
      fail("Le Mac n'a pas répondu.");
      emit();
    }
  }

  const volumeThrottle = createThrottle<number>(
    (volume) => void send({ type: "setMasterVolume", volume }, overlay.latest(KEY) ?? null),
    VOLUME_SEND_INTERVAL_MS,
  );

  return {
    subscribe(listener) {
      listeners.add(listener);
      if (listeners.size === 1) {
        stopWatching = visibility.onChange(() => (visibility.isHidden() ? stop() : start()));
        start();
      }
      return () => {
        listeners.delete(listener);
        if (listeners.size === 0) {
          stop();
          stopWatching?.();
          stopWatching = null;
        }
      };
    },
    getState: () => view,
    async refresh() {
      if (server === null) {
        loading = true;
        loadError = null;
        emit();
      }
      if (running && stream === null) connect();
      await pull();
    },
    togglePlay() {
      if (view.data === null) return;
      const playing = !view.data.playing;
      const seq = overlay.apply(KEY, { playing });
      emit();
      void send({ type: playing ? "play" : "pause" }, seq);
    },
    next: () => void send({ type: "next" }, null),
    previous: () => void send({ type: "previous" }, null),
    setVolume(volume) {
      const value = Math.min(100, Math.max(0, Math.round(volume)));
      overlay.apply(KEY, { masterVolume: value });
      emit();
      volumeThrottle.call(value);
    },
    commitVolume: () => volumeThrottle.flush(),
  };
}

function openEventStream(handlers: Parameters<AudioDeps["openStream"]>[0]): StreamHandle | null {
  if (typeof EventSource === "undefined") return null;
  const source = new EventSource(STREAM_URL);
  source.addEventListener("open", () => handlers.onOpen());
  source.addEventListener("state", (event) => {
    try {
      const parsed = AudioStateSchema.safeParse(JSON.parse((event as MessageEvent<string>).data));
      if (parsed.success) handlers.onState(parsed.data);
    } catch {
      // Un evenement illisible est ignore : l'etat suivant le remplacera.
    }
  });
  source.addEventListener("error", () => handlers.onError());
  return source;
}

export const audioStore = createAudioStore({
  loadState: () => apiGet("/api/audio/state", AudioStateSchema),
  sendCommand: async (command) => (await apiSend("POST", "/api/audio/command", AudioCommandResponseSchema, command)).state,
  openStream: openEventStream,
});
