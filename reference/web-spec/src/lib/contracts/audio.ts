import { z } from "zod";
import { DataSourceSchema, HexColorSchema, IsoDateTimeSchema } from "./common";

const VolumeSchema = z.number().min(0).max(100);

export const AudioOutputSchema = z.object({
  id: z.string(),
  name: z.string(),
  kind: z.enum(["airplay1", "airplay2", "local", "unknown"]),
  active: z.boolean(),
  volume: VolumeSchema,
});
export type AudioOutput = z.infer<typeof AudioOutputSchema>;

export const AudioTrackSchema = z.object({
  title: z.string(),
  artist: z.string().nullable(),
  album: z.string().nullable(),
  positionSec: z.number().min(0),
  durationSec: z.number().min(0).nullable(),
  /** Couleur dominante de la pochette, si l'agent Mac l'envoie. */
  artworkColorHex: HexColorSchema.nullable(),
});
export type AudioTrack = z.infer<typeof AudioTrackSchema>;

export const AudioStateSchema = z.object({
  source: DataSourceSchema,
  /** false quand l'agent Mac (AirplayPersonalBridge) n'est pas connecte : les controles doivent etre grises. */
  online: z.boolean(),
  playing: z.boolean(),
  masterVolume: VolumeSchema,
  track: AudioTrackSchema.nullable(),
  outputs: z.array(AudioOutputSchema),
  updatedAt: IsoDateTimeSchema,
});
export type AudioState = z.infer<typeof AudioStateSchema>;

export const AudioCommandSchema = z.discriminatedUnion("type", [
  z.object({ type: z.literal("play") }),
  z.object({ type: z.literal("pause") }),
  z.object({ type: z.literal("toggle") }),
  z.object({ type: z.literal("next") }),
  z.object({ type: z.literal("previous") }),
  z.object({ type: z.literal("setMasterVolume"), volume: VolumeSchema }),
  z.object({ type: z.literal("setOutputVolume"), outputId: z.string(), volume: VolumeSchema }),
  z.object({ type: z.literal("setOutputActive"), outputId: z.string(), active: z.boolean() }),
]);
export type AudioCommand = z.infer<typeof AudioCommandSchema>;

export const AudioCommandResponseSchema = z.object({ ok: z.literal(true), state: AudioStateSchema });
export type AudioCommandResponse = z.infer<typeof AudioCommandResponseSchema>;
