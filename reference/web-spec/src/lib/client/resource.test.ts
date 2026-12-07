import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { ApiClientError } from "./api";
import { createResource } from "./resource";
import type { VisibilityEnv } from "./visibility";

function fakeVisibility() {
  let hidden = false;
  const listeners = new Set<() => void>();
  const env: VisibilityEnv = {
    isHidden: () => hidden,
    onChange(listener) {
      listeners.add(listener);
      return () => listeners.delete(listener);
    },
  };
  return {
    env,
    set(value: boolean) {
      hidden = value;
      listeners.forEach((listener) => listener());
    },
  };
}

describe("createResource", () => {
  beforeEach(() => vi.useFakeTimers());
  afterEach(() => vi.useRealTimers());

  it("charge a l'abonnement puis rafraichit a intervalle regulier", async () => {
    let value = 0;
    const load = vi.fn(async () => (value += 1));
    const resource = createResource(load, { intervalMs: 5000, visibility: fakeVisibility().env });
    expect(resource.getState().status).toBe("loading");

    const stop = resource.subscribe(() => {});
    await vi.advanceTimersByTimeAsync(0);
    expect(resource.getState()).toEqual({ status: "ready", data: 1, error: null });

    await vi.advanceTimersByTimeAsync(5000);
    expect(resource.getState().data).toBe(2);

    stop();
    await vi.advanceTimersByTimeAsync(20000);
    expect(load).toHaveBeenCalledTimes(2);
  });

  it("se met en pause quand l'onglet est cache et reprend au retour", async () => {
    const visibility = fakeVisibility();
    const load = vi.fn(async () => "ok");
    const resource = createResource(load, { intervalMs: 5000, visibility: visibility.env });
    resource.subscribe(() => {});
    await vi.advanceTimersByTimeAsync(0);

    visibility.set(true);
    await vi.advanceTimersByTimeAsync(60000);
    expect(load).toHaveBeenCalledTimes(1);

    visibility.set(false);
    await vi.advanceTimersByTimeAsync(0);
    expect(load).toHaveBeenCalledTimes(2);
  });

  it("passe en erreur sans donnees, puis garde les donnees connues si un rafraichissement echoue", async () => {
    const load = vi
      .fn<() => Promise<string>>()
      .mockRejectedValueOnce(new ApiClientError("Connexion au serveur impossible.", "network"))
      .mockResolvedValueOnce("ok")
      .mockRejectedValueOnce(new ApiClientError("Connexion au serveur impossible.", "network"));
    const resource = createResource(load, { intervalMs: 5000, visibility: fakeVisibility().env });
    resource.subscribe(() => {});
    await vi.advanceTimersByTimeAsync(0);
    expect(resource.getState()).toEqual({ status: "error", data: null, error: "Connexion au serveur impossible." });

    const retry = resource.refresh();
    expect(resource.getState().status).toBe("loading");
    await retry;
    expect(resource.getState()).toEqual({ status: "ready", data: "ok", error: null });

    await vi.advanceTimersByTimeAsync(5000);
    expect(resource.getState()).toEqual({ status: "ready", data: "ok", error: "Connexion au serveur impossible." });
  });

  it("ignore une reponse partie avant une modification", async () => {
    let release: (value: string) => void = () => {};
    const load = vi
      .fn<() => Promise<string>>()
      .mockResolvedValueOnce("initial")
      .mockImplementationOnce(() => new Promise<string>((resolve) => (release = resolve)));
    const resource = createResource(load, { intervalMs: 5000, visibility: fakeVisibility().env });
    resource.subscribe(() => {});
    await vi.advanceTimersByTimeAsync(0);

    await vi.advanceTimersByTimeAsync(5000);
    resource.discardInFlight();
    resource.setData(() => "modifie");
    release("perime");
    await vi.advanceTimersByTimeAsync(0);
    expect(resource.getState().data).toBe("modifie");
  });
});
