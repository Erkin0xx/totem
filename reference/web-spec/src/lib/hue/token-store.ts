import "server-only";
import { z } from "zod";
import { log } from "@/lib/log";
import { readJson, updateJson } from "@/lib/storage/json-file";

const HueAuthRecordSchema = z.object({
  accessToken: z.string().min(1),
  refreshToken: z.string().min(1),
  /** Expiration du jeton d'acces, date ISO. */
  expiresAt: z.string().min(1),
  /** Cle d'application du pont (`hue-application-key`), creee une fois apres l'autorisation. */
  applicationKey: z.string().min(1),
});
export type HueAuthRecord = z.infer<typeof HueAuthRecordSchema>;

/**
 * Stockage de la liaison Hue. Une seule ligne pour tout le foyer.
 * L'implementation fichier est provisoire (decisions/004) ; un adaptateur Supabase (table `hue_auth`)
 * peut la remplacer en implementant cette interface.
 */
export interface HueTokenStore {
  get(): Promise<HueAuthRecord | null>;
  set(record: HueAuthRecord): Promise<void>;
  clear(): Promise<void>;
}

const FILE_NAME = "hue-auth";

export function createFileHueTokenStore(): HueTokenStore {
  return {
    async get() {
      const raw = await readJson<unknown>(FILE_NAME, null);
      if (raw === null) return null;
      const parsed = HueAuthRecordSchema.safeParse(raw);
      if (!parsed.success) {
        log.warn("hue.store fichier de liaison illisible, ignore");
        return null;
      }
      return parsed.data;
    },
    async set(record) {
      await updateJson<HueAuthRecord | null>(FILE_NAME, null, () => record);
    },
    async clear() {
      await updateJson<HueAuthRecord | null>(FILE_NAME, null, () => null);
    },
  };
}

export function createMemoryHueTokenStore(initial: HueAuthRecord | null = null): HueTokenStore {
  let current = initial;
  return {
    get: async () => current,
    set: async (record) => {
      current = record;
    },
    clear: async () => {
      current = null;
    },
  };
}
