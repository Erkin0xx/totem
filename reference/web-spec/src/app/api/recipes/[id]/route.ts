import { IdParamSchema, notFound, withRepositories } from "@/lib/data/api";
import { json } from "@/lib/http";

const NOT_FOUND = "Recette introuvable";

export async function GET(_request: Request, ctx: RouteContext<"/api/recipes/[id]">) {
  const id = IdParamSchema.safeParse((await ctx.params).id);
  if (!id.success) return notFound(NOT_FOUND);
  return withRepositories("recipes.get", async ({ recipes }) => {
    const recipe = await recipes.get(id.data);
    return recipe ? json(recipe) : notFound(NOT_FOUND);
  });
}

export async function DELETE(_request: Request, ctx: RouteContext<"/api/recipes/[id]">) {
  const id = IdParamSchema.safeParse((await ctx.params).id);
  if (!id.success) return notFound(NOT_FOUND);
  return withRepositories("recipes.remove", async ({ recipes }) =>
    (await recipes.remove(id.data)) ? json({ ok: true }) : notFound(NOT_FOUND),
  );
}
