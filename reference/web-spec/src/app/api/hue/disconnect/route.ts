import { hueErrorResponse } from "@/lib/hue/http";
import { disconnectHue } from "@/lib/hue/service";
import { json } from "@/lib/http";

export async function POST() {
  try {
    await disconnectHue();
    return json({ ok: true });
  } catch (error) {
    return hueErrorResponse("api.hue deconnexion", error);
  }
}
