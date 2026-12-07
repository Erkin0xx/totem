import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

const fileRepositories = { source: "file" };
const supabaseRepositories = { source: "supabase" };

beforeEach(() => {
  vi.resetModules();
  vi.doMock("./file", () => ({ createFileRepositories: vi.fn(() => fileRepositories) }));
  vi.doMock("./supabase", () => ({
    createSupabaseRepositories: vi.fn(() => supabaseRepositories),
  }));
});

afterEach(() => {
  vi.doUnmock("./file");
  vi.doUnmock("./supabase");
  vi.unstubAllEnvs();
});

describe("getRepositories", () => {
  it("utilise les fichiers tant que Supabase n'est pas configure", async () => {
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_URL", "");
    vi.stubEnv("SUPABASE_SECRET_KEY", "");
    const { getRepositories } = await import("./index");
    const { createFileRepositories } = await import("./file");
    const { createSupabaseRepositories } = await import("./supabase");

    expect(getRepositories()).toBe(fileRepositories);
    expect(getRepositories()).toBe(fileRepositories);
    expect(createFileRepositories).toHaveBeenCalledTimes(1);
    expect(createSupabaseRepositories).not.toHaveBeenCalled();
  });

  it("reste sur les fichiers si une seule des deux variables est renseignee", async () => {
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_URL", "https://exemple.supabase.co");
    vi.stubEnv("SUPABASE_SECRET_KEY", "");
    const { getRepositories } = await import("./index");
    expect(getRepositories()).toBe(fileRepositories);
  });

  it("bascule sur Supabase quand l'URL et la cle secrete sont renseignees", async () => {
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_URL", "https://exemple.supabase.co");
    vi.stubEnv("SUPABASE_SECRET_KEY", "cle-de-test");
    const { getRepositories } = await import("./index");
    const { createFileRepositories } = await import("./file");

    expect(getRepositories()).toBe(supabaseRepositories);
    expect(createFileRepositories).not.toHaveBeenCalled();
  });
});
