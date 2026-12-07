import { hueErrorResponse } from "@/lib/hue/http";
import { getLightsService } from "@/lib/hue/service";
import { json } from "@/lib/http";

export async function POST(_request: Request, ctx: RouteContext<"/api/scenes/[id]/activate">) {
  const { id } = await ctx.params;
  try {
    await getLightsService().activateScene(id);
    return json({ ok: true });
  } catch (error) {
    return hueErrorResponse("api.scenes activation", error);
  }
}
