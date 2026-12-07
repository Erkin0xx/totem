import "server-only";
import { z } from "zod";
import { log } from "@/lib/log";
import {
  HUE_AUTHORIZE_URL,
  HUE_CREATE_KEY_URL,
  HUE_DEFAULT_ACCESS_TTL_SEC,
  HUE_DEVICE_TYPE,
  HUE_LINK_BUTTON_URL,
  HUE_REFRESH_MARGIN_MS,
  HUE_REQUEST_TIMEOUT_MS,
  HUE_TOKEN_AUTH_SCHEME,
  HUE_TOKEN_URL,
} from "./constants";
import { HueError, HueNotConnectedError } from "./errors";
import type { HueAuthRecord, HueTokenStore } from "./token-store";

export type HueOAuthConfig = { clientId: string; clientSecret: string };
export type HueCredentials = { accessToken: string; applicationKey: string };
export type HueConnection = { connected: boolean; expiresAt: string | null };

type Deps = {
  config: HueOAuthConfig;
  store: HueTokenStore;
  fetch?: typeof fetch;
  now?: () => number;
};

const TokenResponseSchema = z.object({
  access_token: z.string().min(1),
  refresh_token: z.string().min(1).optional(),
  expires_in: z.coerce.number().positive().optional(),
  access_token_expires_in: z.coerce.number().positive().optional(),
});
type TokenResponse = z.infer<typeof TokenResponseSchema>;

/** Erreur OAuth standard, par exemple `invalid_grant` ou `invalid_client`. */
const TokenErrorSchema = z.object({ error: z.string().max(64) });

type TokenFailure = { ok: false; status: number; code: string | null };
type TokenResult = { ok: true; token: TokenResponse } | TokenFailure;

const BridgeResultSchema = z.array(
  z.object({
    success: z.record(z.string(), z.unknown()).optional(),
    error: z.object({ description: z.string().optional() }).optional(),
  }),
);

export type HueAuth = ReturnType<typeof createHueAuth>;

