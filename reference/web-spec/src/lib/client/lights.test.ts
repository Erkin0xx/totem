import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import type { Light, LightPatch, LightsResponse } from "@/lib/contracts";
import { inkFor, sameColor } from "./color";
import { createLightsStore } from "./lights";
import { createResource } from "./resource";
import { resolveSelectedLight } from "./selection";

function light(id: string, on: boolean, brightness: number): Light {
  return {
    id,
    name: id === "l1" ? "Lampadaire" : "Buffet",
    roomId: "salon",
    roomName: "Salon",
    on,
    brightness,
    colorHex: "#FFC46B",
    mirek: null,
    supportsColor: true,
    supportsTemperature: true,
    reachable: true,
  };
}

function setup() {
  const server: LightsResponse = {
    source: "live",
    connected: true,
    lights: [light("l1", true, 70), light("l2", false, 55)],
    rooms: [],
    fetchedAt: "2026-12-06T21:42:00+01:00",
  };
  const resource = createResource(async () => structuredClone(server), {
    intervalMs: 5000,
    visibility: { isHidden: () => false, onChange: () => () => {} },
  });
  const patches: { id: string; patch: LightPatch }[] = [];
  let failing = false;
  const store = createLightsStore({
    resource,
    async patchLight(id, patch) {
      patches.push({ id, patch });
      await new Promise((resolve) => setTimeout(resolve, 100));
      if (failing) throw new Error("pont injoignable");
      const target = server.lights.find((entry) => entry.id === id);
      if (target === undefined) throw new Error("inconnue");
      Object.assign(target, { on: patch.on ?? target.on, brightness: patch.brightness ?? target.brightness });
      return structuredClone(target);
    },
    async lightsOff() {
      if (failing) throw new Error("pont injoignable");
      server.lights.forEach((entry) => (entry.on = false));
    },
    async activateScene() {},
  });
  const find = (id: string) => store.getState().data?.lights.find((entry) => entry.id === id);
  return { store, patches, find, fail: (value: boolean) => (failing = value) };
}

describe("lightsStore", () => {
  beforeEach(() => vi.useFakeTimers());
  afterEach(() => vi.useRealTimers());

  it("montre l'interrupteur bascule avant la reponse, puis garde l'etat confirme", async () => {
    const { store, find } = setup();
    store.subscribe(() => {});
    await vi.advanceTimersByTimeAsync(0);

    store.setOn("l2", true);
    expect(find("l2")?.on).toBe(true);
    await vi.advanceTimersByTimeAsync(100);
    expect(find("l2")?.on).toBe(true);
    expect(store.getState().actionError).toBeNull();
  });

  it("revient en arriere et l'explique quand la requete echoue", async () => {
    const { store, find, fail } = setup();
    store.subscribe(() => {});
    await vi.advanceTimersByTimeAsync(0);

    fail(true);
    store.setOn("l1", false);
    expect(find("l1")?.on).toBe(false);
    await vi.advanceTimersByTimeAsync(100);
    expect(find("l1")?.on).toBe(true);
    expect(store.getState().actionError).toBe("Lampadaire n'a pas répondu.");

    await vi.advanceTimersByTimeAsync(6000);
    expect(store.getState().actionError).toBeNull();
  });

  it("suit le curseur a l'ecran mais limite les envois, valeur finale comprise", async () => {
    const { store, patches, find } = setup();
    store.subscribe(() => {});
    await vi.advanceTimersByTimeAsync(0);

    for (let value = 1; value <= 100; value += 1) {
      store.setBrightness("l1", value);
      expect(find("l1")?.brightness).toBe(value);
      await vi.advanceTimersByTimeAsync(10);
    }
    store.commitBrightness("l1");
    await vi.advanceTimersByTimeAsync(500);

    expect(patches.length).toBeLessThanOrEqual(6);
    expect(patches[patches.length - 1]?.patch).toEqual({ on: true, brightness: 100 });
    expect(find("l1")?.brightness).toBe(100);
  });

  it("garde l'etat le plus recent quand deux reponses se chevauchent", async () => {
    const { store, find } = setup();
    store.subscribe(() => {});
    await vi.advanceTimersByTimeAsync(0);

    store.setOn("l2", true);
    await vi.advanceTimersByTimeAsync(50);
    store.setBrightness("l2", 20);
    await vi.advanceTimersByTimeAsync(60);
    expect(find("l2")).toMatchObject({ on: true, brightness: 20 });
    await vi.advanceTimersByTimeAsync(200);
    expect(find("l2")).toMatchObject({ on: true, brightness: 20 });
  });

  it("eteint tout a l'ecran, et rallume si la commande echoue", async () => {
    const { store, find, fail } = setup();
    store.subscribe(() => {});
    await vi.advanceTimersByTimeAsync(0);

    fail(true);
    const pending = store.allOff();
    expect(find("l1")?.on).toBe(false);
    await pending;
    expect(find("l1")?.on).toBe(true);
    expect(store.getState().actionError).toBe("Les lampes n'ont pas répondu.");

    fail(false);
    await store.allOff();
    expect(find("l1")?.on).toBe(false);
  });
});

describe("aides", () => {
  it("choisit la lampe a regler", () => {
    const lights = [light("l1", false, 10), light("l2", true, 10)];
    expect(resolveSelectedLight(lights, "l1")?.id).toBe("l1");
    expect(resolveSelectedLight(lights, "disparue")?.id).toBe("l2");
    expect(resolveSelectedLight([light("l1", false, 10)], null)?.id).toBe("l1");
    expect(resolveSelectedLight([], null)).toBeNull();
  });

  it("choisit une encre lisible sur la couleur d'une lampe", () => {
    expect(inkFor("#FFC46B")).toBe("dark");
    expect(inkFor("#2B4C7E")).toBe("light");
    expect(inkFor("pas une couleur")).toBe("dark");
    expect(sameColor("#ffc46b", "#FFC46B")).toBe(true);
    expect(sameColor(null, "#FFC46B")).toBe(false);
  });
});
