import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import {
  LampPositionSchema,
  MessageSchema,
  ModeSettingsSchema,
  RecipeSchema,
  ShoppingItemSchema,
} from "@/lib/contracts/data";
import {
  lampFromRow,
  lampToUpsert,
  messageFromRow,
  messageToInsert,
  modeFromRow,
  modeToUpsert,
  recipeFromRow,
  recipeToInsert,
  shoppingItemFromRow,
  shoppingItemToInsert,
  shoppingItemToUpdate,
  toIso,
  type LampRow,
  type MessageRow,
  type ModeSettingsRow,
  type RecipeRow,
  type ShoppingItemRow,
} from "./supabase-rows";

const RECIPE_ID = "7f1c2f0e-52c7-4f0b-9a55-0d5a1a3d9b10";
const ITEM_ID = "0b0f6e0a-8f1e-4d2a-b7b6-3c7a3f1d2e99";

const recipeRow: RecipeRow = {
  id: RECIPE_ID,
  title: "Gratin dauphinois",
  servings: 4,
  ingredients: [{ name: "Pommes de terre", quantity: "1 kg" }],
  steps: [{ text: "Cuire au four", durationSec: 3600 }],
  created_at: "2026-12-06T21:00:00.123456+00:00",
};

const shoppingRow: ShoppingItemRow = {
  id: ITEM_ID,
  label: "Creme",
  quantity: null,
  recipe_id: RECIPE_ID,
  checked: true,
  created_at: "2026-12-06T22:00:00+01:00",
};

const messageRow: MessageRow = {
  id: ITEM_ID,
  text: "Poubelles ce soir",
  author: "Erki",
  show_from: "2026-12-07T08:00:00+01:00",
  expires_at: null,
  created_at: "2026-12-06T21:00:00+00:00",
};

const modeRow: ModeSettingsRow = {
  name: "bonne-nuit",
  enabled: true,
  settings: { extinction: "23:00" },
  updated_at: "2026-12-06T21:00:00+00:00",
};

const lampRow: LampRow = {
  hue_id: "hue-a",
  name: "Chevet",
  room: "Chambre",
  x: 1.5,
  y: 4.25,
  updated_at: "2026-12-06T21:00:00+00:00",
};

describe("conversions ligne vers contrat", () => {
  it("normalise les dates Postgres en ISO UTC", () => {
    expect(toIso("2026-12-06T21:00:00.123456+00:00")).toBe("2026-12-06T21:00:00.123Z");
    expect(toIso("2026-12-06T22:00:00+01:00")).toBe("2026-12-06T21:00:00.000Z");
    expect(toIso("illisible")).toBe("illisible");
  });

  it("convertit une recette", () => {
    const recipe = recipeFromRow(recipeRow);
    expect(recipe).toEqual({
      id: RECIPE_ID,
      title: "Gratin dauphinois",
      servings: 4,
      ingredients: [{ name: "Pommes de terre", quantity: "1 kg" }],
      steps: [{ text: "Cuire au four", durationSec: 3600 }],
      createdAt: "2026-12-06T21:00:00.123Z",
    });
    expect(RecipeSchema.parse(recipe)).toEqual(recipe);
  });

  it("refuse un contenu jsonb qui ne respecte pas le contrat", () => {
    expect(() => recipeFromRow({ ...recipeRow, steps: [{ texte: "Cuire" }] })).toThrow();
    expect(() => recipeFromRow({ ...recipeRow, ingredients: "farine" })).toThrow();
    expect(() => modeFromRow({ ...modeRow, settings: null })).toThrow();
  });

  it("convertit un article de courses", () => {
    const item = shoppingItemFromRow(shoppingRow);
    expect(item).toEqual({
      id: ITEM_ID,
      label: "Creme",
      quantity: null,
      recipeId: RECIPE_ID,
      checked: true,
      createdAt: "2026-12-06T21:00:00.000Z",
    });
    expect(ShoppingItemSchema.parse(item)).toEqual(item);
    expect(shoppingItemFromRow({ ...shoppingRow, recipe_id: null }).recipeId).toBeNull();
  });

  it("convertit un message", () => {
    const message = messageFromRow(messageRow);
    expect(message).toEqual({
      id: ITEM_ID,
      text: "Poubelles ce soir",
      author: "Erki",
      showFrom: "2026-12-07T07:00:00.000Z",
      expiresAt: null,
      createdAt: "2026-12-06T21:00:00.000Z",
    });
    expect(MessageSchema.parse(message)).toEqual(message);
  });

  it("convertit un mode et refuse un nom hors contrat", () => {
    const mode = modeFromRow(modeRow);
    expect(mode).toEqual({
      name: "bonne-nuit",
      enabled: true,
      settings: { extinction: "23:00" },
      updatedAt: "2026-12-06T21:00:00.000Z",
    });
    expect(ModeSettingsSchema.parse(mode)).toEqual(mode);
    expect(() => modeFromRow({ ...modeRow, name: "sieste" })).toThrow();
  });

  it("convertit une lampe, y compris quand numeric arrive en chaine", () => {
    const lamp = lampFromRow(lampRow);
    expect(lamp).toEqual({ hueId: "hue-a", name: "Chevet", room: "Chambre", x: 1.5, y: 4.25 });
    expect(LampPositionSchema.parse(lamp)).toEqual(lamp);
    expect(lampFromRow({ ...lampRow, x: "12.50", y: "0.00" })).toMatchObject({ x: 12.5, y: 0 });
  });
});

