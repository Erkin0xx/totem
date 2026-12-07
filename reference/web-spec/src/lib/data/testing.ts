import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import path from "node:path";
import { afterEach, beforeEach, vi } from "vitest";

/**
 * Utilitaire de test. `json-file.ts` lit TOTEM_DATA_DIR au chargement du module : chaque test recoit un
 * dossier temporaire neuf et un registre de modules vide, les modules sous test s'importent ensuite avec `import()`.
 */
export function withTemporaryDataDir(): { path: () => string } {
  let dir = "";
  beforeEach(async () => {
    dir = await mkdtemp(path.join(tmpdir(), "totem-data-"));
    vi.stubEnv("TOTEM_DATA_DIR", dir);
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_URL", "");
    vi.stubEnv("SUPABASE_SECRET_KEY", "");
    vi.resetModules();
  });
  afterEach(async () => {
    vi.useRealTimers();
    vi.restoreAllMocks();
    vi.unstubAllEnvs();
    await rm(dir, { recursive: true, force: true });
  });
  return { path: () => dir };
}

/** Fige l'horloge (Date uniquement, les acces disque restent reels). */
export function setNow(iso: string): void {
  vi.useFakeTimers({ toFake: ["Date"] });
  vi.setSystemTime(new Date(iso));
}

export function jsonRequest(url: string, method: string, body?: unknown): Request {
  return new Request(`http://totem.test${url}`, {
    method,
    headers: { "Content-Type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
}

export function params<T extends Record<string, string>>(value: T): { params: Promise<T> } {
  return { params: Promise.resolve(value) };
}
