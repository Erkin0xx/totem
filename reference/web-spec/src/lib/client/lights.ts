import {
  LightSchema,
  LightsResponseSchema,
  OkSchema,
  ScenesResponseSchema,
  type Light,
  type LightPatch,
  type LightsResponse,
} from "@/lib/contracts";
import { apiGet, apiSend } from "./api";
import { createOverlay } from "./overlay";
import { createResource, type Resource, type ResourceState } from "./resource";
import { createThrottle, type Throttle } from "./throttle";

export const LIGHTS_REFRESH_MS = 5_000;
export const SLIDER_SEND_INTERVAL_MS = 250;
const SCENES_REFRESH_MS = 5 * 60_000;
const ACTION_ERROR_MS = 6_000;
const SETTLE_DELAY_MS = 1_500;

type LightDraft = Pick<Light, "on" | "brightness" | "colorHex">;

export type LightsState = ResourceState<LightsResponse> & {
  /** Message court quand une commande vient d'echouer et que l'affichage est revenu en arriere. */
  readonly actionError: string | null;
};

export type LightsStore = {
  subscribe(listener: () => void): () => void;
  getState(): LightsState;
  refresh(): Promise<void>;
  setOn(id: string, on: boolean): void;
  /** A appeler a chaque mouvement du curseur : l'affichage suit, l'envoi est limite. */
  setBrightness(id: string, brightness: number): void;
  /** Fin du geste : envoie la derniere valeur sans attendre. */
  commitBrightness(id: string): void;
  setColor(id: string, colorHex: string): void;
  allOff(): Promise<void>;
  activateScene(sceneId: string): Promise<boolean>;
};

type LightsDeps = {
  resource: Resource<LightsResponse>;
  patchLight(id: string, patch: LightPatch): Promise<Light>;
  lightsOff(): Promise<unknown>;
  activateScene(sceneId: string): Promise<unknown>;
};

function mergeLight(light: Light, draft: Partial<LightDraft> | undefined): Light {
  return draft === undefined ? light : { ...light, ...draft };
}

export function createLightsStore(deps: LightsDeps): LightsStore {
  const { resource } = deps;
  const overlay = createOverlay<LightDraft>();
  const throttles = new Map<string, Throttle<number>>();
  const listeners = new Set<() => void>();
  let actionError: string | null = null;
  let errorTimer: ReturnType<typeof setTimeout> | null = null;
  let source: ResourceState<LightsResponse> | null = null;
  let view: LightsState = { ...resource.getState(), actionError };
  let stale = false;
  let unsubscribe: (() => void) | null = null;

  function compute(): LightsState {
    const base = resource.getState();
    if (!stale && base === source) return view;
    source = base;
    stale = false;
    const data =
      base.data === null || overlay.size === 0
        ? base.data
        : { ...base.data, lights: base.data.lights.map((light) => mergeLight(light, overlay.get(light.id))) };
    view = { ...base, data, actionError };
    return view;
  }

  function emit() {
    stale = true;
    for (const listener of [...listeners]) listener();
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

  function nameOf(id: string): string {
    return resource.getState().data?.lights.find((light) => light.id === id)?.name ?? "La lampe";
  }

  async function send(id: string, patch: LightPatch) {
    const seq = overlay.latest(id);
    if (seq === undefined) return;
    resource.discardInFlight();
    try {
      const updated = await deps.patchLight(id, patch);
      if (!overlay.settle(id, seq)) return;
      resource.discardInFlight();
      resource.setData((current) => ({
        ...current,
        lights: current.lights.map((light) => (light.id === id ? updated : light)),
      }));
      emit();
    } catch {
      if (!overlay.settle(id, seq)) return;
      fail(`${nameOf(id)} n'a pas répondu.`);
      emit();
      void resource.refresh();
    }
  }

  function brightnessThrottle(id: string): Throttle<number> {
    let throttle = throttles.get(id);
    if (throttle === undefined) {
      throttle = createThrottle<number>((brightness) => void send(id, { on: true, brightness }), SLIDER_SEND_INTERVAL_MS);
      throttles.set(id, throttle);
    }
    return throttle;
  }

  return {
    subscribe(listener) {
      listeners.add(listener);
      if (listeners.size === 1) unsubscribe = resource.subscribe(emit);
      return () => {
        listeners.delete(listener);
        if (listeners.size === 0) {
          unsubscribe?.();
          unsubscribe = null;
        }
      };
    },
    getState: compute,
    refresh: () => resource.refresh(),
    setOn(id, on) {
      throttles.get(id)?.cancel();
      overlay.apply(id, { on });
      emit();
      void send(id, { on });
    },
    setBrightness(id, brightness) {
      const value = Math.min(100, Math.max(1, Math.round(brightness)));
      overlay.apply(id, { on: true, brightness: value });
      emit();
      brightnessThrottle(id).call(value);
    },
    commitBrightness(id) {
      throttles.get(id)?.flush();
    },
    setColor(id, colorHex) {
      overlay.apply(id, { on: true, colorHex });
      emit();
      void send(id, { on: true, colorHex });
    },
    async allOff() {
      const lights = resource.getState().data?.lights ?? [];
      for (const throttle of throttles.values()) throttle.cancel();
      const pending = lights.filter((light) => light.on).map((light) => ({ id: light.id, seq: overlay.apply(light.id, { on: false }) }));
      emit();
      resource.discardInFlight();
      try {
        await deps.lightsOff();
        await resource.refresh();
        if (resource.getState().data?.lights.some((light) => light.on)) {
          await new Promise((resolve) => setTimeout(resolve, SETTLE_DELAY_MS));
          await resource.refresh();
        }
      } catch {
        fail("Les lampes n'ont pas répondu.");
      } finally {
        for (const { id, seq } of pending) overlay.settle(id, seq);
        emit();
      }
    },
    async activateScene(sceneId) {
      resource.discardInFlight();
      try {
        await deps.activateScene(sceneId);
      } catch {
        fail("La scène n'a pas pu être lancée.");
        emit();
        return false;
      }
      await resource.refresh();
      setTimeout(() => void resource.refresh(), SETTLE_DELAY_MS);
      return true;
    },
  };
}

export const lightsResource = createResource((signal) => apiGet("/api/lights", LightsResponseSchema, signal), {
  intervalMs: LIGHTS_REFRESH_MS,
});

export const lightsStore = createLightsStore({
  resource: lightsResource,
  patchLight: (id, patch) => apiSend("PATCH", `/api/lights/${encodeURIComponent(id)}`, LightSchema, patch),
  lightsOff: () => apiSend("POST", "/api/lights/off", OkSchema, {}),
  activateScene: (sceneId) => apiSend("POST", `/api/scenes/${encodeURIComponent(sceneId)}/activate`, OkSchema),
});

export const scenesResource = createResource((signal) => apiGet("/api/scenes", ScenesResponseSchema, signal), {
  intervalMs: SCENES_REFRESH_MS,
});
