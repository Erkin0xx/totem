import { afterEach, describe, expect, it, vi } from "vitest";
import { HUE_CREATE_KEY_URL, HUE_LINK_BUTTON_URL, HUE_TOKEN_URL } from "./constants";
import { HueError, HueNotConnectedError } from "./errors";
import { createHueAuth } from "./oauth";
import { createOAuthState, oauthStateMatches } from "./oauth-state";
import { createMemoryHueTokenStore, type HueAuthRecord } from "./token-store";

const NOW = Date.parse("2026-12-06T12:00:00.000Z");
const MINUTE = 60_000;
const config = { clientId: "client-id", clientSecret: "client-secret" };

function record(expiresInMs: number): HueAuthRecord {
  return {
    accessToken: "acces-1",
    refreshToken: "rafraichissement-1",
    expiresAt: new Date(NOW + expiresInMs).toISOString(),
    applicationKey: "cle-application",
  };
}

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

type FetchMock = ReturnType<typeof vi.fn<typeof fetch>>;

function callOf(fetchMock: FetchMock, index: number) {
  const call = fetchMock.mock.calls[index];
  if (!call) throw new Error(`appel ${index} absent`);
  const [url, init] = call;
  return { url: String(url), init: init ?? {}, headers: new Headers(init?.headers) };
}

afterEach(() => {
  vi.restoreAllMocks();
});

describe("URL d'autorisation", () => {
  it("porte le client, le type de reponse et l'etat", () => {
    const auth = createHueAuth({ config, store: createMemoryHueTokenStore() });
    const url = new URL(auth.authorizeUrl("etat 123"));
    expect(`${url.origin}${url.pathname}`).toBe("https://api.meethue.com/v2/oauth2/authorize");
    expect(Object.fromEntries(url.searchParams)).toEqual({
      client_id: "client-id",
      response_type: "code",
      state: "etat 123",
    });
  });

  it("genere un etat aleatoire et le compare strictement", () => {
    const state = createOAuthState();
    expect(state).toMatch(/^[0-9a-f]{64}$/);
    expect(createOAuthState()).not.toBe(state);
    expect(oauthStateMatches(state, state)).toBe(true);
    expect(oauthStateMatches(state, `${state.slice(0, -1)}x`)).toBe(false);
    expect(oauthStateMatches(undefined, state)).toBe(false);
    expect(oauthStateMatches(state, null)).toBe(false);
    expect(oauthStateMatches("", "")).toBe(false);
  });
});

describe("liaison du compte", () => {
  it("echange le code, cree la cle d'application et enregistre la liaison", async () => {
    const store = createMemoryHueTokenStore();
    const fetchMock = vi
      .fn<typeof fetch>()
      .mockResolvedValueOnce(
        jsonResponse({
          access_token: "acces-1",
          refresh_token: "rafraichissement-1",
          expires_in: 604800,
          token_type: "bearer",
        }),
      )
      .mockResolvedValueOnce(jsonResponse([{ success: { "/config/linkbutton": true } }]))
      .mockResolvedValueOnce(jsonResponse([{ success: { username: "cle-application" } }]));
    const auth = createHueAuth({ config, store, fetch: fetchMock, now: () => NOW });

    await auth.connect("code-recu");

    const token = callOf(fetchMock, 0);
    expect(token.url).toBe(HUE_TOKEN_URL);
    expect(token.init.method).toBe("POST");
    expect(token.headers.get("Authorization")).toBe(
      `Basic ${Buffer.from("client-id:client-secret").toString("base64")}`,
    );
    expect(token.headers.get("Content-Type")).toBe("application/x-www-form-urlencoded");
    expect(Object.fromEntries(new URLSearchParams(String(token.init.body)))).toEqual({
      grant_type: "authorization_code",
      code: "code-recu",
    });

    const link = callOf(fetchMock, 1);
    expect(link.url).toBe(HUE_LINK_BUTTON_URL);
    expect(link.init.method).toBe("PUT");
    expect(link.headers.get("Authorization")).toBe("Bearer acces-1");
    expect(JSON.parse(String(link.init.body))).toEqual({ linkbutton: true });

    const key = callOf(fetchMock, 2);
    expect(key.url).toBe(HUE_CREATE_KEY_URL);
    expect(key.init.method).toBe("POST");
    expect(JSON.parse(String(key.init.body))).toEqual({ devicetype: "totem#ipad" });

    expect(await store.get()).toEqual({
      accessToken: "acces-1",
      refreshToken: "rafraichissement-1",
      expiresAt: new Date(NOW + 604800 * 1000).toISOString(),
      applicationKey: "cle-application",
    });
    expect(await auth.connection()).toEqual({
      connected: true,
      expiresAt: new Date(NOW + 604800 * 1000).toISOString(),
    });
  });

  it("n'enregistre rien si le pont refuse la cle d'application", async () => {
    const store = createMemoryHueTokenStore();
    const fetchMock = vi
      .fn<typeof fetch>()
      .mockResolvedValueOnce(
        jsonResponse({ access_token: "a", refresh_token: "r", expires_in: 3600 }),
      )
      .mockResolvedValueOnce(jsonResponse([{ success: { "/config/linkbutton": true } }]))
      .mockResolvedValueOnce(
        jsonResponse([{ error: { type: 101, description: "link button not pressed" } }]),
      );
    const auth = createHueAuth({ config, store, fetch: fetchMock, now: () => NOW });

    await expect(auth.connect("code")).rejects.toThrow(/link button not pressed/);
    expect(await store.get()).toBeNull();
  });

  it("echoue proprement quand l'echange du code est refuse", async () => {
    const store = createMemoryHueTokenStore();
    const fetchMock = vi.fn<typeof fetch>(async () =>
      jsonResponse({ error: "invalid_grant" }, 400),
    );
    const auth = createHueAuth({ config, store, fetch: fetchMock });
    await expect(auth.connect("code")).rejects.toThrow("HTTP 400 (invalid_grant)");
    await expect(auth.connect("code")).rejects.toBeInstanceOf(HueError);
    expect(await store.get()).toBeNull();
  });
});

