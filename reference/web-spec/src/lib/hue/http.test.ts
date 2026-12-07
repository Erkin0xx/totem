import { afterEach, describe, expect, it, vi } from "vitest";
import { HueError, HueNotConnectedError, HueNotFoundError, HueUnsupportedError } from "./errors";
import { hueErrorResponse } from "./http";

afterEach(() => {
  vi.restoreAllMocks();
});

describe("hueErrorResponse", () => {
  it("repond 409 quand Hue n'est pas relie", async () => {
    const response = hueErrorResponse("test", new HueNotConnectedError());
    expect(response.status).toBe(409);
    expect((await response.json()).error.code).toBe("hue_not_connected");
  });

  it("repond 404 pour une ressource inconnue et 422 pour un reglage non gere", async () => {
    const missing = hueErrorResponse("test", new HueNotFoundError("light", "abc"));
    expect(missing.status).toBe(404);
    expect((await missing.json()).error.code).toBe("light_not_found");
    expect(hueErrorResponse("test", new HueUnsupportedError("non gere")).status).toBe(422);
  });

  it("repond 502 generique et garde le detail pour les logs", async () => {
    const errors = vi.spyOn(console, "error").mockImplementation(() => undefined);
    const response = hueErrorResponse(
      "api.lights lecture",
      new HueError("CLIP GET light : HTTP 503", 503),
    );
    expect(response.status).toBe(502);
    const body = await response.json();
    expect(body).toEqual({
      error: { code: "hue_unavailable", message: "Hue est indisponible pour le moment" },
    });
    expect(errors).toHaveBeenCalledWith("[ERROR] api.lights lecture CLIP GET light : HTTP 503");
  });
});

describe("erreur venue d'une autre copie du module", () => {
  it("est reconnue par son champ hueKind, sans instanceof", async () => {
    const foreign = Object.assign(new Error("Ressource Hue introuvable"), {
      hueKind: "not_found",
      resource: "scene",
    });
    const response = hueErrorResponse("test", foreign);
    expect(response.status).toBe(404);
    expect((await response.json()).error.code).toBe("scene_not_found");
    expect(
      hueErrorResponse("test", Object.assign(new Error("x"), { hueKind: "not_connected" })).status,
    ).toBe(409);
  });
});
