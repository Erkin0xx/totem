import { describe, expect, it } from "vitest";
import { ModeSettingsSchema } from "@/lib/contracts/data";
import { jsonRequest, params, setNow, withTemporaryDataDir } from "@/lib/data/testing";

withTemporaryDataDir();

async function routes() {
  return { collection: await import("./route"), single: await import("./[name]/route") };
}

describe("/api/modes", () => {
  it("renvoie les quatre modes par defaut quand rien n'est enregistre", async () => {
    const { collection, single } = await routes();
    const response = await collection.GET();
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual([
      { name: "reveil", enabled: false, settings: {}, updatedAt: null },
      { name: "bonne-nuit", enabled: false, settings: {}, updatedAt: null },
      { name: "invite", enabled: false, settings: {}, updatedAt: null },
      { name: "concentration", enabled: false, settings: {}, updatedAt: null },
    ]);

    const one = await single.GET(
      jsonRequest("/api/modes/bonne-nuit", "GET"),
      params({ name: "bonne-nuit" }),
    );
    expect(one.status).toBe(200);
    expect(await one.json()).toEqual({
      name: "bonne-nuit",
      enabled: false,
      settings: {},
      updatedAt: null,
    });
  });

  it("enregistre un mode et le renvoie ensuite parmi les quatre", async () => {
    setNow("2026-12-06T07:00:00.000Z");
    const { collection, single } = await routes();
    const body = { enabled: true, settings: { heure: "07:15", lampes: ["chevet"] } };
    const saved = await single.PUT(
      jsonRequest("/api/modes/reveil", "PUT", body),
      params({ name: "reveil" }),
    );
    expect(saved.status).toBe(200);
    const mode = ModeSettingsSchema.parse(await saved.json());
    expect(mode).toEqual({ name: "reveil", ...body, updatedAt: "2026-12-06T07:00:00.000Z" });

    const read = await single.GET(
      jsonRequest("/api/modes/reveil", "GET"),
      params({ name: "reveil" }),
    );
    expect(await read.json()).toEqual(mode);

    const all = (await (await collection.GET()).json()) as { name: string; enabled: boolean }[];
    expect(all.map((entry) => [entry.name, entry.enabled])).toEqual([
      ["reveil", true],
      ["bonne-nuit", false],
      ["invite", false],
      ["concentration", false],
    ]);
  });

  it("repond 404 pour un nom de mode inconnu", async () => {
    const { single } = await routes();
    const read = await single.GET(
      jsonRequest("/api/modes/sieste", "GET"),
      params({ name: "sieste" }),
    );
    expect(read.status).toBe(404);
    expect(await read.json()).toEqual({ error: { code: "not_found", message: "Mode inconnu" } });

    const written = await single.PUT(
      jsonRequest("/api/modes/sieste", "PUT", { enabled: true, settings: {} }),
      params({ name: "sieste" }),
    );
    expect(written.status).toBe(404);
  });

  it("refuse un corps invalide", async () => {
    const { single } = await routes();
    const response = await single.PUT(
      jsonRequest("/api/modes/reveil", "PUT", { enabled: "oui", settings: {} }),
      params({ name: "reveil" }),
    );
    expect(response.status).toBe(400);
    expect((await response.json()).error.code).toBe("invalid_body");
  });
});
