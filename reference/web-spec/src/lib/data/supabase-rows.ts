import {
  ModeNameSchema,
  ModeSettingsInputSchema,
  RecipeInputSchema,
  type LampPosition,
  type LampPositionInput,
  type Message,
  type MessageInput,
  type ModeName,
  type ModeSettings,
  type ModeSettingsInput,
  type Recipe,
  type RecipeInput,
  type ShoppingItem,
  type ShoppingItemInput,
  type ShoppingItemPatch,
} from "@/lib/contracts/data";

// Lignes et charges utiles des tables de `supabase/migrations/0001_init.sql`, colonnes a l'identique.
// Ce fichier ne depend pas du client Supabase : les conversions se testent sans base.

export type RecipeRow = {
  id: string;
  title: string;
  servings: number;
  ingredients: unknown;
  steps: unknown;
  created_at: string;
};
export type RecipeInsert = Pick<RecipeInput, "title" | "servings" | "ingredients" | "steps">;

export type ShoppingItemRow = {
  id: string;
  label: string;
  quantity: string | null;
  recipe_id: string | null;
  checked: boolean;
  created_at: string;
};
export type ShoppingItemInsert = {
  label: string;
  quantity: string | null;
  recipe_id: string | null;
};
export type ShoppingItemUpdate = { label?: string; quantity?: string | null; checked?: boolean };

export type MessageRow = {
  id: string;
  text: string;
  author: string | null;
  show_from: string | null;
  expires_at: string | null;
  created_at: string;
};
export type MessageInsert = {
  text: string;
  author: string | null;
  show_from: string | null;
  expires_at: string | null;
};

export type ModeSettingsRow = {
  name: string;
  enabled: boolean;
  settings: unknown;
  updated_at: string;
};
export type ModeSettingsUpsert = {
  name: ModeName;
  enabled: boolean;
  settings: Record<string, unknown>;
};

export type LampRow = {
  hue_id: string;
  name: string;
  room: string;
  x: number | string;
  y: number | string;
  updated_at: string;
};
export type LampUpsert = { hue_id: string; name: string; room: string; x: number; y: number };

type Table<Row, Insert, Update = Partial<Insert>> = {
  Row: Row;
  Insert: Insert;
  Update: Update;
  Relationships: [];
};

export type Database = {
  public: {
    Tables: {
      recipes: Table<RecipeRow, RecipeInsert>;
      shopping_items: Table<ShoppingItemRow, ShoppingItemInsert, ShoppingItemUpdate>;
      messages: Table<MessageRow, MessageInsert>;
      mode_settings: Table<ModeSettingsRow, ModeSettingsUpsert>;
      lamps: Table<LampRow, LampUpsert>;
    };
    Views: { [_ in never]: never };
    Functions: { [_ in never]: never };
  };
};

/** Postgres renvoie `2026-12-06T21:00:00.123456+00:00` : on ramene tout au format ISO UTC des depots fichier. */
export function toIso(value: string): string {
  const time = Date.parse(value);
  return Number.isNaN(time) ? value : new Date(time).toISOString();
}

function toIsoOrNull(value: string | null): string | null {
  return value === null ? null : toIso(value);
}

export function recipeFromRow(row: RecipeRow): Recipe {
  return {
    id: row.id,
    title: row.title,
    servings: row.servings,
    ingredients: RecipeInputSchema.shape.ingredients.parse(row.ingredients),
    steps: RecipeInputSchema.shape.steps.parse(row.steps),
    createdAt: toIso(row.created_at),
  };
}

export function recipeToInsert(input: RecipeInput): RecipeInsert {
  return {
    title: input.title,
    servings: input.servings,
    ingredients: input.ingredients,
    steps: input.steps,
  };
}

export function shoppingItemFromRow(row: ShoppingItemRow): ShoppingItem {
  return {
    id: row.id,
    label: row.label,
    quantity: row.quantity,
    recipeId: row.recipe_id,
    checked: row.checked,
    createdAt: toIso(row.created_at),
  };
}

export function shoppingItemToInsert(input: ShoppingItemInput): ShoppingItemInsert {
  return { label: input.label, quantity: input.quantity, recipe_id: input.recipeId };
}

export function shoppingItemToUpdate(patch: ShoppingItemPatch): ShoppingItemUpdate {
  return {
    ...(patch.label !== undefined && { label: patch.label }),
    ...(patch.quantity !== undefined && { quantity: patch.quantity }),
    ...(patch.checked !== undefined && { checked: patch.checked }),
  };
}

export function messageFromRow(row: MessageRow): Message {
  return {
    id: row.id,
    text: row.text,
    author: row.author,
    showFrom: toIsoOrNull(row.show_from),
    expiresAt: toIsoOrNull(row.expires_at),
    createdAt: toIso(row.created_at),
  };
}

export function messageToInsert(input: MessageInput): MessageInsert {
  return {
    text: input.text,
    author: input.author,
    show_from: input.showFrom,
    expires_at: input.expiresAt,
  };
}

export function modeFromRow(row: ModeSettingsRow): ModeSettings {
  return {
    name: ModeNameSchema.parse(row.name),
    enabled: row.enabled,
    settings: ModeSettingsInputSchema.shape.settings.parse(row.settings),
    updatedAt: toIso(row.updated_at),
  };
}

export function modeToUpsert(name: ModeName, input: ModeSettingsInput): ModeSettingsUpsert {
  return { name, enabled: input.enabled, settings: input.settings };
}

/** `numeric(5, 2)` peut arriver en nombre ou en chaine selon la configuration de PostgREST. */
export function lampFromRow(row: LampRow): LampPosition {
  return { hueId: row.hue_id, name: row.name, room: row.room, x: Number(row.x), y: Number(row.y) };
}

export function lampToUpsert(hueId: string, input: LampPositionInput): LampUpsert {
  return { hue_id: hueId, name: input.name, room: input.room, x: input.x, y: input.y };
}
