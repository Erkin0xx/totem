import { describe, expect, it } from "vitest";
import { ShoppingItemSchema, type Recipe, type ShoppingItem } from "@/lib/contracts/data";
import { jsonRequest, params, setNow, withTemporaryDataDir } from "@/lib/data/testing";

withTemporaryDataDir();

async function routes() {
  return {
    collection: await import("./route"),
    single: await import("./[id]/route"),
    recipes: await import("../recipes/route"),
  };
}

async function add(body: unknown): Promise<ShoppingItem> {
  const { collection } = await routes();
  const response = await collection.POST(jsonRequest("/api/shopping", "POST", body));
  expect(response.status).toBe(201);
  return ShoppingItemSchema.parse(await response.json());
}

describe("/api/shopping", () => {
  it("renvoie une liste vide", async () => {
    const { collection } = await routes();
    const response = await collection.GET();
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual([]);
  });

  it("ajoute des articles avec les valeurs par defaut et les liste dans l'ordre d'ajout", async () => {
    const { collection } = await routes();
    setNow("2026-12-06T10:00:00.000Z");
    const lait = await add({ label: " Lait " });
    const oeufs = await add({ label: "Oeufs", quantity: "6" });
    setNow("2026-12-06T10:05:00.000Z");
    const pain = await add({ label: "Pain" });

    expect(lait).toEqual({
      id: lait.id,
      label: "Lait",
      quantity: null,
      recipeId: null,
      checked: false,
      createdAt: "2026-12-06T10:00:00.000Z",
    });
    expect(await (await collection.GET()).json()).toEqual([lait, oeufs, pain]);
  });

  it("rattache un article a une recette existante et refuse une recette inconnue", async () => {
    const { collection, recipes } = await routes();
    const recipe = (await (
      await recipes.POST(
        jsonRequest("/api/recipes", "POST", {
          title: "Soupe",
          servings: 2,
          ingredients: [],
          steps: [{ text: "Mijoter", durationSec: null }],
        }),
      )
    ).json()) as Recipe;
    expect((await add({ label: "Poireaux", recipeId: recipe.id })).recipeId).toBe(recipe.id);

    const unknown = await collection.POST(
      jsonRequest("/api/shopping", "POST", { label: "Creme", recipeId: crypto.randomUUID() }),
    );
    expect(unknown.status).toBe(400);
    expect(await unknown.json()).toEqual({
      error: { code: "unknown_recipe", message: "Recette liee introuvable" },
    });
    expect(await (await collection.GET()).json()).toHaveLength(1);
  });

  it("refuse un article sans libelle", async () => {
    const { collection } = await routes();
    const response = await collection.POST(jsonRequest("/api/shopping", "POST", { label: "   " }));
    expect(response.status).toBe(400);
    expect((await response.json()).error.code).toBe("invalid_body");
  });

  it("coche et modifie un article", async () => {
    const { collection, single } = await routes();
    const item = await add({ label: "Lait", quantity: "1 l" });
    const url = `/api/shopping/${item.id}`;

    const checked = await single.PATCH(
      jsonRequest(url, "PATCH", { checked: true }),
      params({ id: item.id }),
    );
    expect(checked.status).toBe(200);
    expect(await checked.json()).toEqual({ ...item, checked: true });

    const renamed = await single.PATCH(
      jsonRequest(url, "PATCH", { label: "Lait entier", quantity: null }),
      params({ id: item.id }),
    );
    expect(await renamed.json()).toEqual({
      ...item,
      label: "Lait entier",
      quantity: null,
      checked: true,
    });
    expect(await (await collection.GET()).json()).toEqual([
      { ...item, label: "Lait entier", quantity: null, checked: true },
    ]);
  });

  it("refuse un changement vide ou hors contrat", async () => {
    const { single } = await routes();
    const item = await add({ label: "Lait" });
    for (const body of [{}, { recipeId: null }, { checked: "oui" }]) {
      const response = await single.PATCH(
        jsonRequest(`/api/shopping/${item.id}`, "PATCH", body),
        params({ id: item.id }),
      );
      expect(response.status).toBe(400);
    }
  });

  it("repond 404 pour un article inconnu", async () => {
    const { single } = await routes();
    const id = crypto.randomUUID();
    const patched = await single.PATCH(
      jsonRequest(`/api/shopping/${id}`, "PATCH", { checked: true }),
      params({ id }),
    );
    expect(patched.status).toBe(404);
    expect(await patched.json()).toEqual({
      error: { code: "not_found", message: "Article introuvable" },
    });
    const removed = await single.DELETE(
      jsonRequest(`/api/shopping/${id}`, "DELETE"),
      params({ id }),
    );
    expect(removed.status).toBe(404);
  });

  it("supprime un article", async () => {
    const { collection, single } = await routes();
    const item = await add({ label: "Lait" });
    const removed = await single.DELETE(
      jsonRequest(`/api/shopping/${item.id}`, "DELETE"),
      params({ id: item.id }),
    );
    expect(removed.status).toBe(200);
    expect(await removed.json()).toEqual({ ok: true });
    expect(await (await collection.GET()).json()).toEqual([]);
  });
});
