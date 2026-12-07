import { z } from "zod";

// Sous-ensemble des ressources CLIP v2 utile a Totem. Les champs inconnus sont ignores.

const RefSchema = z.object({ rid: z.string(), rtype: z.string() });
const XySchema = z.object({ x: z.number(), y: z.number() });
const MetadataSchema = z.object({ name: z.string().optional() });

export const ClipLightSchema = z.object({
  id: z.string(),
  owner: RefSchema.optional(),
  metadata: MetadataSchema.optional(),
  on: z.object({ on: z.boolean() }).optional(),
  dimming: z.object({ brightness: z.number() }).optional(),
  color_temperature: z
    .object({
      mirek: z.number().nullable().optional(),
      mirek_valid: z.boolean().optional(),
      mirek_schema: z.object({ mirek_minimum: z.number(), mirek_maximum: z.number() }).optional(),
    })
    .optional(),
  color: z.object({ xy: XySchema }).optional(),
});
export type ClipLight = z.infer<typeof ClipLightSchema>;

export const ClipRoomSchema = z.object({
  id: z.string(),
  metadata: MetadataSchema.optional(),
  children: z.array(RefSchema).default([]),
  services: z.array(RefSchema).default([]),
});
export type ClipRoom = z.infer<typeof ClipRoomSchema>;

export const ClipDeviceSchema = z.object({
  id: z.string(),
  metadata: MetadataSchema.optional(),
  services: z.array(RefSchema).default([]),
});
export type ClipDevice = z.infer<typeof ClipDeviceSchema>;

export const ClipSceneSchema = z.object({
  id: z.string(),
  metadata: MetadataSchema.optional(),
  group: RefSchema.optional(),
});
export type ClipScene = z.infer<typeof ClipSceneSchema>;

export const ClipGroupedLightSchema = z.object({
  id: z.string(),
  owner: RefSchema.optional(),
  on: z.object({ on: z.boolean() }).optional(),
});
export type ClipGroupedLight = z.infer<typeof ClipGroupedLightSchema>;

export const ClipBridgeHomeSchema = z.object({
  id: z.string(),
  children: z.array(RefSchema).default([]),
  services: z.array(RefSchema).default([]),
});
export type ClipBridgeHome = z.infer<typeof ClipBridgeHomeSchema>;

export const ClipConnectivitySchema = z.object({
  id: z.string(),
  owner: RefSchema.optional(),
  status: z.string().optional(),
});
export type ClipConnectivity = z.infer<typeof ClipConnectivitySchema>;

/** Corps d'un PUT sur /resource/light/{id}. */
export type ClipLightUpdate = {
  on?: { on: boolean };
  dimming?: { brightness: number };
  color?: { xy: { x: number; y: number } };
  color_temperature?: { mirek: number };
  dynamics?: { duration: number };
};
