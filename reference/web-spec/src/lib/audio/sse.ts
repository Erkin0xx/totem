import "server-only";
import { log } from "@/lib/log";
import type { AudioTransport } from "./transport";

export const SSE_KEEP_ALIVE_MS = 20_000;
const SSE_RETRY_MS = 3000;

export function formatSseEvent(event: string, data: unknown): string {
  return `event: ${event}\ndata: ${JSON.stringify(data)}\n\n`;
}

/**
 * Flux Server-Sent Events : un evenement `state` a l'ouverture puis a chaque changement,
 * un commentaire de maintien a intervalle regulier. Tout est libere quand `signal` s'interrompt
 * ou quand le lecteur annule le flux.
 */
export function createAudioEventStream(
  transport: AudioTransport,
  signal: AbortSignal,
  keepAliveMs: number = SSE_KEEP_ALIVE_MS,
): ReadableStream<Uint8Array> {
  const encoder = new TextEncoder();
  let release: () => void = () => {};

  return new ReadableStream<Uint8Array>({
    async start(controller) {
      let closed = false;
      let unsubscribe: () => void = () => {};
      let keepAlive: ReturnType<typeof setInterval> | null = null;

      function close(): void {
        if (closed) return;
        closed = true;
        if (keepAlive) clearInterval(keepAlive);
        unsubscribe();
        signal.removeEventListener("abort", close);
        try {
          controller.close();
        } catch {
          // Le flux est deja ferme ou annule par le lecteur.
        }
      }

      function send(chunk: string): void {
        if (closed) return;
        try {
          controller.enqueue(encoder.encode(chunk));
        } catch {
          close();
        }
      }

      release = close;
      if (signal.aborted) {
        close();
        return;
      }
      signal.addEventListener("abort", close, { once: true });
      unsubscribe = transport.subscribe((state) => send(formatSseEvent("state", state)));
      keepAlive = setInterval(() => send(": maintien\n\n"), keepAliveMs);

      send(`retry: ${SSE_RETRY_MS}\n\n`);
      try {
        send(formatSseEvent("state", await transport.getState()));
      } catch (error) {
        log.warn("audio.stream etat initial indisponible", error);
      }
    },
    cancel() {
      release();
    },
  });
}
