import { RecipeInputSchema } from "@/lib/contracts/data";
import { withRepositories } from "@/lib/data/api";
import { json, parseBody } from "@/lib/http";

export async function GET() {
  return withRepositories("recipes.list", async ({ recipes }) => json(await recipes.list()));
}

export async function POST(request: Request) {
  const parsed = await parseBody(request, RecipeInputSchema);
  if (!parsed.ok) return parsed.response;
  return withRepositories("recipes.create", async ({ recipes }) =>
    json(await recipes.create(parsed.data), { status: 201 }),
  );
}
