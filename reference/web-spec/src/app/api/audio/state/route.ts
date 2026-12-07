import { connection } from "next/server";
import { getAudioTransport } from "@/lib/audio";
import { apiError, json } from "@/lib/http";
import { log } from "@/lib/log";

export async function GET() {
  await connection();
  try {
    return json(await getAudioTransport().getState());
  } catch (error) {
    log.error("audio.state", error);
    return apiError(502, "audio_unavailable", "Son indisponible");
  }
}
