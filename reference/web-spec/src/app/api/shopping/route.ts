import { ShoppingItemInputSchema } from "@/lib/contracts/data";
import { UnknownRecipeError } from "@/lib/data";
import { withRepositories } from "@/lib/data/api";
import { apiError, json, parseBody } from "@/lib/http";

export async function GET() {
  return withRepositories("shopping.list", async ({ shopping }) => json(await shopping.list()));
}

export async function POST(request: Request) {
  const parsed = await parseBody(request, ShoppingItemInputSchema);
  if (!parsed.ok) return parsed.response;
  return withRepositories("shopping.create", async ({ shopping }) => {
    try {
      return json(await shopping.create(parsed.data), { status: 201 });
    } catch (error) {
      if (error instanceof UnknownRecipeError) {
        return apiError(400, "unknown_recipe", "Recette liee introuvable");
      }
      throw error;
    }
  });
}
