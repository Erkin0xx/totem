import "server-only";
import type { AudioCommand, AudioState } from "@/lib/contracts/audio";

export type AudioStateListener = (state: AudioState) => void;

/**
 * Lien entre Totem et l'agent Mac (AirplayPersonalBridge). Le transport prevu est Supabase Realtime,
 * decrit dans docs/audio-protocol.md ; en attendant, seule l'implementation de demonstration existe.
 */
export interface AudioTransport {
  getState(): Promise<AudioState>;
  /** Envoie la commande et renvoie l'etat qui en resulte. Rejette avec AudioTransportError. */
  send(command: AudioCommand): Promise<AudioState>;
  /** Appelle `listener` a chaque nouvel etat. Renvoie la fonction de desabonnement. */
  subscribe(listener: AudioStateListener): () => void;
}

const ERROR_CODES = ["unknown_output", "offline", "timeout"] as const;
export type AudioTransportErrorCode = (typeof ERROR_CODES)[number];

export class AudioTransportError extends Error {
  readonly code: AudioTransportErrorCode;

  constructor(code: AudioTransportErrorCode) {
    super(code);
    this.name = "AudioTransportError";
    this.code = code;
  }
}

/**
 * Le transport vit sur globalThis et peut avoir ete cree par une autre copie de ce module
 * (une par route en developpement) : `instanceof` ne suffit pas a reconnaitre ses erreurs.
 */
export function isAudioTransportError(error: unknown): error is AudioTransportError {
  if (!(error instanceof Error) || error.name !== "AudioTransportError") return false;
  const code: unknown = "code" in error ? error.code : undefined;
  return ERROR_CODES.some((known) => known === code);
}
