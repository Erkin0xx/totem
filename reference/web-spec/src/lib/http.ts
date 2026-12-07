import type { z } from "zod";
import type { ApiErrorBody } from "@/lib/contracts/common";

export function json<T>(body: T, init?: ResponseInit): Response {
  return Response.json(body, {
    ...init,
    headers: { "Cache-Control": "no-store", ...init?.headers },
  });
}

export function apiError(status: number, code: string, message: string): Response {
  const body: ApiErrorBody = { error: { code, message } };
  return json(body, { status });
}

export type Parsed<T> = { ok: true; data: T } | { ok: false; response: Response };

/** Lit et valide un corps JSON. Ne renvoie jamais le detail zod au client. */
export async function parseBody<S extends z.ZodType>(
  request: Request,
  schema: S,
): Promise<Parsed<z.infer<S>>> {
  let raw: unknown;
  try {
    raw = await request.json();
  } catch {
    return { ok: false, response: apiError(400, "invalid_json", "Corps JSON invalide") };
  }
  const result = schema.safeParse(raw);
  if (!result.success) {
    return { ok: false, response: apiError(400, "invalid_body", "Donnees invalides") };
  }
  return { ok: true, data: result.data };
}
