import { mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import path from "node:path";
import { afterAll, beforeAll, describe, expect, it, vi } from "vitest";
import type { HueAuthRecord, HueTokenStore } from "./token-store";

const record: HueAuthRecord = {
  accessToken: "acces",
  refreshToken: "rafraichissement",
  expiresAt: "2026-12-13T12:00:00.000Z",
  applicationKey: "cle-application",
};

describe("stockage fichier de la liaison Hue", () => {
  let directory: string;
  let store: HueTokenStore;

  beforeAll(async () => {
    directory = await mkdtemp(path.join(tmpdir(), "totem-hue-"));
    vi.stubEnv("TOTEM_DATA_DIR", directory);
    vi.resetModules();
    const { createFileHueTokenStore } = await import("./token-store");
    store = createFileHueTokenStore();
  });

  afterAll(async () => {
    vi.unstubAllEnvs();
    await rm(directory, { recursive: true, force: true });
  });

  it("renvoie null tant que rien n'est enregistre", async () => {
    expect(await store.get()).toBeNull();
  });

  it("enregistre dans hue-auth.json, relit puis efface", async () => {
    await store.set(record);
    expect(await store.get()).toEqual(record);
    expect(JSON.parse(await readFile(path.join(directory, "hue-auth.json"), "utf8"))).toEqual(
      record,
    );

    await store.clear();
    expect(await store.get()).toBeNull();
  });

  it("ignore un contenu incomplet", async () => {
    vi.spyOn(console, "warn").mockImplementation(() => undefined);
    await writeFile(
      path.join(directory, "hue-auth.json"),
      JSON.stringify({ accessToken: "seul" }),
      "utf8",
    );
    expect(await store.get()).toBeNull();
  });
});