describe("jeton d'acces", () => {
  it("signale l'absence de liaison", async () => {
    const fetchMock = vi.fn<typeof fetch>();
    const auth = createHueAuth({ config, store: createMemoryHueTokenStore(), fetch: fetchMock });
    await expect(auth.getCredentials()).rejects.toBeInstanceOf(HueNotConnectedError);
    expect(await auth.connection()).toEqual({ connected: false, expiresAt: null });
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("ne rafraichit pas un jeton valide plus de cinq minutes", async () => {
    const fetchMock = vi.fn<typeof fetch>();
    const auth = createHueAuth({
      config,
      store: createMemoryHueTokenStore(record(6 * MINUTE)),
      fetch: fetchMock,
      now: () => NOW,
    });
    expect(await auth.getCredentials()).toEqual({
      accessToken: "acces-1",
      applicationKey: "cle-application",
    });
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("rafraichit un jeton qui expire dans moins de cinq minutes et garde la cle d'application", async () => {
    const store = createMemoryHueTokenStore(record(4 * MINUTE));
    const fetchMock = vi.fn<typeof fetch>().mockResolvedValueOnce(
      jsonResponse({
        access_token: "acces-2",
        refresh_token: "rafraichissement-2",
        expires_in: "604800",
      }),
    );
    const auth = createHueAuth({ config, store, fetch: fetchMock, now: () => NOW });

    expect(await auth.getCredentials()).toEqual({
      accessToken: "acces-2",
      applicationKey: "cle-application",
    });

    const refresh = callOf(fetchMock, 0);
    expect(refresh.url).toBe(HUE_TOKEN_URL);
    expect(refresh.headers.get("Authorization")).toMatch(/^Basic /);
    expect(Object.fromEntries(new URLSearchParams(String(refresh.init.body)))).toEqual({
      grant_type: "refresh_token",
      refresh_token: "rafraichissement-1",
    });
    expect(await store.get()).toEqual({
      accessToken: "acces-2",
      refreshToken: "rafraichissement-2",
      expiresAt: new Date(NOW + 604800 * 1000).toISOString(),
      applicationKey: "cle-application",
    });
  });

  it("garde l'ancien jeton de rafraichissement si la reponse n'en donne pas", async () => {
    const store = createMemoryHueTokenStore(record(-MINUTE));
    const fetchMock = vi
      .fn<typeof fetch>()
      .mockResolvedValueOnce(jsonResponse({ access_token: "acces-2" }));
    const auth = createHueAuth({ config, store, fetch: fetchMock, now: () => NOW });
    await auth.getCredentials();
    expect(await store.get()).toMatchObject({
      accessToken: "acces-2",
      refreshToken: "rafraichissement-1",
      expiresAt: new Date(NOW + 3600 * 1000).toISOString(),
    });
  });

  it("ne lance qu'un rafraichissement pour des appels simultanes", async () => {
    const store = createMemoryHueTokenStore(record(MINUTE));
    let release: (response: Response) => void = () => undefined;
    const fetchMock = vi.fn<typeof fetch>().mockImplementation(
      () =>
        new Promise<Response>((resolve) => {
          release = resolve;
        }),
    );
    const auth = createHueAuth({ config, store, fetch: fetchMock, now: () => NOW });

    const pending = Promise.all([
      auth.getCredentials(),
      auth.getCredentials(),
      auth.getCredentials(),
    ]);
    await vi.waitFor(() => expect(fetchMock).toHaveBeenCalledTimes(1));
    release(
      jsonResponse({
        access_token: "acces-2",
        refresh_token: "rafraichissement-2",
        expires_in: 604800,
      }),
    );

    const results = await pending;
    expect(results.map((credentials) => credentials.accessToken)).toEqual([
      "acces-2",
      "acces-2",
      "acces-2",
    ]);
    expect(fetchMock).toHaveBeenCalledTimes(1);

    await auth.getCredentials();
    expect(fetchMock).toHaveBeenCalledTimes(1);
  });

  it("supprime la liaison quand Hue refuse le rafraichissement", async () => {
    const store = createMemoryHueTokenStore(record(MINUTE));
    const fetchMock = vi
      .fn<typeof fetch>()
      .mockResolvedValueOnce(jsonResponse({ error: "invalid_grant" }, 400));
    const auth = createHueAuth({ config, store, fetch: fetchMock, now: () => NOW });
    vi.spyOn(console, "warn").mockImplementation(() => undefined);

    await expect(auth.getCredentials()).rejects.toBeInstanceOf(HueNotConnectedError);
    expect(await store.get()).toBeNull();
  });

  it("garde la liaison quand ce sont les identifiants de l'app qui sont refuses", async () => {
    const store = createMemoryHueTokenStore(record(-MINUTE));
    const fetchMock = vi.fn<typeof fetch>(async () =>
      jsonResponse({ error: "invalid_client" }, 401),
    );
    const auth = createHueAuth({ config, store, fetch: fetchMock, now: () => NOW });

    await expect(auth.getCredentials()).rejects.toThrow("HTTP 401 (invalid_client)");
    expect(await store.get()).not.toBeNull();
  });

  it("continue avec le jeton courant si le rafraichissement echoue sans refus et qu'il est encore valide", async () => {
    const store = createMemoryHueTokenStore(record(MINUTE));
    const fetchMock = vi.fn<typeof fetch>().mockRejectedValue(new TypeError("fetch failed"));
    const auth = createHueAuth({ config, store, fetch: fetchMock, now: () => NOW });
    vi.spyOn(console, "warn").mockImplementation(() => undefined);

    expect((await auth.getCredentials()).accessToken).toBe("acces-1");
    expect(await store.get()).toEqual(record(MINUTE));
  });

  it("continue avec le jeton courant si Hue repond 503 et qu'il est encore valide", async () => {
    const store = createMemoryHueTokenStore(record(MINUTE));
    const fetchMock = vi.fn<typeof fetch>(
      async () => new Response("indisponible", { status: 503 }),
    );
    const auth = createHueAuth({ config, store, fetch: fetchMock, now: () => NOW });
    vi.spyOn(console, "warn").mockImplementation(() => undefined);

    expect((await auth.getCredentials()).accessToken).toBe("acces-1");
    expect(await store.get()).toEqual(record(MINUTE));
  });

  it("remonte l'erreur reseau quand le jeton est deja expire, sans perdre la liaison", async () => {
    const store = createMemoryHueTokenStore(record(-MINUTE));
    const fetchMock = vi.fn<typeof fetch>().mockRejectedValue(new TypeError("fetch failed"));
    const auth = createHueAuth({ config, store, fetch: fetchMock, now: () => NOW });

    await expect(auth.getCredentials()).rejects.toThrow("fetch failed");
    expect(await store.get()).not.toBeNull();
  });

  it("n'ecrit jamais de jeton dans les logs", async () => {
    const lines: string[] = [];
    for (const level of ["log", "warn", "error"] as const) {
      vi.spyOn(console, level).mockImplementation((...args: unknown[]) => {
        lines.push(args.join(" "));
      });
    }
    const store = createMemoryHueTokenStore(record(MINUTE));
    const fetchMock = vi.fn<typeof fetch>().mockResolvedValueOnce(
      jsonResponse({
        access_token: "acces-2",
        refresh_token: "rafraichissement-2",
        expires_in: 60,
      }),
    );
    const auth = createHueAuth({ config, store, fetch: fetchMock, now: () => NOW });
    await auth.getCredentials();
    await auth.disconnect();

    expect(lines.length).toBeGreaterThan(0);
    expect(lines.join("\n")).not.toMatch(/acces-|rafraichissement-|client-secret|cle-application/);
    expect(await store.get()).toBeNull();
  });
});
