import { ShoppingItemPatchSchema } from "@/lib/contracts/data";
import { IdParamSchema, notFound, withRepositories } from "@/lib/data/api";
import { json, parseBody } from "@/lib/http";

const NOT_FOUND = "Article introuvable";

export async function PATCH(request: Request, ctx: RouteContext<"/api/shopping/[id]">) {
  const id = IdParamSchema.safeParse((await ctx.params).id);
  if (!id.success) return notFound(NOT_FOUND);
  const parsed = await parseBody(request, ShoppingItemPatchSchema);
  if (!parsed.ok) return parsed.response;
  return withRepositories("shopping.update", async ({ shopping }) => {
    const item = await shopping.update(id.data, parsed.data);
    return item ? json(item) : notFound(NOT_FOUND);
  });
}

export async function DELETE(_request: Request, ctx: RouteContext<"/api/shopping/[id]">) {
  const id = IdParamSchema.safeParse((await ctx.params).id);
  if (!id.success) return notFound(NOT_FOUND);
  return withRepositories("shopping.remove", async ({ shopping }) =>
    (await shopping.remove(id.data)) ? json({ ok: true }) : notFound(NOT_FOUND),
  );
}
