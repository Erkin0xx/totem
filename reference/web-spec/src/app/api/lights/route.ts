import { connection } from "next/server";
import { hueErrorResponse } from "@/lib/hue/http";
import { getLightsService } from "@/lib/hue/service";
import { json } from "@/lib/http";

export async function GET() {
  await connection();
  try {
    return json(await getLightsService().getLights());
  } catch (error) {
    return hueErrorResponse("api.lights lecture", error);
  }
}
