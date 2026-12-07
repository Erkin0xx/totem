import "server-only";
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { ModeNameSchema, type ModeName, type ModeSettings } from "@/lib/contracts/data";
import { env } from "@/lib/env";
import { MODE_NAMES, defaultModeSettings, isMessageVisible } from "./rules";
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
  type Database,
} from "./supabase-rows";
import {
  UnknownRecipeError,
  type LampRepository,
  type MessageRepository,
  type ModeRepository,
  type RecipeRepository,
  type Repositories,
  type ShoppingRepository,
} from "./types";

// Adaptateur ecrit mais jamais execute contre une vraie base (voir docs/decisions/004).
// Il utilise la cle secrete : les policies RLS ne s'appliquent pas, ce module reste cote serveur.

type Client = SupabaseClient<Database>;
type QueryError = { message: string; code?: string };

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const FOREIGN_KEY_VIOLATION = "23503";

function failure(context: string, error: QueryError): Error {
  return new Error(`${context} : ${error.message}${error.code ? ` (${error.code})` : ""}`);
}

function recipeRepository(client: Client): RecipeRepository {
  return {
    async list() {
      const { data, error } = await client
        .from("recipes")
        .select("*")
        .order("created_at", { ascending: false })
        .order("id");
      if (error) throw failure("supabase recipes.list", error);
      return data.map(recipeFromRow);
    },
    async get(id) {
      if (!UUID.test(id)) return null;
      const { data, error } = await client.from("recipes").select("*").eq("id", id).maybeSingle();
      if (error) throw failure("supabase recipes.get", error);
      return data ? recipeFromRow(data) : null;
    },
    async create(input) {
      const { data, error } = await client
        .from("recipes")
        .insert(recipeToInsert(input))
        .select()
        .single();
      if (error) throw failure("supabase recipes.create", error);
      return recipeFromRow(data);
    },
    // Les articles lies sont detaches par la base : `recipe_id ... on delete set null`.
    async remove(id) {
      if (!UUID.test(id)) return false;
      const { data, error } = await client.from("recipes").delete().eq("id", id).select("id");
      if (error) throw failure("supabase recipes.remove", error);
      return data.length > 0;
    },
  };
}

function shoppingRepository(client: Client): ShoppingRepository {
  return {
    async list() {
      const { data, error } = await client
        .from("shopping_items")
        .select("*")
        .order("created_at", { ascending: true })
        .order("id");
      if (error) throw failure("supabase shopping.list", error);
      return data.map(shoppingItemFromRow);
    },
    async create(input) {
      if (input.recipeId !== null && !UUID.test(input.recipeId))
        throw new UnknownRecipeError(input.recipeId);
      const { data, error } = await client
        .from("shopping_items")
        .insert(shoppingItemToInsert(input))
        .select()
        .single();
      if (error) {
        if (error.code === FOREIGN_KEY_VIOLATION && input.recipeId !== null) {
          throw new UnknownRecipeError(input.recipeId);
        }
        throw failure("supabase shopping.create", error);
      }
      return shoppingItemFromRow(data);
    },
    async update(id, patch) {
      if (!UUID.test(id)) return null;
      const { data, error } = await client
        .from("shopping_items")
        .update(shoppingItemToUpdate(patch))
        .eq("id", id)
        .select()
        .maybeSingle();
      if (error) throw failure("supabase shopping.update", error);
      return data ? shoppingItemFromRow(data) : null;
    },
    async remove(id) {
      if (!UUID.test(id)) return false;
      const { data, error } = await client
        .from("shopping_items")
        .delete()
        .eq("id", id)
        .select("id");
      if (error) throw failure("supabase shopping.remove", error);
      return data.length > 0;
    },
  };
}

function messageRepository(client: Client): MessageRepository {
  return {
    // Le filtre de visibilite est applique ici plutot qu'en SQL : meme regle que le depot fichier, volume minime.
    async list({ visibleAt }) {
      const { data, error } = await client
        .from("messages")
        .select("*")
        .order("created_at", { ascending: false })
        .order("id");
      if (error) throw failure("supabase messages.list", error);
      const all = data.map(messageFromRow);
      return visibleAt === null
        ? all
        : all.filter((message) => isMessageVisible(message, visibleAt));
    },
    async create(input) {
      const { data, error } = await client
        .from("messages")
        .insert(messageToInsert(input))
        .select()
        .single();
      if (error) throw failure("supabase messages.create", error);
      return messageFromRow(data);
    },
    async remove(id) {
      if (!UUID.test(id)) return false;
      const { data, error } = await client.from("messages").delete().eq("id", id).select("id");
      if (error) throw failure("supabase messages.remove", error);
      return data.length > 0;
    },
  };
}

function modeRepository(client: Client): ModeRepository {
  return {
    async list() {
      const { data, error } = await client.from("mode_settings").select("*");
      if (error) throw failure("supabase modes.list", error);
      const saved = new Map<ModeName, ModeSettings>();
      for (const row of data) {
        if (ModeNameSchema.safeParse(row.name).success) {
          const mode = modeFromRow(row);
          saved.set(mode.name, mode);
        }
      }
      return MODE_NAMES.map((name) => saved.get(name) ?? defaultModeSettings(name));
    },
    async get(name) {
      const { data, error } = await client
        .from("mode_settings")
        .select("*")
        .eq("name", name)
        .maybeSingle();
      if (error) throw failure("supabase modes.get", error);
      return data ? modeFromRow(data) : defaultModeSettings(name);
    },
    // `updated_at` est pose par la base (valeur par defaut a l'insertion, trigger a la mise a jour).
    async put(name, input) {
      const { data, error } = await client
        .from("mode_settings")
        .upsert(modeToUpsert(name, input), { onConflict: "name" })
        .select()
        .single();
      if (error) throw failure("supabase modes.put", error);
      return modeFromRow(data);
    },
  };
}

function lampRepository(client: Client): LampRepository {
  return {
    async list() {
      const { data, error } = await client.from("lamps").select("*").order("hue_id");
      if (error) throw failure("supabase lamps.list", error);
      return data.map(lampFromRow);
    },
    async upsert(hueId, input) {
      const { data, error } = await client
        .from("lamps")
        .upsert(lampToUpsert(hueId, input), { onConflict: "hue_id" })
        .select()
        .single();
      if (error) throw failure("supabase lamps.upsert", error);
      return lampFromRow(data);
    },
    async remove(hueId) {
      const { data, error } = await client
        .from("lamps")
        .delete()
        .eq("hue_id", hueId)
        .select("hue_id");
      if (error) throw failure("supabase lamps.remove", error);
      return data.length > 0;
    },
  };
}

export function createSupabaseRepositories(): Repositories {
  const { url, secretKey } = env.supabase;
  if (!url || !secretKey) throw new Error("Supabase non configure");
  const client: Client = createClient<Database>(url, secretKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  return {
    recipes: recipeRepository(client),
    shopping: shoppingRepository(client),
    messages: messageRepository(client),
    modes: modeRepository(client),
    lamps: lampRepository(client),
  };
}
