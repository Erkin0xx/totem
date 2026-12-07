import { withRepositories } from "@/lib/data/api";
import { json } from "@/lib/http";

export async function GET() {
  return withRepositories("lamps.list", async ({ lamps }) => json(await lamps.list()));
}
