import "server-only";
import type {
  LampPosition,
  Message,
  ModeName,
  ModeSettings,
  Recipe,
  ShoppingItem,
} from "@/lib/contracts/data";
import { readJson, updateJson } from "@/lib/storage/json-file";
import {
  MODE_NAMES,
  byHueId,
  defaultModeSettings,
  isMessageVisible,
  newestFirst,
  oldestFirst,
} from "./rules";
import {
  UnknownRecipeError,
  type LampRepository,
  type MessageRepository,
  type ModeRepository,
  type RecipeRepository,
  type Repositories,
  type ShoppingRepository,
} from "./types";

const FILES = {
  recipes: "recipes",
  shopping: "shopping",
  messages: "messages",
  modes: "modes",
  lamps: "lamps",
} as const;

type StoredModes = Partial<Record<ModeName, Omit<ModeSettings, "name">>>;

function nowIso(): string {
  return new Date().toISOString();
}

/** Retire les elements qui correspondent et dit si au moins un a ete retire. */
async function removeWhere<T>(file: string, matches: (item: T) => boolean): Promise<boolean> {
  let removed = false;
  await updateJson<T[]>(file, [], (current) => {
    const kept = current.filter((item) => !matches(item));
    removed = kept.length !== current.length;
    return kept;
  });
  return removed;
}

const recipes: RecipeRepository = {
  async list() {
    return newestFirst(await readJson<Recipe[]>(FILES.recipes, []));
  },
  async get(id) {
    const all = await readJson<Recipe[]>(FILES.recipes, []);
    return all.find((recipe) => recipe.id === id) ?? null;
  },
  async create(input) {
    const recipe: Recipe = {
      id: crypto.randomUUID(),
      title: input.title,
      servings: input.servings,
      ingredients: input.ingredients,
      steps: input.steps,
      createdAt: nowIso(),
    };
    await updateJson<Recipe[]>(FILES.recipes, [], (current) => [...current, recipe]);
    return recipe;
  },
  async remove(id) {
    const removed = await removeWhere<Recipe>(FILES.recipes, (recipe) => recipe.id === id);
    if (removed) {
      await updateJson<ShoppingItem[]>(FILES.shopping, [], (items) =>
        items.map((item) => (item.recipeId === id ? { ...item, recipeId: null } : item)),
      );
    }
    return removed;
  },
};

const shopping: ShoppingRepository = {
  async list() {
    return oldestFirst(await readJson<ShoppingItem[]>(FILES.shopping, []));
  },
  async create(input) {
    if (input.recipeId !== null && (await recipes.get(input.recipeId)) === null) {
      throw new UnknownRecipeError(input.recipeId);
    }
    const item: ShoppingItem = {
      id: crypto.randomUUID(),
      label: input.label,
      quantity: input.quantity,
      recipeId: input.recipeId,
      checked: false,
      createdAt: nowIso(),
    };
    await updateJson<ShoppingItem[]>(FILES.shopping, [], (current) => [...current, item]);
    return item;
  },
  async update(id, patch) {
    let updated: ShoppingItem | null = null;
    await updateJson<ShoppingItem[]>(FILES.shopping, [], (current) =>
      current.map((item) => {
        if (item.id !== id) return item;
        updated = {
          ...item,
          ...(patch.label !== undefined && { label: patch.label }),
          ...(patch.quantity !== undefined && { quantity: patch.quantity }),
          ...(patch.checked !== undefined && { checked: patch.checked }),
        };
        return updated;
      }),
    );
    return updated;
  },
  remove(id) {
    return removeWhere<ShoppingItem>(FILES.shopping, (item) => item.id === id);
  },
};

const messages: MessageRepository = {
  async list({ visibleAt }) {
    const all = newestFirst(await readJson<Message[]>(FILES.messages, []));
    return visibleAt === null ? all : all.filter((message) => isMessageVisible(message, visibleAt));
  },
  async create(input) {
    const message: Message = {
      id: crypto.randomUUID(),
      text: input.text,
      author: input.author,
      showFrom: input.showFrom,
      expiresAt: input.expiresAt,
      createdAt: nowIso(),
    };
    await updateJson<Message[]>(FILES.messages, [], (current) => [...current, message]);
    return message;
  },
  remove(id) {
    return removeWhere<Message>(FILES.messages, (message) => message.id === id);
  },
};

function modeFromStore(stored: StoredModes, name: ModeName): ModeSettings {
  const saved = stored[name];
  return saved ? { name, ...saved } : defaultModeSettings(name);
}

const modes: ModeRepository = {
  async list() {
    const stored = await readJson<StoredModes>(FILES.modes, {});
    return MODE_NAMES.map((name) => modeFromStore(stored, name));
  },
  async get(name) {
    return modeFromStore(await readJson<StoredModes>(FILES.modes, {}), name);
  },
  async put(name, input) {
    const saved = { enabled: input.enabled, settings: input.settings, updatedAt: nowIso() };
    await updateJson<StoredModes>(FILES.modes, {}, (current) => ({ ...current, [name]: saved }));
    return { name, ...saved };
  },
};

const lamps: LampRepository = {
  async list() {
    return byHueId(await readJson<LampPosition[]>(FILES.lamps, []));
  },
  async upsert(hueId, input) {
    const lamp: LampPosition = {
      hueId,
      name: input.name,
      room: input.room,
      x: input.x,
      y: input.y,
    };
    await updateJson<LampPosition[]>(FILES.lamps, [], (current) => [
      ...current.filter((existing) => existing.hueId !== hueId),
      lamp,
    ]);
    return lamp;
  },
  remove(hueId) {
    return removeWhere<LampPosition>(FILES.lamps, (lamp) => lamp.hueId === hueId);
  },
};

export function createFileRepositories(): Repositories {
  return { recipes, shopping, messages, modes, lamps };
}
