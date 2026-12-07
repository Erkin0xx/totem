import { describe, expect, it, vi } from "vitest";
import { HueStatusSchema, LightsResponseSchema } from "@/lib/contracts";
import { ApiClientError, apiRequest, errorMessage } from "./api";

function respond(body: unknown, status = 200): typeof fetch {
  return vi.fn(async () => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } }));
}

async function failure(promise: Promise<unknown>): Promise<ApiClientError> {
  try {
    await promise;
  } catch (error) {
    if (error instanceof ApiClientError) return error;
    throw error;
  }
  throw new Error("La requete aurait du echouer");
}

describe("apiRequest", () => {
  it("renvoie la reponse validee par le schema du contrat", async () => {
    const fetchImpl = respond({ configured: true, connected: false, expiresAt: null });
    const status = await apiRequest("/api/hue/status", HueStatusSchema, { fetchImpl });
    expect(status).toEqual({ configured: true, connected: false, expiresAt: null });
    expect(fetchImpl).toHaveBeenCalledWith("/api/hue/status", expect.objectContaining({ method: "GET", cache: "no-store" }));
  });

  it("envoie le corps en JSON", async () => {
    const fetchImpl = respond({ configured: true, connected: true, expiresAt: null });
    await apiRequest("/api/x", HueStatusSchema, { method: "PATCH", body: { on: true }, fetchImpl });
    const init = vi.mocked(fetchImpl).mock.calls[0]?.[1];
    expect(init?.body).toBe('{"on":true}');
    expect(new Headers(init?.headers).get("Content-Type")).toBe("application/json");
  });

  it("refuse une reponse qui ne respecte pas le contrat", async () => {
    const error = await failure(apiRequest("/api/lights", LightsResponseSchema, { fetchImpl: respond({ lights: "?" }) }));
    expect(error.kind).toBe("invalid");
    expect(error.message).toBe("Réponse inattendue du serveur.");
  });

  it("reprend le message d'erreur de l'API", async () => {
    const fetchImpl = respond({ error: { code: "hue_unreachable", message: "Pont Hue injoignable" } }, 502);
    const error = await failure(apiRequest("/api/lights", LightsResponseSchema, { fetchImpl }));
    expect(error).toMatchObject({ kind: "http", status: 502, code: "hue_unreachable", message: "Pont Hue injoignable" });
  });

  it("donne un message lisible quand l'erreur n'a pas de corps exploitable", async () => {
    const fetchImpl: typeof fetch = vi.fn(async () => new Response("<html>", { status: 500 }));
    const error = await failure(apiRequest("/api/lights", LightsResponseSchema, { fetchImpl }));
    expect(error.message).toBe("Le serveur a répondu par une erreur (500).");
    expect((await failure(apiRequest("/api/x", HueStatusSchema, { fetchImpl: respond({}, 401) }))).message).toBe("Session expirée.");
  });

  it("distingue la panne de reseau du delai depasse", async () => {
    const offline: typeof fetch = vi.fn(async () => {
      throw new TypeError("fetch failed");
    });
    expect(await failure(apiRequest("/api/weather", HueStatusSchema, { fetchImpl: offline }))).toMatchObject({
      kind: "network",
      message: "Connexion au serveur impossible.",
    });

    const hanging: typeof fetch = vi.fn(
      (_input, init) =>
        new Promise<Response>((_resolve, reject) => {
          init?.signal?.addEventListener("abort", () => reject(new DOMException("Aborted", "AbortError")));
        }),
    );
    const error = await failure(apiRequest("/api/weather", HueStatusSchema, { fetchImpl: hanging, timeoutMs: 5 }));
    expect(error.kind).toBe("timeout");
  });

  it("ne montre jamais une erreur technique brute", () => {
    expect(errorMessage(new ApiClientError("Session expirée.", "http", 401))).toBe("Session expirée.");
    expect(errorMessage(new TypeError("x is not a function"))).toBe("Une erreur est survenue.");
  });
});
