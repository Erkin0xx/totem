import { writeFile } from "node:fs/promises";
import path from "node:path";
import { describe, expect, it, vi } from "vitest";
import { RecipeSchema, type Recipe, type ShoppingItem } from "@/lib/contracts/data";
import { jsonRequest, params, setNow, withTemporaryDataDir } from "@/lib/data/testing";

const dataDir = withTemporaryDataDir();

const gratin = {
  title: "  Gratin dauphinois ",
  servings: 4,
  ingredients: [{ name: "Pommes de terre", quantity: "1 kg" }],
  steps: [{ text: "Cuire au four", durationSec: 3600 }],
};

async function routes() {
  return {
    collection: await import("./route"),
    single: await import("./[id]/route"),
    shopping: await import("../shopping/route"),
  };
}

describe("/api/recipes", () => {
  it("renvoie une liste vide, sans cache", async () => {
    const { collection } = await routes();
    const response = await collection.GET();
    expect(response.status).toBe(200);
    expect(response.headers.get("Cache-Control")).toBe("no-store");
    expect(await response.json()).toEqual([]);
  });

  it("cree une recette en 201 puis la liste et la relit", async () => {
    setNow("2026-12-06T10:00:00.000Z");
    const { collection, single } = await routes();
    const created = await collection.POST(jsonRequest("/api/recipes", "POST", gratin));
    expect(created.status).toBe(201);
    const recipe = RecipeSchema.parse(await created.json());
    expect(recipe).toMatchObject({
      title: "Gratin dauphinois",
      servings: 4,
      createdAt: "2026-12-06T10:00:00.000Z",
    });

    expect(await (await collection.GET()).json()).toEqual([recipe]);
    const read = await single.GET(
      jsonRequest(`/api/recipes/${recipe.id}`, "GET"),
      params({ id: recipe.id }),
    );
    expect(read.status).toBe(200);
    expect(await read.json()).toEqual(recipe);
  });

  it("refuse un corps invalide ou illisible sans rien enregistrer", async () => {
    const { collection } = await routes();
    const invalid = await collection.POST(
      jsonRequest("/api/recipes", "POST", { ...gratin, steps: [] }),
    );
    expect(invalid.status).toBe(400);
    expect(await invalid.json()).toEqual({
      error: { code: "invalid_body", message: "Donnees invalides" },
    });

    const broken = await collection.POST(
      new Request("http://totem.test/api/recipes", { method: "POST", body: "{ pas du json" }),
    );
    expect(broken.status).toBe(400);
    expect((await broken.json()).error.code).toBe("invalid_json");
    expect(await (await collection.GET()).json()).toEqual([]);
  });

  it("repond 404 pour un identifiant inconnu ou mal forme", async () => {
    const { single } = await routes();
    for (const id of [crypto.randomUUID(), "pas-un-uuid"]) {
      const read = await single.GET(jsonRequest(`/api/recipes/${id}`, "GET"), params({ id }));
      expect(read.status).toBe(404);
      expect(await read.json()).toEqual({
        error: { code: "not_found", message: "Recette introuvable" },
      });
      const removed = await single.DELETE(
        jsonRequest(`/api/recipes/${id}`, "DELETE"),
        params({ id }),
      );
      expect(removed.status).toBe(404);
    }
  });

  it("supprime une recette et detache ses articles de courses", async () => {
    const { collection, single, shopping } = await routes();
    const recipe = (await (
      await collection.POST(jsonRequest("/api/recipes", "POST", gratin))
    ).json()) as Recipe;
    const item = (await (
      await shopping.POST(
        jsonRequest("/api/shopping", "POST", { label: "Creme", recipeId: recipe.id }),
      )
    ).json()) as ShoppingItem;
    expect(item.recipeId).toBe(recipe.id);

    const removed = await single.DELETE(
      jsonRequest(`/api/recipes/${recipe.id}`, "DELETE"),
      params({ id: recipe.id }),
    );
    expect(removed.status).toBe(200);
    expect(await removed.json()).toEqual({ ok: true });
    expect(await (await collection.GET()).json()).toEqual([]);
    expect(await (await shopping.GET()).json()).toEqual([{ ...item, recipeId: null }]);
  });
});

describe("erreur de stockage", () => {
  it("repond 500 storage_error sans detail technique et journalise la cause", async () => {
    const blocker = path.join(dataDir.path(), "fichier");
    await writeFile(blocker, "pas un dossier", "utf8");
    vi.stubEnv("TOTEM_DATA_DIR", path.join(blocker, "donnees"));
    vi.resetModules();
    const logged = vi.spyOn(console, "error").mockImplementation(() => undefined);
    const { collection } = await routes();

    const read = await collection.GET();
    expect(read.status).toBe(500);
    const body = await read.text();
    expect(JSON.parse(body)).toEqual({
      error: { code: "storage_error", message: "Stockage indisponible" },
    });
    expect(body).not.toContain(dataDir.path());

    const written = await collection.POST(jsonRequest("/api/recipes", "POST", gratin));
    expect(written.status).toBe(500);
    expect((await written.json()).error.code).toBe("storage_error");

    expect(logged).toHaveBeenCalledTimes(2);
    expect(String(logged.mock.calls[0]?.[0])).toMatch(/^\[ERROR\] recipes\.list /);
    expect(String(logged.mock.calls[1]?.[0])).toMatch(/^\[ERROR\] recipes\.create /);
  });
});
