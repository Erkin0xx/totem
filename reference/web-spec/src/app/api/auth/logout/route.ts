import { cookies } from "next/headers";
import { SESSION_COOKIE } from "@/lib/auth/session";
import { json } from "@/lib/http";

export async function POST() {
  const cookieStore = await cookies();
  cookieStore.delete(SESSION_COOKIE);
  return json({ ok: true });
}
