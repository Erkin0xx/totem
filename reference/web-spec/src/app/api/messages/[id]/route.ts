import { IdParamSchema, notFound, withRepositories } from "@/lib/data/api";
import { json } from "@/lib/http";

const NOT_FOUND = "Message introuvable";

export async function DELETE(_request: Request, ctx: RouteContext<"/api/messages/[id]">) {
  const id = IdParamSchema.safeParse((await ctx.params).id);
  if (!id.success) return notFound(NOT_FOUND);
  return withRepositories("messages.remove", async ({ messages }) =>
    (await messages.remove(id.data)) ? json({ ok: true }) : notFound(NOT_FOUND),
  );
}
