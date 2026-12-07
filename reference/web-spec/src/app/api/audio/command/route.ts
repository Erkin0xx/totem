import {
  getAudioTransport,
  isAudioTransportError,
  type AudioTransportErrorCode,
} from "@/lib/audio";
import { AudioCommandSchema, type AudioCommandResponse } from "@/lib/contracts/audio";
import { apiError, json, parseBody } from "@/lib/http";
import { log } from "@/lib/log";

function transportError(code: AudioTransportErrorCode): Response {
  switch (code) {
    case "unknown_output":
      return apiError(404, "unknown_output", "Sortie audio inconnue");
    case "offline":
      return apiError(503, "audio_offline", "Le Mac n'est pas connecte");
    case "timeout":
      return apiError(504, "audio_timeout", "Le Mac n'a pas repondu");
  }
}

export async function POST(request: Request) {
  const parsed = await parseBody(request, AudioCommandSchema);
  if (!parsed.ok) return parsed.response;

  try {
    const state = await getAudioTransport().send(parsed.data);
    const body: AudioCommandResponse = { ok: true, state };
    return json(body);
  } catch (error) {
    if (isAudioTransportError(error)) return transportError(error.code);
    log.error("audio.command", error);
    return apiError(502, "audio_unavailable", "Son indisponible");
  }
}
