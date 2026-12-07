import { readFile, readdir, writeFile } from "node:fs/promises";
import path from "node:path";
import { describe, expect, it } from "vitest";
import type { RecipeInput } from "@/lib/contracts/data";
import { setNow, withTemporaryDataDir } from "./testing";

const dataDir = withTemporaryDataDir();

async function load() {
  const { createFileRepositories } = await import("./file");
  const { UnknownRecipeError } = await import("./types");
  return { ...createFileRepositories(), UnknownRecipeError };
}

async function stored<T>(name: string): Promise<T> {
  return JSON.parse(await readFile(path.join(dataDir.path(), `${name}.json`), "utf8")) as T;
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;

const gratin: RecipeInput = {
  title: "Gratin dauphinois",
  servings: 4,
  ingredients: [
    { name: "Pommes de terre", quantity: "1 kg" },
    { name: "Creme", quantity: null },
  ],
  steps: [
    { text: "Couper les pommes de terre", durationSec: null },
    { text: "Cuire au four", durationSec: 3600 },
  ],
};

describe("depot fichier : recettes", () => {
  it("renvoie des listes vides sans aucun fichier et n'ecrit rien en lecture", async () => {
    const repos = await load();
    expect(await repos.recipes.list()).toEqual([]);
    expect(await repos.shopping.list()).toEqual([]);
    expect(await repos.messages.list({ visibleAt: null })).toEqual([]);
    expect(await repos.lamps.list()).toEqual([]);
    expect(await repos.recipes.get("inconnu")).toBeNull();
    expect(await readdir(dataDir.path())).toEqual([]);
  });

  it("cree une recette avec un UUID et une date ISO, puis la relit", async () => {
    setNow("2026-12-06T10:00:00.000Z");
    const repos = await load();
    const created = await repos.recipes.create(gratin);
    expect(created).toEqual({ ...gratin, id: created.id, createdAt: "2026-12-06T10:00:00.000Z" });
    expect(created.id).toMatch(UUID);
    expect(await repos.recipes.get(created.id)).toEqual(created);
    expect(await stored("recipes")).toEqual([created]);
  });

  it("liste les recettes de la plus recente a la plus ancienne, meme a date egale", async () => {
    const repos = await load();
    setNow("2026-12-01T10:00:00.000Z");
    const first = await repos.recipes.create({ ...gratin, title: "Premiere" });
    setNow("2026-12-02T10:00:00.000Z");
    const second = await repos.recipes.create({ ...gratin, title: "Deuxieme" });
    const third = await repos.recipes.create({ ...gratin, title: "Troisieme" });
    expect((await repos.recipes.list()).map((recipe) => recipe.id)).toEqual([
      third.id,
      second.id,
      first.id,
    ]);
  });

  it("supprime une recette et detache les articles de courses lies", async () => {
    const repos = await load();
    const kept = await repos.recipes.create({ ...gratin, title: "Soupe" });
    const removed = await repos.recipes.create(gratin);
    const linked = await repos.shopping.create({
      label: "Creme",
      quantity: "50 cl",
      recipeId: removed.id,
    });
    const other = await repos.shopping.create({
      label: "Poireaux",
      quantity: null,
      recipeId: kept.id,
    });
    const free = await repos.shopping.create({ label: "Pain", quantity: null, recipeId: null });

    expect(await repos.recipes.remove(removed.id)).toBe(true);

    expect(await repos.recipes.get(removed.id)).toBeNull();
    expect((await repos.recipes.list()).map((recipe) => recipe.id)).toEqual([kept.id]);
    expect(await repos.shopping.list()).toEqual([{ ...linked, recipeId: null }, other, free]);
  });

  it("signale une recette inconnue a la suppression sans toucher aux courses", async () => {
    const repos = await load();
    const recipe = await repos.recipes.create(gratin);
    const item = await repos.shopping.create({
      label: "Creme",
      quantity: null,
      recipeId: recipe.id,
    });
    expect(await repos.recipes.remove(crypto.randomUUID())).toBe(false);
    expect(await repos.shopping.list()).toEqual([item]);
    expect(await repos.recipes.list()).toHaveLength(1);
  });

  it("ne perd aucune ecriture quand plusieurs creations arrivent en meme temps", async () => {
    const repos = await load();
    const created = await Promise.all(
      Array.from({ length: 12 }, (_, index) =>
        repos.recipes.create({ ...gratin, title: `Recette ${index}` }),
      ),
    );
    const listed = await repos.recipes.list();
    expect(listed).toHaveLength(12);
    expect(new Set(listed.map((recipe) => recipe.id))).toEqual(
      new Set(created.map((recipe) => recipe.id)),
    );
  });
});

describe("depot fichier : courses", () => {
  it("ajoute un article non coche et liste dans l'ordre d'ajout", async () => {
    const repos = await load();
    setNow("2026-12-06T10:00:00.000Z");
    const lait = await repos.shopping.create({ label: "Lait", quantity: "1 l", recipeId: null });
    const oeufs = await repos.shopping.create({ label: "Oeufs", quantity: null, recipeId: null });
    setNow("2026-12-06T11:00:00.000Z");
    const pain = await repos.shopping.create({ label: "Pain", quantity: null, recipeId: null });

    expect(lait).toEqual({
      id: lait.id,
      label: "Lait",
      quantity: "1 l",
      recipeId: null,
      checked: false,
      createdAt: "2026-12-06T10:00:00.000Z",
    });
    expect(lait.id).toMatch(UUID);
    expect((await repos.shopping.list()).map((item) => item.label)).toEqual([
      "Lait",
      "Oeufs",
      "Pain",
    ]);
    expect([oeufs.checked, pain.checked]).toEqual([false, false]);
  });

  it("refuse un article rattache a une recette inconnue", async () => {
    const repos = await load();
    await expect(
      repos.shopping.create({ label: "Creme", quantity: null, recipeId: crypto.randomUUID() }),
    ).rejects.toBeInstanceOf(repos.UnknownRecipeError);
    expect(await repos.shopping.list()).toEqual([]);
  });

  it("ne modifie que les champs demandes", async () => {
    const repos = await load();
    const item = await repos.shopping.create({ label: "Lait", quantity: "1 l", recipeId: null });
    const other = await repos.shopping.create({ label: "Pain", quantity: null, recipeId: null });

    expect(await repos.shopping.update(item.id, { checked: true })).toEqual({
      ...item,
      checked: true,
    });
    expect(await repos.shopping.update(item.id, { quantity: null })).toEqual({
      ...item,
      checked: true,
      quantity: null,
    });
    expect(await repos.shopping.update(item.id, { label: "Lait entier", checked: false })).toEqual({
      ...item,
      label: "Lait entier",
      quantity: null,
      checked: false,
    });
    expect(await repos.shopping.list()).toEqual([
      { ...item, label: "Lait entier", quantity: null, checked: false },
      other,
    ]);
  });

  it("renvoie null ou false pour un article inconnu", async () => {
    const repos = await load();
    const item = await repos.shopping.create({ label: "Lait", quantity: null, recipeId: null });
    expect(await repos.shopping.update(crypto.randomUUID(), { checked: true })).toBeNull();
    expect(await repos.shopping.remove(crypto.randomUUID())).toBe(false);
    expect(await repos.shopping.remove(item.id)).toBe(true);
    expect(await repos.shopping.list()).toEqual([]);
  });
});

describe("depot fichier : messages", () => {
  it("filtre les messages visibles a un instant donne et renvoie tout sans filtre", async () => {
    const repos = await load();
    const input = { author: "Erki", showFrom: null, expiresAt: null };
    setNow("2026-12-06T08:00:00.000Z");
    const always = await repos.messages.create({ ...input, text: "Toujours" });
    setNow("2026-12-06T08:01:00.000Z");
    const later = await repos.messages.create({
      ...input,
      text: "Plus tard",
      showFrom: "2026-12-07T00:00:00.000Z",
    });
    setNow("2026-12-06T08:02:00.000Z");
    const expired = await repos.messages.create({
      ...input,
      text: "Perime",
      expiresAt: "2026-12-06T09:00:00.000Z",
    });
    setNow("2026-12-06T08:03:00.000Z");
    const current = await repos.messages.create({
      ...input,
      text: "En cours",
      showFrom: "2026-12-06T00:00:00.000Z",
      expiresAt: "2026-12-06T23:00:00.000Z",
    });

    const ids = async (visibleAt: Date | null) =>
      (await repos.messages.list({ visibleAt })).map((message) => message.id);

    expect(await ids(null)).toEqual([current.id, expired.id, later.id, always.id]);
    expect(await ids(new Date("2026-12-06T12:00:00.000Z"))).toEqual([current.id, always.id]);
    expect(await ids(new Date("2026-12-06T08:30:00.000Z"))).toEqual([
      current.id,
      expired.id,
      always.id,
    ]);
    expect(await ids(new Date("2026-12-07T12:00:00.000Z"))).toEqual([later.id, always.id]);
    expect(always).toEqual({
      id: always.id,
      text: "Toujours",
      author: "Erki",
      showFrom: null,
      expiresAt: null,
      createdAt: "2026-12-06T08:00:00.000Z",
    });
  });

  it("supprime un message", async () => {
    const repos = await load();
    const message = await repos.messages.create({
      text: "A jeter",
      author: null,
      showFrom: null,
      expiresAt: null,
    });
    expect(await repos.messages.remove(crypto.randomUUID())).toBe(false);
    expect(await repos.messages.remove(message.id)).toBe(true);
    expect(await repos.messages.list({ visibleAt: null })).toEqual([]);
  });
});

describe("depot fichier : modes", () => {
  it("renvoie toujours les quatre modes avec la valeur par defaut", async () => {
    const repos = await load();
    expect(await repos.modes.list()).toEqual(
      ["reveil", "bonne-nuit", "invite", "concentration"].map((name) => ({
        name,
        enabled: false,
        settings: {},
        updatedAt: null,
      })),
    );
    expect(await repos.modes.get("invite")).toEqual({
      name: "invite",
      enabled: false,
      settings: {},
      updatedAt: null,
    });
  });

  it("enregistre un mode sans toucher aux autres et remplace ses reglages", async () => {
    const repos = await load();
    setNow("2026-12-06T07:00:00.000Z");
    const saved = await repos.modes.put("reveil", {
      enabled: true,
      settings: { heure: "07:15", lampes: ["a"] },
    });
    expect(saved).toEqual({
      name: "reveil",
      enabled: true,
      settings: { heure: "07:15", lampes: ["a"] },
      updatedAt: "2026-12-06T07:00:00.000Z",
    });
    await repos.modes.put("concentration", { enabled: true, settings: {} });

    setNow("2026-12-06T09:00:00.000Z");
    const replaced = await repos.modes.put("reveil", {
      enabled: false,
      settings: { heure: "08:00" },
    });
    expect(replaced.settings).toEqual({ heure: "08:00" });
    expect(replaced.updatedAt).toBe("2026-12-06T09:00:00.000Z");

    expect(await repos.modes.get("reveil")).toEqual(replaced);
    expect(
      (await repos.modes.list()).map((mode) => [mode.name, mode.enabled, mode.updatedAt]),
    ).toEqual([
      ["reveil", false, "2026-12-06T09:00:00.000Z"],
      ["bonne-nuit", false, null],
      ["invite", false, null],
      ["concentration", true, "2026-12-06T07:00:00.000Z"],
    ]);
  });
});

describe("depot fichier : lampes", () => {
  const salon = { name: "Lampadaire", room: "Salon", x: 1.5, y: 2 };

  it("cree puis remplace une position sans doublon, liste par identifiant", async () => {
    const repos = await load();
    expect(await repos.lamps.upsert("hue-b", salon)).toEqual({ hueId: "hue-b", ...salon });
    await repos.lamps.upsert("hue-a", { name: "Chevet", room: "Chambre", x: 0, y: 4.25 });
    const moved = await repos.lamps.upsert("hue-b", { ...salon, x: 3, y: 3 });

    expect(moved).toEqual({ hueId: "hue-b", name: "Lampadaire", room: "Salon", x: 3, y: 3 });
    expect(await repos.lamps.list()).toEqual([
      { hueId: "hue-a", name: "Chevet", room: "Chambre", x: 0, y: 4.25 },
      moved,
    ]);
  });

  it("supprime une position", async () => {
    const repos = await load();
    await repos.lamps.upsert("hue-a", salon);
    expect(await repos.lamps.remove("hue-z")).toBe(false);
    expect(await repos.lamps.remove("hue-a")).toBe(true);
    expect(await repos.lamps.list()).toEqual([]);
  });
});

describe("depot fichier : stockage", () => {
  it("ecrit un fichier par entite", async () => {
    const repos = await load();
    await repos.recipes.create(gratin);
    await repos.shopping.create({ label: "Lait", quantity: null, recipeId: null });
    await repos.messages.create({ text: "Bonjour", author: null, showFrom: null, expiresAt: null });
    await repos.modes.put("invite", { enabled: true, settings: {} });
    await repos.lamps.upsert("hue-a", { name: "Chevet", room: "Chambre", x: 0, y: 0 });
    expect((await readdir(dataDir.path())).sort()).toEqual([
      "lamps.json",
      "messages.json",
      "modes.json",
      "recipes.json",
      "shopping.json",
    ]);
  });

  it("laisse remonter une erreur de lecture au lieu de renvoyer une liste vide", async () => {
    await writeFile(path.join(dataDir.path(), "recipes.json"), "{ pas du json", "utf8");
    const repos = await load();
    await expect(repos.recipes.list()).rejects.toThrow();
  });
});
