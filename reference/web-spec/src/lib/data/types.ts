import type {
  LampPosition,
  LampPositionInput,
  Message,
  MessageInput,
  ModeName,
  ModeSettings,
  ModeSettingsInput,
  Recipe,
  RecipeInput,
  ShoppingItem,
  ShoppingItemInput,
  ShoppingItemPatch,
} from "@/lib/contracts/data";

export interface RecipeRepository {
  /** Du plus recent au plus ancien. */
  list(): Promise<Recipe[]>;
  get(id: string): Promise<Recipe | null>;
  create(input: RecipeInput): Promise<Recipe>;
  /** Les articles de courses lies gardent leur ligne, `recipeId` passe a null. */
  remove(id: string): Promise<boolean>;
}

export interface ShoppingRepository {
  /** Dans l'ordre d'ajout. */
  list(): Promise<ShoppingItem[]>;
  /** Leve `UnknownRecipeError` si `recipeId` ne designe aucune recette. */
  create(input: ShoppingItemInput): Promise<ShoppingItem>;
  update(id: string, patch: ShoppingItemPatch): Promise<ShoppingItem | null>;
  remove(id: string): Promise<boolean>;
}

export interface MessageRepository {
  /** Du plus recent au plus ancien. `visibleAt` nul : tous les messages, sinon ceux visibles a cet instant. */
  list(filter: { visibleAt: Date | null }): Promise<Message[]>;
  create(input: MessageInput): Promise<Message>;
  remove(id: string): Promise<boolean>;
}

export interface ModeRepository {
  /** Toujours les quatre modes, avec la valeur par defaut pour ceux jamais enregistres. */
  list(): Promise<ModeSettings[]>;
  get(name: ModeName): Promise<ModeSettings>;
  put(name: ModeName, input: ModeSettingsInput): Promise<ModeSettings>;
}

export interface LampRepository {
  /** Par identifiant Hue croissant. */
  list(): Promise<LampPosition[]>;
  upsert(hueId: string, input: LampPositionInput): Promise<LampPosition>;
  remove(hueId: string): Promise<boolean>;
}

export interface Repositories {
  recipes: RecipeRepository;
  shopping: ShoppingRepository;
  messages: MessageRepository;
  modes: ModeRepository;
  lamps: LampRepository;
}

/** Article de courses rattache a une recette qui n'existe pas (cle etrangere `recipe_id` de la migration). */
export class UnknownRecipeError extends Error {
  constructor(recipeId: string) {
    super(`Recette inconnue : ${recipeId}`);
    this.name = "UnknownRecipeError";
  }
}
