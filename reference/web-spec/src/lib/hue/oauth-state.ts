export const HUE_STATE_COOKIE = "totem_hue_state";
export const HUE_STATE_MAX_AGE_SEC = 10 * 60;

/** Etat anti-CSRF du parcours OAuth : 32 octets aleatoires en hexadecimal. */
export function createOAuthState(): string {
  const bytes = crypto.getRandomValues(new Uint8Array(32));
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
}

export function oauthStateMatches(expected: string | undefined, received: string | null): boolean {
  if (!expected || !received || expected.length !== received.length) return false;
  let diff = 0;
  for (let i = 0; i < expected.length; i += 1)
    diff |= expected.charCodeAt(i) ^ received.charCodeAt(i);
  return diff === 0;
}
