import { withRepositories } from "@/lib/data/api";
import { json } from "@/lib/http";

export async function GET() {
  return withRepositories("modes.list", async ({ modes }) => json(await modes.list()));
}
