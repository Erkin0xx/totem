import { LightPatchSchema } from "@/lib/contracts/lights";
import { hueErrorResponse } from "@/lib/hue/http";
import { getLightsService } from "@/lib/hue/service";
import { json, parseBody } from "@/lib/http";

export async function PATCH(request: Request, ctx: RouteContext<"/api/lights/[id]">) {
  const { id } = await ctx.params;
  const parsed = await parseBody(request, LightPatchSchema);
  if (!parsed.ok) return parsed.response;
  try {
    return json(await getLightsService().updateLight(id, parsed.data));
  } catch (error) {
    return hueErrorResponse("api.lights modification", error);
  }
}
