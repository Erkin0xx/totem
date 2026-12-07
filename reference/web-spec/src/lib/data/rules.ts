import { z } from "zod";
import {
  ModeNameSchema,
  type LampPosition,
  type Message,
  type MessageInput,
  type ModeName,
  type ModeSettings,
} from "@/lib/contracts/data";

export const MODE_NAMES: readonly ModeName[] = ModeNameSchema.options;

export function defaultModeSettings(name: ModeName): ModeSettings {
  return { name, enabled: false, settings: {}, updatedAt: null };
}

/** Visible si `showFrom` est nul ou passe, et si `expiresAt` est nul ou futur. */
export function isMessageVisible(
  message: Pick<Message, "showFrom" | "expiresAt">,
  at: Date,
): boolean {
  const now = at.getTime();
  if (message.showFrom !== null && !(Date.parse(message.showFrom) <= now)) return false;
  if (message.expiresAt !== null && !(Date.parse(message.expiresAt) > now)) return false;
  return true;
}

const InstantSchema = z.iso.datetime({ offset: true });

function toInstant(value: string | null): string | null | undefined {
  if (value === null) return null;
  if (!InstantSchema.safeParse(value).success) return undefined;
  const time = Date.parse(value);
  return Number.isNaN(time) ? undefined : new Date(time).toISOString();
}

/**
 * Le contrat accepte n'importe quelle chaine comme date. On exige ici un instant ISO avec fuseau
 * (`Z` ou decalage) et on le stocke en UTC, sinon la regle de visibilite ne peut pas s'appliquer.
 * Renvoie null si une date est illisible.
 */
export function normalizeMessageInput(input: MessageInput): MessageInput | null {
  const showFrom = toInstant(input.showFrom);
  const expiresAt = toInstant(input.expiresAt);
  if (showFrom === undefined || expiresAt === undefined) return null;
  return { ...input, showFrom, expiresAt };
}

function compareText(a: string, b: string): number {
  return a < b ? -1 : a > b ? 1 : 0;
}

/** Tri stable : a date egale, le dernier ajoute passe en premier. */
export function newestFirst<T extends { createdAt: string }>(items: readonly T[]): T[] {
  return [...items].reverse().sort((a, b) => compareText(b.createdAt, a.createdAt));
}

/** Tri stable : a date egale, l'ordre d'ajout est conserve. */
export function oldestFirst<T extends { createdAt: string }>(items: readonly T[]): T[] {
  return [...items].sort((a, b) => compareText(a.createdAt, b.createdAt));
}

export function byHueId(items: readonly LampPosition[]): LampPosition[] {
  return [...items].sort((a, b) => compareText(a.hueId, b.hueId));
}
