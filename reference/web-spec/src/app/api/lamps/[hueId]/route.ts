import { LampPositionInputSchema } from "@/lib/contracts/data";
import { HueIdParamSchema, notFound, withRepositories } from "@/lib/data/api";
import { apiError, json, parseBody } from "@/lib/http";

const NOT_FOUND = "Lampe introuvable";

export async function PUT(request: Request, ctx: RouteContext<"/api/lamps/[hueId]">) {
  const hueId = HueIdParamSchema.safeParse((await ctx.params).hueId);
  if (!hueId.success) return apiError(400, "invalid_params", "Identifiant de lampe invalide");
  const parsed = await parseBody(request, LampPositionInputSchema);
  if (!parsed.ok) return parsed.response;
  return withRepositories("lamps.upsert", async ({ lamps }) =>
    json(await lamps.upsert(hueId.data, parsed.data)),
  );
}

export async function DELETE(_request: Request, ctx: RouteContext<"/api/lamps/[hueId]">) {
  const hueId = HueIdParamSchema.safeParse((await ctx.params).hueId);
  if (!hueId.success) return notFound(NOT_FOUND);
  return withRepositories("lamps.remove", async ({ lamps }) =>
    (await lamps.remove(hueId.data)) ? json({ ok: true }) : notFound(NOT_FOUND),
  );
}
