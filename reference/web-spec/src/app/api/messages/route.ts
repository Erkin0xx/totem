import { z } from "zod";
import { MessageInputSchema } from "@/lib/contracts/data";
import { withRepositories } from "@/lib/data/api";
import { normalizeMessageInput } from "@/lib/data/rules";
import { apiError, json, parseBody } from "@/lib/http";

const QuerySchema = z.object({ all: z.enum(["0", "1"]).nullable() });

export async function GET(request: Request) {
  const query = QuerySchema.safeParse({ all: new URL(request.url).searchParams.get("all") });
  if (!query.success) return apiError(400, "invalid_query", "Parametre all invalide");
  const visibleAt = query.data.all === "1" ? null : new Date();
  return withRepositories("messages.list", async ({ messages }) =>
    json(await messages.list({ visibleAt })),
  );
}

export async function POST(request: Request) {
  const parsed = await parseBody(request, MessageInputSchema);
  if (!parsed.ok) return parsed.response;
  const input = normalizeMessageInput(parsed.data);
  if (!input) return apiError(400, "invalid_body", "Donnees invalides");
  return withRepositories("messages.create", async ({ messages }) =>
    json(await messages.create(input), { status: 201 }),
  );
}
