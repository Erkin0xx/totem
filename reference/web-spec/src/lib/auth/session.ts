// Garde provisoire par code d'acces, en attendant Supabase Auth.
// Utilise Web Crypto pour tourner aussi bien dans proxy.ts que dans les Route Handlers.

export const SESSION_COOKIE = "totem_session";
export const SESSION_MAX_AGE_SEC = 60 * 60 * 24 * 180;

export type AuthMode = "open" | "locked" | "misconfigured";

type AuthConfig = { mode: AuthMode; passcode: string; secret: string };

export function authConfig(): AuthConfig {
  const passcode = process.env.TOTEM_PASSCODE?.trim() ?? "";
  const secret = process.env.TOTEM_SESSION_SECRET?.trim() ?? "";
  const isProduction = process.env.NODE_ENV === "production";
  if (passcode && secret) return { mode: "locked", passcode, secret };
  if (isProduction) return { mode: "misconfigured", passcode, secret };
  if (passcode) return { mode: "locked", passcode, secret: `dev-${passcode}` };
  return { mode: "open", passcode, secret };
}

const encoder = new TextEncoder();

async function hmac(secret: string, message: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign("HMAC", key, encoder.encode(message));
  return Array.from(new Uint8Array(signature), (byte) => byte.toString(16).padStart(2, "0")).join("");
}

function sameString(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i += 1) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

export async function createSessionToken(secret: string, now = Date.now()): Promise<string> {
  const expiresAt = now + SESSION_MAX_AGE_SEC * 1000;
  return `${expiresAt}.${await hmac(secret, `session:${expiresAt}`)}`;
}

export async function verifySessionToken(
  token: string | undefined,
  secret: string,
  now = Date.now(),
): Promise<boolean> {
  if (!token) return false;
  const [rawExpiry, signature] = token.split(".");
  const expiresAt = Number(rawExpiry);
  if (!signature || !Number.isFinite(expiresAt) || expiresAt < now) return false;
  return sameString(signature, await hmac(secret, `session:${expiresAt}`));
}

/** Compare via HMAC pour ne pas fuiter la longueur ni le prefixe du code. */
export async function passcodeMatches(candidate: string, config: AuthConfig): Promise<boolean> {
  const [a, b] = await Promise.all([
    hmac(config.secret, `passcode:${candidate}`),
    hmac(config.secret, `passcode:${config.passcode}`),
  ]);
  return sameString(a, b);
}
