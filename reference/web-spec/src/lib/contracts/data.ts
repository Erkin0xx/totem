import { z } from "zod";
import { IsoDateTimeSchema } from "./common";

const Text = (max: number) => z.string().trim().min(1).max(max);

export const RecipeInputSchema = z.object({
  title: Text(160),
  servings: z.number().int().min(1).max(50),
  ingredients: z.array(z.object({ name: Text(160), quantity: z.string().trim().max(60).nullable() })).max(100),
  steps: z.array(z.object({ text: Text(2000), durationSec: z.number().int().min(1).max(86400).nullable() })).min(1).max(60),
});
export type RecipeInput = z.infer<typeof RecipeInputSchema>;
export const RecipeSchema = RecipeInputSchema.extend({ id: z.string(), createdAt: IsoDateTimeSchema });
export type Recipe = z.infer<typeof RecipeSchema>;

export const ShoppingItemInputSchema = z.object({
  label: Text(160),
  quantity: z.string().trim().max(60).nullable().default(null),
  recipeId: z.string().nullable().default(null),
});
export type ShoppingItemInput = z.infer<typeof ShoppingItemInputSchema>;
export const ShoppingItemPatchSchema = z
  .object({ label: Text(160).optional(), quantity: z.string().trim().max(60).nullable().optional(), checked: z.boolean().optional() })
  .refine((patch) => Object.keys(patch).length > 0, { message: "Aucun changement demande" });
export type ShoppingItemPatch = z.infer<typeof ShoppingItemPatchSchema>;
export const ShoppingItemSchema = z.object({
  id: z.string(),
  label: z.string(),
  quantity: z.string().nullable(),
  recipeId: z.string().nullable(),
  checked: z.boolean(),
  createdAt: IsoDateTimeSchema,
});
export type ShoppingItem = z.infer<typeof ShoppingItemSchema>;

export const MessageInputSchema = z.object({
  text: Text(500),
  author: z.string().trim().max(60).nullable().default(null),
  showFrom: IsoDateTimeSchema.nullable().default(null),
  expiresAt: IsoDateTimeSchema.nullable().default(null),
});
export type MessageInput = z.infer<typeof MessageInputSchema>;
export const MessageSchema = z.object({
  id: z.string(),
  text: z.string(),
  author: z.string().nullable(),
  showFrom: IsoDateTimeSchema.nullable(),
  expiresAt: IsoDateTimeSchema.nullable(),
  createdAt: IsoDateTimeSchema,
});
export type Message = z.infer<typeof MessageSchema>;

export const ModeNameSchema = z.enum(["reveil", "bonne-nuit", "invite", "concentration"]);
export type ModeName = z.infer<typeof ModeNameSchema>;
export const ModeSettingsInputSchema = z.object({
  enabled: z.boolean(),
  settings: z.record(z.string(), z.unknown()),
});
export type ModeSettingsInput = z.infer<typeof ModeSettingsInputSchema>;
export const ModeSettingsSchema = ModeSettingsInputSchema.extend({
  name: ModeNameSchema,
  updatedAt: IsoDateTimeSchema.nullable(),
});
export type ModeSettings = z.infer<typeof ModeSettingsSchema>;

/** Position d'une lampe sur le plan, en metres depuis le coin de l'entree. */
export const LampPositionInputSchema = z.object({
  name: Text(80),
  room: Text(80),
  x: z.number().min(0).max(50),
  y: z.number().min(0).max(50),
});
export type LampPositionInput = z.infer<typeof LampPositionInputSchema>;
export const LampPositionSchema = LampPositionInputSchema.extend({ hueId: z.string() });
export type LampPosition = z.infer<typeof LampPositionSchema>;
