import { describe, expect, it } from "vitest";
import { LampPositionSchema } from "@/lib/contracts/data";
import { jsonRequest, params, withTemporaryDataDir } from "@/lib/data/testing";

withTemporaryDataDir();

async function routes() {
  return { collection: await import("./route"), single: await import("./[hueId]/route") };
}

const chevet = { name: "Chevet", room: "Chambre", x: 0.5, y: 4.25 };

describe("/api/lamps", () => {
  it("renvoie une liste vide", async () => {
    const { collection } = await routes();
    const response = await collection.GET();
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual([]);
  });

  it("cree puis remplace une position par PUT, sans doublon", async () => {
    const { collection, single } = await routes();
    const put = (hueId: string, body: unknown) =>
      single.PUT(jsonRequest(`/api/lamps/${hueId}`, "PUT", body), params({ hueId }));

    const created = await put("hue-b", chevet);
    expect(created.status).toBe(200);
    expect(LampPositionSchema.parse(await created.json())).toEqual({ hueId: "hue-b", ...chevet });

    await put("hue-a", { name: "Lampadaire", room: "Salon", x: 2, y: 1 });
    const moved = await put("hue-b", { ...chevet, x: 3 });
    expect(await moved.json()).toEqual({ hueId: "hue-b", ...chevet, x: 3 });

    expect(await (await collection.GET()).json()).toEqual([
      { hueId: "hue-a", name: "Lampadaire", room: "Salon", x: 2, y: 1 },
      { hueId: "hue-b", ...chevet, x: 3 },
    ]);
  });

  it("refuse une position hors du plan ou un identifiant invalide", async () => {
    const { collection, single } = await routes();
    const outside = await single.PUT(
      jsonRequest("/api/lamps/hue-a", "PUT", { ...chevet, x: -1 }),
      params({ hueId: "hue-a" }),
    );
    expect(outside.status).toBe(400);
    expect((await outside.json()).error.code).toBe("invalid_body");

    const hueId = "x".repeat(101);
    const invalid = await single.PUT(
      jsonRequest("/api/lamps/trop-long", "PUT", chevet),
      params({ hueId }),
    );
    expect(invalid.status).toBe(400);
    expect((await invalid.json()).error.code).toBe("invalid_params");
    expect(await (await collection.GET()).json()).toEqual([]);
  });

  it("supprime une position et repond 404 pour une lampe inconnue", async () => {
    const { collection, single } = await routes();
    await single.PUT(jsonRequest("/api/lamps/hue-a", "PUT", chevet), params({ hueId: "hue-a" }));
    const remove = (hueId: string) =>
      single.DELETE(jsonRequest(`/api/lamps/${hueId}`, "DELETE"), params({ hueId }));

    const unknown = await remove("hue-z");
    expect(unknown.status).toBe(404);
    expect(await unknown.json()).toEqual({
      error: { code: "not_found", message: "Lampe introuvable" },
    });

    const removed = await remove("hue-a");
    expect(removed.status).toBe(200);
    expect(await removed.json()).toEqual({ ok: true });
    expect(await (await collection.GET()).json()).toEqual([]);
  });
});
