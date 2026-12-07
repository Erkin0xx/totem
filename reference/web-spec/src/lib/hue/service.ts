import "server-only";
import type { HueStatus } from "@/lib/contracts/lights";
import { env, features } from "@/lib/env";
import { createClipClient } from "./clip";
import { createDemoLightsService } from "./demo";
import { HueError } from "./errors";
import { createLiveLightsService, type LiveLightsService } from "./live";
import { createHueAuth, type HueAuth } from "./oauth";
import { singleton } from "./singleton";
import { createFileHueTokenStore, type HueTokenStore } from "./token-store";
import type { LightsService } from "./types";

/** Point de bascule vers Supabase : renvoyer ici l'adaptateur de la table `hue_auth` quand il existera. */
function getTokenStore(): HueTokenStore {
  return singleton("token-store", createFileHueTokenStore);
}

function getAuth(): HueAuth {
  return singleton("auth", () => {
    const { clientId, clientSecret } = env.hue;
    if (!clientId || !clientSecret) throw new HueError("Hue n'est pas configure");
    return createHueAuth({ config: { clientId, clientSecret }, store: getTokenStore() });
  });
}

function getLive(): LiveLightsService {
  return singleton("live", () =>
    createLiveLightsService({
      clip: createClipClient({ getCredentials: () => getAuth().getCredentials() }),
    }),
  );
}

function getDemo(): LightsService {
  return singleton("demo", createDemoLightsService);
}

/** Facade unique des routes : le pont Hue quand il est configure, sinon le jeu de demonstration. */
export function getLightsService(): LightsService {
  return features.hueConfigured && !env.forceDemo ? getLive() : getDemo();
}

export async function getHueStatus(): Promise<HueStatus> {
  if (!features.hueConfigured) return { configured: false, connected: false, expiresAt: null };
  return { configured: true, ...(await getAuth().connection()) };
}

export function hueAuthorizeUrl(state: string): string {
  return getAuth().authorizeUrl(state);
}

export async function completeHueAuthorization(code: string): Promise<void> {
  await getAuth().connect(code);
  getLive().reset();
}

export async function disconnectHue(): Promise<void> {
  if (!features.hueConfigured) return;
  await getAuth().disconnect();
  getLive().reset();
}

/** Page de retour apres le parcours OAuth, sur l'origine publique de l'URL de retour declaree chez Hue. */
export function hueReturnUrl(result: "ok" | "erreur", requestUrl: string): URL {
  return new URL(`/reglages?hue=${result}`, env.hue.redirectUri ?? requestUrl);
}

export function isHueConfigured(): boolean {
  return features.hueConfigured;
}
