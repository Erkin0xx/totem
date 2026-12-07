import { connection } from "next/server";
import { hueErrorResponse } from "@/lib/hue/http";
import { getHueStatus } from "@/lib/hue/service";
import { json } from "@/lib/http";

export async function GET() {
  await connection();
  try {
    return json(await getHueStatus());
  } catch (error) {
    return hueErrorResponse("api.hue etat", error);
  }
}