describe("conversions contrat vers ligne", () => {
  it("prepare l'insertion d'une recette sans id ni date", () => {
    const input = {
      title: "Soupe",
      servings: 2,
      ingredients: [{ name: "Poireaux", quantity: null }],
      steps: [{ text: "Mijoter", durationSec: null }],
    };
    expect(recipeToInsert(input)).toEqual(input);
    expect(recipeToInsert({ ...input, id: "x", createdAt: "y" } as typeof input)).toEqual(input);
  });

  it("prepare l'insertion et la mise a jour d'un article", () => {
    expect(
      shoppingItemToInsert({ label: "Creme", quantity: "50 cl", recipeId: RECIPE_ID }),
    ).toEqual({
      label: "Creme",
      quantity: "50 cl",
      recipe_id: RECIPE_ID,
    });
    expect(shoppingItemToUpdate({ checked: true })).toEqual({ checked: true });
    expect(shoppingItemToUpdate({ quantity: null })).toEqual({ quantity: null });
    expect(shoppingItemToUpdate({ label: "Lait", quantity: "1 l", checked: false })).toEqual({
      label: "Lait",
      quantity: "1 l",
      checked: false,
    });
    expect(Object.keys(shoppingItemToUpdate({ label: undefined, checked: true }))).toEqual([
      "checked",
    ]);
  });

  it("prepare l'insertion d'un message", () => {
    expect(
      messageToInsert({
        text: "Bonjour",
        author: null,
        showFrom: "2026-12-07T07:00:00.000Z",
        expiresAt: null,
      }),
    ).toEqual({
      text: "Bonjour",
      author: null,
      show_from: "2026-12-07T07:00:00.000Z",
      expires_at: null,
    });
  });

  it("prepare l'upsert d'un mode et d'une lampe", () => {
    expect(modeToUpsert("reveil", { enabled: true, settings: { heure: "07:15" } })).toEqual({
      name: "reveil",
      enabled: true,
      settings: { heure: "07:15" },
    });
    expect(lampToUpsert("hue-a", { name: "Chevet", room: "Chambre", x: 1.5, y: 4.25 })).toEqual({
      hue_id: "hue-a",
      name: "Chevet",
      room: "Chambre",
      x: 1.5,
      y: 4.25,
    });
  });

  it("fait l'aller-retour contrat, ligne, contrat", () => {
    const item = shoppingItemFromRow(shoppingRow);
    const insert = shoppingItemToInsert({
      label: item.label,
      quantity: item.quantity,
      recipeId: item.recipeId,
    });
    expect(shoppingItemFromRow({ ...shoppingRow, ...insert })).toEqual(item);

    const lamp = lampFromRow(lampRow);
    expect(
      lampFromRow({ ...lampToUpsert(lamp.hueId, lamp), updated_at: lampRow.updated_at }),
    ).toEqual(lamp);
  });
});

describe("colonnes de la migration", () => {
  const sql = readFileSync(
    new URL("../../../supabase/migrations/0001_init.sql", import.meta.url),
    "utf8",
  );

  function columns(table: string): string[] {
    const body = new RegExp(
      `create table if not exists public\\.${table} \\(\\n([\\s\\S]*?)\\n\\);`,
    ).exec(sql)?.[1];
    if (!body) throw new Error(`Table absente de la migration : ${table}`);
    return body
      .split("\n")
      .map((line) => line.trim().split(/\s+/)[0] ?? "")
      .filter(Boolean)
      .sort();
  }

  const input = { label: "x", quantity: null, recipeId: null };

  it.each([
    ["recipes", recipeRow, recipeToInsert(recipeFromRow(recipeRow))],
    [
      "shopping_items",
      shoppingRow,
      {
        ...shoppingItemToInsert(input),
        ...shoppingItemToUpdate({ label: "x", quantity: null, checked: true }),
      },
    ],
    ["messages", messageRow, messageToInsert(messageFromRow(messageRow))],
    ["mode_settings", modeRow, modeToUpsert("reveil", { enabled: true, settings: {} })],
    ["lamps", lampRow, lampToUpsert("hue-a", lampFromRow(lampRow))],
  ])(
    "%s : les lignes et les charges utiles ne nomment que des colonnes existantes",
    (table, row, payload) => {
      const expected = columns(table);
      expect(Object.keys(row).sort()).toEqual(expected);
      for (const key of Object.keys(payload)) expect(expected).toContain(key);
    },
  );
});
