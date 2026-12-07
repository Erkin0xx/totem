import { errorMessage } from "./api";
import { browserVisibility, type VisibilityEnv } from "./visibility";

export type ResourceState<T> = {
  readonly status: "loading" | "ready" | "error";
  readonly data: T | null;
  /** Derniere erreur de chargement. Peut accompagner des donnees plus anciennes encore affichees. */
  readonly error: string | null;
};

export const LOADING_STATE: ResourceState<never> = Object.freeze({ status: "loading", data: null, error: null });

export type Resource<T> = {
  subscribe(listener: () => void): () => void;
  getState(): ResourceState<T>;
  refresh(): Promise<void>;
  /** Remplace les donnees sans requete, par exemple avec la reponse d'une modification. */
  setData(update: (current: T) => T): void;
  /** Ignore la requete en cours : son resultat daterait d'avant une modification. */
  discardInFlight(): void;
};

export type ResourceOptions = {
  intervalMs: number;
  visibility?: VisibilityEnv;
};

/**
 * Donnee distante rafraichie a intervalle regulier tant qu'un composant l'ecoute et que l'onglet est visible.
 * Vit hors de React : les composants s'y abonnent avec useSyncExternalStore.
 */
export function createResource<T>(load: (signal: AbortSignal) => Promise<T>, options: ResourceOptions): Resource<T> {
  const { intervalMs, visibility = browserVisibility } = options;
  const listeners = new Set<() => void>();
  let state: ResourceState<T> = LOADING_STATE;
  let timer: ReturnType<typeof setTimeout> | null = null;
  let stopWatching: (() => void) | null = null;
  let current: { promise: Promise<void>; controller: AbortController; discarded: boolean } | null = null;
  let loadedAt: number | null = null;

  function set(next: ResourceState<T>) {
    state = next;
    for (const listener of [...listeners]) listener();
  }

  function clearTimer() {
    if (timer !== null) clearTimeout(timer);
    timer = null;
  }

  function schedule() {
    clearTimer();
    if (listeners.size === 0 || visibility.isHidden()) return;
    timer = setTimeout(() => void run(), intervalMs);
  }

  function run(): Promise<void> {
    if (current !== null && !current.discarded) return current.promise;
    clearTimer();
    const controller = new AbortController();
    const entry = { promise: Promise.resolve(), controller, discarded: false };
    entry.promise = (async () => {
      try {
        const data = await load(controller.signal);
        if (entry.discarded) return;
        loadedAt = Date.now();
        set({ status: "ready", data, error: null });
      } catch (error) {
        if (entry.discarded) return;
        set({ status: state.data === null ? "error" : "ready", data: state.data, error: errorMessage(error) });
      } finally {
        if (current === entry) {
          current = null;
          schedule();
        }
      }
    })();
    current = entry;
    return entry.promise;
  }

  function onVisibilityChange() {
    if (visibility.isHidden()) {
      clearTimer();
      return;
    }
    void run();
  }

  return {
    subscribe(listener) {
      listeners.add(listener);
      if (listeners.size === 1) {
        stopWatching = visibility.onChange(onVisibilityChange);
        const fresh = loadedAt !== null && Date.now() - loadedAt < intervalMs;
        if (visibility.isHidden() || fresh) schedule();
        else void run();
      }
      return () => {
        listeners.delete(listener);
        if (listeners.size === 0) {
          clearTimer();
          stopWatching?.();
          stopWatching = null;
        }
      };
    },
    getState: () => state,
    refresh() {
      if (current !== null) {
        current.discarded = true;
        current.controller.abort();
      }
      if (state.data === null && state.status !== "loading") set({ status: "loading", data: null, error: null });
      return run();
    },
    setData(update) {
      if (state.data === null) return;
      set({ status: "ready", data: update(state.data), error: null });
    },
    discardInFlight() {
      if (current !== null) current.discarded = true;
    },
  };
}
