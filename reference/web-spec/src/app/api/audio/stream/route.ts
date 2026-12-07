import { connection } from "next/server";
import { getAudioTransport } from "@/lib/audio";
import { createAudioEventStream } from "@/lib/audio/sse";

export async function GET(request: Request) {
  await connection();
  return new Response(createAudioEventStream(getAudioTransport(), request.signal), {
    headers: {
      "Content-Type": "text/event-stream; charset=utf-8",
      "Cache-Control": "no-cache, no-transform",
      "X-Accel-Buffering": "no",
    },
  });
}
