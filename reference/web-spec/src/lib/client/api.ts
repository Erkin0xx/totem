import type { z } from "zod";

export type ApiErrorKind = "network" | "timeout" | "http" | "invalid";

export class ApiClientError extends Error {
  readonly kind: ApiErrorKind;
  readonly status: number | null;
  readonly code: string | null;

  constructor(message: string, kind: ApiErrorKind, status: number | null = null, code: string | null = null) {
    super(message);
    this.name = "ApiClientError";
    this.kind = kind;
    this.status = status;
    this.code = code;
  }
}

export type ApiRequestOptions = {
  method?: "GET" | "POST" | "PATCH" | "PUT" | "DELETE";
  body?: unknown;
  signal?: AbortSignal;
  timeoutMs?: number;
  fetchImpl?: typeof fetch;
};

const DEFAULT_TIMEOUT_MS = 10_000;

const STATUS_MESSAGES: Record<number, string> = {
  401: "Session expirée.",
  404: "Service indisponible.",
  429: "Trop de demandes, réessaie dans un instant.",
};

function messageFromBody(body: unknown): { code: string | null; message: string | null } {
  if (typeof body !== "object" || body === null || !("error" in body)) return { code: null, message: null };
  const error = (body as { error: unknown }).error;
  if (typeof error !== "object" || error === null) return { code: null, message: null };
  const { code, message } = error as { code?: unknown; message?: unknown };
  return {
    code: typeof code === "string" ? code : null,
    message: typeof message === "string" && message.trim() !== "" ? message : null,
  };
}

function leaveForLogin(): void {
  if (typeof window === "undefined" || window.location.pathname === "/login") return;
  const { pathname } = window.location;
  window.location.assign(pathname === "/" ? "/login" : `/login?next=${encodeURIComponent(pathname)}`);
}

/**
 * Appelle une route /api de Totem et valide la reponse avec le schema du contrat.
 * Leve toujours une ApiClientError dont le message peut etre affiche tel quel.
 */
export async function apiRequest<S extends z.ZodType>(
  path: string,
  schema: S,
  options: ApiRequestOptions = {},
): Promise<z.infer<S>> {
  const { method = "GET", body, signal, timeoutMs = DEFAULT_TIMEOUT_MS, fetchImpl = fetch } = options;
  const controller = new AbortController();
  let timedOut = false;
  const timer = setTimeout(() => {
    timedOut = true;
    controller.abort();
  }, timeoutMs);
  const forwardAbort = () => controller.abort();
  if (signal?.aborted) controller.abort();
  signal?.addEventListener("abort", forwardAbort, { once: true });

  let response: Response;
  try {
    response = await fetchImpl(path, {
      method,
      headers: {
        Accept: "application/json",
        ...(body === undefined ? {} : { "Content-Type": "application/json" }),
      },
      body: body === undefined ? undefined : JSON.stringify(body),
      cache: "no-store",
      credentials: "same-origin",
      signal: controller.signal,
    });
  } catch {
    if (timedOut) throw new ApiClientError("Le serveur met trop de temps à répondre.", "timeout");
    throw new ApiClientError("Connexion au serveur impossible.", "network");
  } finally {
    clearTimeout(timer);
    signal?.removeEventListener("abort", forwardAbort);
  }

  let payload: unknown = null;
  try {
    payload = await response.json();
  } catch {
    payload = null;
  }

  if (!response.ok) {
    const { code, message } = messageFromBody(payload);
    if (response.status === 401) leaveForLogin();
    const text = STATUS_MESSAGES[response.status] ?? message ?? `Le serveur a répondu par une erreur (${response.status}).`;
    throw new ApiClientError(text, "http", response.status, code);
  }

  const parsed = schema.safeParse(payload);
  if (!parsed.success) {
    throw new ApiClientError("Réponse inattendue du serveur.", "invalid", response.status);
  }
  return parsed.data;
}

export function apiGet<S extends z.ZodType>(path: string, schema: S, signal?: AbortSignal): Promise<z.infer<S>> {
  return apiRequest(path, schema, { signal });
}

export function apiSend<S extends z.ZodType>(
  method: "POST" | "PATCH" | "PUT" | "DELETE",
  path: string,
  schema: S,
  body?: unknown,
): Promise<z.infer<S>> {
  return apiRequest(path, schema, { method, body });
}

export function errorMessage(error: unknown, fallback = "Une erreur est survenue."): string {
  return error instanceof ApiClientError ? error.message : fallback;
}
