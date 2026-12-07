import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import type { AudioCommand, AudioState } from "@/lib/contracts";
import { createAudioStore } from "./audio";

type Handlers = { onState(state: AudioState): void; onOpen(): void; onError(): void };

function state(overrides: Partial<AudioState> = {}): AudioState {
  return {
    source: "live",
    online: true,
    playing: true,
    masterVolume: 42,
    track: { title: "Lumière bleue", artist: null, album: null, positionSec: 134, durationSec: 245, artworkColorHex: null },
    outputs: [],
    updatedAt: "2026-12-06T21:42:00+01:00",
    ...overrides,
  };
}

function setup(options: { stream: boolean }) {
  let server = state();
  let failing = false;
  let handlers: Handlers | null = null;
  const commands: AudioCommand[] = [];
  const loadState = vi.fn(async () => server);
  const openStream = vi.fn((next: Handlers) => {
    if (!options.stream) return null;
    handlers = next;
    return { close: vi.fn() };
  });
  const store = createAudioStore({
    loadState,
    openStream,
    now: () => 0,
    visibility: { isHidden: () => false, onChange: () => () => {} },
    async sendCommand(command) {
      commands.push(command);
      await new Promise((resolve) => setTimeout(resolve, 100));
      if (failing) throw new Error("agent injoignable");
      if (command.type === "setMasterVolume") server = { ...server, masterVolume: command.volume };
      if (command.type === "pause") server = { ...server, playing: false };
      return server;
    },
  });
  return {
    store,
    commands,
    loadState,
    openStream,
    stream: () => handlers,
    fail: (value: boolean) => (failing = value),
    push: (next: AudioState) => (server = next),
  };
}

describe("audioStore", () => {
  beforeEach(() => vi.useFakeTimers());
  afterEach(() => vi.useRealTimers());

  it("suit le flux d'etats sans interroger le serveur en boucle", async () => {
    const { store, stream, loadState } = setup({ stream: true });
    store.subscribe(() => {});
    await vi.advanceTimersByTimeAsync(0);
    stream()?.onOpen();
    stream()?.onState(state({ masterVolume: 30 }));
    expect(store.getState()).toMatchObject({ status: "ready", transport: "stream" });
    expect(store.getState().data?.masterVolume).toBe(30);

    await vi.advanceTimersByTimeAsync(20000);
    expect(loadState).toHaveBeenCalledTimes(1);
  });

  it("se replie sur des requetes regulieres quand le flux tombe, puis retente le flux", async () => {
    const { store, stream, loadState, openStream, push } = setup({ stream: true });
    store.subscribe(() => {});
    await vi.advanceTimersByTimeAsync(0);

    stream()?.onError();
    expect(store.getState().transport).toBe("polling");
    push(state({ masterVolume: 10 }));
    await vi.advanceTimersByTimeAsync(3000);
    expect(store.getState().data?.masterVolume).toBe(10);
    await vi.advanceTimersByTimeAsync(6000);
    expect(loadState.mock.calls.length).toBeGreaterThanOrEqual(4);

    await vi.advanceTimersByTimeAsync(30000);
    expect(openStream).toHaveBeenCalledTimes(2);
    stream()?.onOpen();
    expect(store.getState().transport).toBe("stream");
  });

  it("passe en erreur si rien ne repond, sans flux disponible", async () => {
    const { store, loadState } = setup({ stream: false });
    loadState.mockRejectedValue(new Error("hors ligne"));
    store.subscribe(() => {});
    await vi.advanceTimersByTimeAsync(0);
    expect(store.getState()).toMatchObject({ status: "error", data: null, transport: "polling" });
  });

  it("regle le volume a l'ecran tout de suite, limite les envois et revient en arriere en cas d'echec", async () => {
    const { store, commands, fail } = setup({ stream: false });
    store.subscribe(() => {});
    await vi.advanceTimersByTimeAsync(0);

    for (let volume = 43; volume <= 80; volume += 1) {
      store.setVolume(volume);
      expect(store.getState().data?.masterVolume).toBe(volume);
      await vi.advanceTimersByTimeAsync(10);
    }
    store.commitVolume();
    await vi.advanceTimersByTimeAsync(200);
    expect(commands.length).toBeLessThanOrEqual(4);
    expect(commands[commands.length - 1]).toEqual({ type: "setMasterVolume", volume: 80 });
    expect(store.getState().data?.masterVolume).toBe(80);

    fail(true);
    store.togglePlay();
    expect(store.getState().data?.playing).toBe(false);
    await vi.advanceTimersByTimeAsync(100);
    expect(store.getState().data?.playing).toBe(true);
    expect(store.getState().actionError).toBe("Le Mac n'a pas répondu.");
  });
});
