import { z } from "zod";
import { DataSourceSchema, HexColorSchema, IsoDateTimeSchema } from "./common";

export const LightSchema = z.object({
  id: z.string(),
  name: z.string(),
  roomId: z.string().nullable(),
  roomName: z.string().nullable(),
  on: z.boolean(),
  /** Pourcentage 1 a 100. Conserve la derniere valeur quand la lampe est eteinte. */
  brightness: z.number().min(0).max(100),
  /** Couleur affichee, approximation sRGB de l'etat reel. null si inconnue. */
  colorHex: HexColorSchema.nullable(),
  mirek: z.number().int().nullable(),
  supportsColor: z.boolean(),
  supportsTemperature: z.boolean(),
  reachable: z.boolean(),
});
export type Light = z.infer<typeof LightSchema>;

export const LightPatchSchema = z
  .object({
    on: z.boolean().optional(),
    brightness: z.number().min(1).max(100).optional(),
    colorHex: HexColorSchema.optional(),
    mirek: z.number().int().min(153).max(500).optional(),
    transitionMs: z.number().int().min(0).max(60000).optional(),
  })
  .refine((patch) => Object.keys(patch).some((key) => key !== "transitionMs"), {
    message: "Aucun changement demande",
  });
export type LightPatch = z.infer<typeof LightPatchSchema>;

export const RoomSchema = z.object({
  id: z.string(),
  name: z.string(),
  groupedLightId: z.string().nullable(),
});
export type Room = z.infer<typeof RoomSchema>;

export const SceneSchema = z.object({
  id: z.string(),
  name: z.string(),
  roomId: z.string().nullable(),
  roomName: z.string().nullable(),
});
export type Scene = z.infer<typeof SceneSchema>;

export const LightsResponseSchema = z.object({
  source: DataSourceSchema,
  /** false quand Hue est configure mais pas encore relie (OAuth a faire). */
  connected: z.boolean(),
  lights: z.array(LightSchema),
  rooms: z.array(RoomSchema),
  fetchedAt: IsoDateTimeSchema,
});
export type LightsResponse = z.infer<typeof LightsResponseSchema>;

export const ScenesResponseSchema = z.object({
  source: DataSourceSchema,
  scenes: z.array(SceneSchema),
});
export type ScenesResponse = z.infer<typeof ScenesResponseSchema>;

export const LightsOffBodySchema = z.object({ roomId: z.string().optional() });
export type LightsOffBody = z.infer<typeof LightsOffBodySchema>;

export const HueStatusSchema = z.object({
  configured: z.boolean(),
  connected: z.boolean(),
  expiresAt: IsoDateTimeSchema.nullable(),
});
export type HueStatus = z.infer<typeof HueStatusSchema>;