export function createHueAuth(deps: Deps) {
  const { config, store } = deps;
  const doFetch: typeof fetch = (...args) => (deps.fetch ?? fetch)(...args);
  const now = deps.now ?? Date.now;
  let refreshing: Promise<HueAuthRecord> | null = null;

  function authorizeUrl(state: string): string {
    const params = new URLSearchParams({
      client_id: config.clientId,
      response_type: "code",
      state,
    });
    return `${HUE_AUTHORIZE_URL}?${params.toString()}`;
  }

  /** Appel du point d'acces de jeton. Un refus (4xx, 5xx) est rendu comme resultat, une panne reseau est levee. */
  async function requestToken(params: Record<string, string>): Promise<TokenResult> {
    const basic = Buffer.from(`${config.clientId}:${config.clientSecret}`).toString("base64");
    const response = await doFetch(HUE_TOKEN_URL, {
      method: "POST",
      headers: {
        Authorization: `${HUE_TOKEN_AUTH_SCHEME} ${basic}`,
        "Content-Type": "application/x-www-form-urlencoded",
        Accept: "application/json",
      },
      body: new URLSearchParams(params).toString(),
      cache: "no-store",
      signal: AbortSignal.timeout(HUE_REQUEST_TIMEOUT_MS),
    });
    const body: unknown = await response.json().catch(() => null);
    if (!response.ok) {
      const code = TokenErrorSchema.safeParse(body);
      return { ok: false, status: response.status, code: code.success ? code.data.error : null };
    }
    const parsed = TokenResponseSchema.safeParse(body);
    if (!parsed.success) throw new HueError("Reponse de jeton Hue inattendue");
    return { ok: true, token: parsed.data };
  }

  function tokenFailure(result: TokenFailure): HueError {
    const code = result.code ? ` (${result.code})` : "";
    return new HueError(`Point d'acces de jeton Hue : HTTP ${result.status}${code}`, result.status);
  }

  function expiryOf(token: TokenResponse): string {
    const ttlSec = token.expires_in ?? token.access_token_expires_in ?? HUE_DEFAULT_ACCESS_TTL_SEC;
    return new Date(now() + ttlSec * 1000).toISOString();
  }

  async function bridgeCall(
    url: string,
    method: "PUT" | "POST",
    accessToken: string,
    body: unknown,
  ) {
    const response = await doFetch(url, {
      method,
      headers: { Authorization: `Bearer ${accessToken}`, "Content-Type": "application/json" },
      body: JSON.stringify(body),
      cache: "no-store",
      signal: AbortSignal.timeout(HUE_REQUEST_TIMEOUT_MS),
    });
    if (!response.ok)
      throw new HueError(`Pont Hue distant : HTTP ${response.status}`, response.status);
    const raw: unknown = await response.json().catch(() => null);
    const parsed = BridgeResultSchema.safeParse(Array.isArray(raw) ? raw : [raw]);
    if (!parsed.success) throw new HueError("Reponse du pont Hue inattendue");
    const failure = parsed.data.find((item) => item.error);
    if (failure) {
      throw new HueError(`Pont Hue distant : ${failure.error?.description ?? "erreur"}`);
    }
    return parsed.data;
  }

  /** Simule l'appui sur le bouton du pont, puis cree la cle d'application exigee par CLIP v2. */
  async function createApplicationKey(accessToken: string): Promise<string> {
    await bridgeCall(HUE_LINK_BUTTON_URL, "PUT", accessToken, { linkbutton: true });
    const result = await bridgeCall(HUE_CREATE_KEY_URL, "POST", accessToken, {
      devicetype: HUE_DEVICE_TYPE,
    });
    const username = result
      .map((item) => item.success?.username)
      .find((value) => typeof value === "string");
    if (!username) throw new HueError("Cle d'application Hue absente de la reponse");
    return username;
  }

  /** Fin du parcours OAuth : echange le code, cree la cle d'application, enregistre la liaison. */
  async function connect(code: string): Promise<void> {
    const result = await requestToken({ grant_type: "authorization_code", code });
    if (!result.ok) throw tokenFailure(result);
    const { token } = result;
    if (!token.refresh_token) throw new HueError("Jeton de rafraichissement Hue absent");
    const applicationKey = await createApplicationKey(token.access_token);
    await store.set({
      accessToken: token.access_token,
      refreshToken: token.refresh_token,
      expiresAt: expiryOf(token),
      applicationKey,
    });
    log.info("hue.oauth compte relie");
  }

  function remainingMs(record: HueAuthRecord): number {
    const expiresAt = Date.parse(record.expiresAt);
    return Number.isFinite(expiresAt) ? expiresAt - now() : Number.NEGATIVE_INFINITY;
  }

  async function refresh(): Promise<HueAuthRecord> {
    const record = await store.get();
    if (!record) throw new HueNotConnectedError();
    if (remainingMs(record) > HUE_REFRESH_MARGIN_MS) return record;

    let result: TokenResult;
    try {
      result = await requestToken({
        grant_type: "refresh_token",
        refresh_token: record.refreshToken,
      });
    } catch (error) {
      if (remainingMs(record) <= 0) throw error;
      log.warn("hue.oauth rafraichissement en echec, jeton courant encore valide", error);
      return record;
    }

    if (!result.ok) {
      // Jeton de rafraichissement refuse : la liaison est perdue, il faut relier le compte.
      // Un 401 `invalid_client` vient des identifiants de l'app, pas du jeton : la liaison est gardee.
      if (result.status === 400 || result.code === "invalid_grant") {
        log.warn(
          "hue.oauth rafraichissement refuse, liaison supprimee",
          result.code ?? result.status,
        );
        await store.clear();
        throw new HueNotConnectedError();
      }
      if (remainingMs(record) <= 0) throw tokenFailure(result);
      log.warn("hue.oauth rafraichissement en echec, jeton courant encore valide", result.status);
      return record;
    }
    const { token } = result;

    const next: HueAuthRecord = {
      accessToken: token.access_token,
      refreshToken: token.refresh_token ?? record.refreshToken,
      expiresAt: expiryOf(token),
      applicationKey: record.applicationKey,
    };
    await store.set(next);
    log.info("hue.oauth jeton rafraichi", { expiresAt: next.expiresAt });
    return next;
  }

  /** Jeton d'acces valide et cle d'application. Un seul rafraichissement tourne a la fois. */
  async function getCredentials(): Promise<HueCredentials> {
    let record = await store.get();
    if (!record) throw new HueNotConnectedError();
    if (remainingMs(record) <= HUE_REFRESH_MARGIN_MS) {
      refreshing ??= refresh().finally(() => {
        refreshing = null;
      });
      record = await refreshing;
    }
    return { accessToken: record.accessToken, applicationKey: record.applicationKey };
  }

  async function connection(): Promise<HueConnection> {
    const record = await store.get();
    return { connected: record !== null, expiresAt: record?.expiresAt ?? null };
  }

  async function disconnect(): Promise<void> {
    await store.clear();
    log.info("hue.oauth liaison supprimee");
  }

  return { authorizeUrl, connect, getCredentials, connection, disconnect };
}
