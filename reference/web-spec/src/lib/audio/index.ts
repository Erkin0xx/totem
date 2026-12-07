import "server-only";
import { DemoAudioTransport } from "./demo-transport";
import type { AudioTransport } from "./transport";

export { AudioTransportError, isAudioTransportError } from "./transport";
export type { AudioTransport, AudioStateListener, AudioTransportErrorCode } from "./transport";

// Sur globalThis : les routes state, command et stream doivent partager la meme instance,
// y compris quand le serveur de developpement recharge ou duplique les modules.
const TRANSPORT_KEY = Symbol.for("totem.audio.transport");
type TransportHolder = { [TRANSPORT_KEY]?: AudioTransport };

/**
 * Seul le transport de demonstration existe aujourd'hui (decisions/004).
 * Le transport Supabase Realtime de docs/audio-protocol.md se branchera ici.
 */
export function getAudioTransport(): AudioTransport {
  const holder = globalThis as TransportHolder;
  holder[TRANSPORT_KEY] ??= new DemoAudioTransport();
  return holder[TRANSPORT_KEY];
}
