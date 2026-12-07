import { ModeNameSchema, ModeSettingsInputSchema } from "@/lib/contracts/data";
import { notFound, withRepositories } from "@/lib/data/api";
import { json, parseBody } from "@/lib/http";

const NOT_FOUND = "Mode inconnu";

export async function GET(_request: Request, ctx: RouteContext<"/api/modes/[name]">) {
  const name = ModeNameSchema.safeParse((await ctx.params).name);
  if (!name.success) return notFound(NOT_FOUND);
  return withRepositories("modes.get", async ({ modes }) => json(await modes.get(name.data)));
}

export async function PUT(request: Request, ctx: RouteContext<"/api/modes/[name]">) {
  const name = ModeNameSchema.safeParse((await ctx.params).name);
  if (!name.success) return notFound(NOT_FOUND);
  const parsed = await parseBody(request, ModeSettingsInputSchema);
  if (!parsed.ok) return parsed.response;
  return withRepositories("modes.put", async ({ modes }) =>
    json(await modes.put(name.data, parsed.data)),
  );
}
