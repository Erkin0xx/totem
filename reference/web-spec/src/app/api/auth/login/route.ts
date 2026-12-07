import { cookies } from "next/headers";
import { z } from "zod";
import {
  SESSION_COOKIE,
  SESSION_MAX_AGE_SEC,
  authConfig,
  createSessionToken,
  passcodeMatches,
} from "@/lib/auth/session";
import { apiError, json, parseBody } from "@/lib/http";
import { log } from "@/lib/log";

const BodySchema = z.object({ passcode: z.string().min(1).max(64) });

const WINDOW_MS = 5 * 60 * 1000;
const MAX_ATTEMPTS = 8;
const attempts = new Map<string, { count: number; resetAt: number }>();

function tooManyAttempts(key: string, now: number): boolean {
  const entry = attempts.get(key);
  if (!entry || entry.resetAt < now) {
    attempts.set(key, { count: 1, resetAt: now + WINDOW_MS });
    return false;
  }
  entry.count += 1;
  return entry.count > MAX_ATTEMPTS;
}

function isHttps(request: Request): boolean {
  const forwarded = request.headers.get("x-forwarded-proto");
  if (forwarded) return forwarded.split(",")[0]?.trim() === "https";
  return new URL(request.url).protocol === "https:";
}

export async function POST(request: Request) {
  const config = authConfig();
  if (config.mode === "open") return json({ ok: true });
  if (config.mode === "misconfigured") {
    return apiError(503, "misconfigured", "Configuration manquante");
  }

  const client = request.headers.get("x-forwarded-for")?.split(",")[0]?.trim() || "local";
  if (tooManyAttempts(client, Date.now())) {
    log.warn("auth.login trop de tentatives", client);
    return apiError(429, "too_many_attempts", "Trop de tentatives, reessaie dans quelques minutes");
  }

  const parsed = await parseBody(request, BodySchema);
  if (!parsed.ok) return parsed.response;
  if (!(await passcodeMatches(parsed.data.passcode, config))) {
    return apiError(401, "invalid_passcode", "Code incorrect");
  }

  attempts.delete(client);
  const cookieStore = await cookies();
  cookieStore.set(SESSION_COOKIE, await createSessionToken(config.secret), {
    httpOnly: true,
    sameSite: "lax",
    // Sur le reseau local en HTTP (http://mac.local:3000), Safari refuserait un cookie "secure".
    secure: isHttps(request),
    path: "/",
    maxAge: SESSION_MAX_AGE_SEC,
  });
  return json({ ok: true });
}
