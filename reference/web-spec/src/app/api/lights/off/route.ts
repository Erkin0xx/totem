import { LightsOffBodySchema } from "@/lib/contracts/lights";
import { hueErrorResponse } from "@/lib/hue/http";
import { getLightsService } from "@/lib/hue/service";
import { json, parseBody } from "@/lib/http";

export async function POST(request: Request) {
  const parsed = await parseBody(request, LightsOffBodySchema);
  if (!parsed.ok) return parsed.response;
  try {
    await getLightsService().turnOff(parsed.data.roomId);
    return json({ ok: true });
  } catch (error) {
    return hueErrorResponse("api.lights extinction", error);
  }
}
