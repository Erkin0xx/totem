import { afterEach, describe, expect, it, vi } from "vitest";
import { LightsResponseSchema } from "@/lib/contracts/lights";
import { createClipClient } from "./clip";
import { HueError, HueNotConnectedError, HueNotFoundError, HueUnsupportedError } from "./errors";
import {
  COLOR_LIGHT_ID,
  HOME_GROUP_ID,
  ROOM_GROUP_ID,
  ROOM_ID,
  SCENE_ID,
  WHITE_LIGHT_ID,
  clipBridgeHomes,
  clipConnectivity,
  clipDevices,
  clipLights,
  clipRooms,
  clipScenes,
} from "./fixtures";
import { createLiveLightsService } from "./live";
import type { Schedule } from "./rate-limit";

const BASE = "https://api.meethue.com/route/clip/v2/resource";

const RESOURCES: Record<string, unknown[]> = {
  light: clipLights,
  room: clipRooms,
  device: clipDevices,
  zigbee_connectivity: clipConnectivity,
  scene: clipScenes,
  bridge_home: clipBridgeHomes,
  grouped_light: [],
};

/** Ressource que le faux pont ne connait pas : il repond 404. */
const MISSING = null;

function setup(
  options: { connected?: boolean; resources?: Record<string, unknown[] | null> } = {},
) {
  const resources: Record<string, unknown[] | null> = { ...RESOURCES, ...options.resources };
  let time = Date.parse("2026-12-06T12:00:00.000Z");
  const requests: { method: string; path: string; body: unknown; headers: Headers }[] = [];
  const scheduled = { light: 0, group: 0 };

  const fetchMock = vi.fn<typeof fetch>(async (input, init) => {
    const path = String(input).replace(`${BASE}/`, "");
    const method = init?.method ?? "GET";
    requests.push({
      method,
      path,
      body: init?.body ? JSON.parse(String(init.body)) : undefined,
      headers: new Headers(init?.headers),
    });
    if (method === "GET") {
      const data = resources[path];
      if (!data)
        return Response.json({ errors: [{ description: "Not Found" }], data: [] }, { status: 404 });
      return Response.json({ errors: [], data });
    }
    return Response.json({
      errors: [],
      data: [{ rid: path.split("/")[1], rtype: path.split("/")[0] }],
    });
  });

  const counting =
    (kind: "light" | "group"): Schedule =>
    (task) => {
      scheduled[kind] += 1;
      return task();
    };

  const clip = createClipClient({
    fetch: fetchMock,
    getCredentials: async () => {
      if (options.connected === false) throw new HueNotConnectedError();
      return { accessToken: "jeton-acces", applicationKey: "cle-application" };
    },
  });
  const service = createLiveLightsService({
    clip,
    now: () => time,
    lightSchedule: counting("light"),
    groupSchedule: counting("group"),
  });

  return {
    service,
    requests,
    scheduled,
    advance: (ms: number) => {
      time += ms;
    },
    gets: (path: string) =>
      requests.filter((request) => request.method === "GET" && request.path === path).length,
    puts: () => requests.filter((request) => request.method === "PUT"),
  };
}

afterEach(() => {
  vi.restoreAllMocks();
});

describe("lecture des lampes", () => {
  it("assemble la reponse du contrat et authentifie chaque appel", async () => {
    const { service, requests } = setup();
    const response = LightsResponseSchema.parse(await service.getLights());

    expect(response.source).toBe("live");
    expect(response.connected).toBe(true);
    expect(response.fetchedAt).toBe("2026-12-06T12:00:00.000Z");
    expect(response.rooms).toEqual([{ id: ROOM_ID, name: "Salon", groupedLightId: ROOM_GROUP_ID }]);
    expect(response.lights.map((light) => light.name)).toEqual(["Bureau", "Lampadaire", "Prise"]);
    expect(requests.map((request) => request.path).sort()).toEqual([
      "device",
      "light",
      "room",
      "zigbee_connectivity",
    ]);
    for (const request of requests) {
      expect(request.headers.get("Authorization")).toBe("Bearer jeton-acces");
      expect(request.headers.get("hue-application-key")).toBe("cle-application");
    }
  });

  it("sert le cache pendant deux secondes puis relit les lampes, pas les pieces", async () => {
    const { service, gets, advance } = setup();
    await Promise.all([service.getLights(), service.getLights()]);
    advance(1900);
    await service.getLights();
    expect(gets("light")).toBe(1);

    advance(200);
    await service.getLights();
    expect(gets("light")).toBe(2);
    expect(gets("room")).toBe(1);

    advance(60_000);
    await service.getLights();
    expect(gets("room")).toBe(2);
  });

  it("renvoie une reponse vide et non reliee sans jeton", async () => {
    const { service, requests } = setup({ connected: false });
    expect(await service.getLights()).toEqual({
      source: "live",
      connected: false,
      lights: [],
      rooms: [],
      fetchedAt: "2026-12-06T12:00:00.000Z",
    });
    expect(await service.getScenes()).toEqual({ source: "live", scenes: [] });
    expect(requests).toHaveLength(0);
  });

  it("reste lisible quand l'etat de connexion des lampes est indisponible", async () => {
    vi.spyOn(console, "warn").mockImplementation(() => undefined);
    const { service } = setup({ resources: { zigbee_connectivity: MISSING } });
    const { lights } = await service.getLights();
    expect(lights).toHaveLength(3);
    expect(lights.every((light) => light.reachable)).toBe(true);
  });

  it("remonte une erreur Hue sans la garder en cache", async () => {
    const broken = setup({ resources: { light: MISSING } });
    await expect(broken.service.getLights()).rejects.toBeInstanceOf(HueError);
    await expect(broken.service.getLights()).rejects.toBeInstanceOf(HueError);
    expect(broken.gets("light")).toBe(2);
  });
});

describe("ecritures", () => {
  it("modifie une lampe par la file des lampes, renvoie l'etat attendu et invalide le cache", async () => {
    const { service, puts, gets, scheduled } = setup();
    await service.getLights();

    const light = await service.updateLight(COLOR_LIGHT_ID, {
      on: true,
      brightness: 30,
      colorHex: "#0000ff",
      transitionMs: 400,
    });

    expect(puts()).toEqual([
      expect.objectContaining({
        path: `light/${COLOR_LIGHT_ID}`,
        body: {
          on: { on: true },
          dimming: { brightness: 30 },
          color: { xy: { x: 0.15, y: 0.06 } },
          dynamics: { duration: 400 },
        },
      }),
    ]);
    expect(scheduled).toEqual({ light: 1, group: 0 });
    expect(light).toMatchObject({
      id: COLOR_LIGHT_ID,
      brightness: 30,
      colorHex: "#0000FF",
      mirek: null,
    });

    await service.getLights();
    expect(gets("light")).toBe(2);
  });

  it("refuse une lampe inconnue ou un reglage non gere sans appeler Hue en ecriture", async () => {
    const { service, puts } = setup();
    await expect(service.updateLight("inconnue", { on: true })).rejects.toBeInstanceOf(
      HueNotFoundError,
    );
    await expect(
      service.updateLight(WHITE_LIGHT_ID, { colorHex: "#FF0000" }),
    ).rejects.toBeInstanceOf(HueUnsupportedError);
    expect(puts()).toHaveLength(0);
  });

  it("eteint une piece par son groupe", async () => {
    const { service, puts, scheduled } = setup();
    await service.turnOff(ROOM_ID);
    expect(puts()).toEqual([
      expect.objectContaining({
        path: `grouped_light/${ROOM_GROUP_ID}`,
        body: { on: { on: false } },
      }),
    ]);
    expect(scheduled).toEqual({ light: 0, group: 1 });
    await expect(service.turnOff("cuisine")).rejects.toBeInstanceOf(HueNotFoundError);
  });

  it("eteint toute la maison par le groupe de bridge_home, lu une seule fois", async () => {
    const { service, puts, gets } = setup();
    await service.turnOff();
    await service.turnOff();
    expect(puts().map((request) => request.path)).toEqual([
      `grouped_light/${HOME_GROUP_ID}`,
      `grouped_light/${HOME_GROUP_ID}`,
    ]);
    expect(gets("bridge_home")).toBe(1);
  });

  it("retrouve le groupe de la maison par grouped_light si bridge_home ne l'annonce pas", async () => {
    const { service, puts } = setup({
      resources: {
        bridge_home: [{ id: "91a6626c-8b8f-4c4a-a9e8-18a6be332373", services: [], children: [] }],
        grouped_light: [
          { id: ROOM_GROUP_ID, owner: { rid: ROOM_ID, rtype: "room" } },
          {
            id: HOME_GROUP_ID,
            owner: { rid: "91a6626c-8b8f-4c4a-a9e8-18a6be332373", rtype: "bridge_home" },
          },
        ],
      },
    });
    await service.turnOff();
    expect(puts()[0]?.path).toBe(`grouped_light/${HOME_GROUP_ID}`);
  });

  it("rappelle une scene connue et refuse une scene inconnue", async () => {
    const { service, puts, scheduled } = setup();
    expect((await service.getScenes()).scenes.map((scene) => scene.name)).toEqual([
      "Soirée",
      "Etage",
    ]);

    await service.activateScene(SCENE_ID);
    expect(puts()).toEqual([
      expect.objectContaining({
        path: `scene/${SCENE_ID}`,
        body: { recall: { action: "active" } },
      }),
    ]);
    expect(scheduled.group).toBe(1);

    await expect(service.activateScene("inconnue")).rejects.toBeInstanceOf(HueNotFoundError);
    expect(puts()).toHaveLength(1);
  });

  it("signale l'absence de liaison sur une ecriture", async () => {
    const { service } = setup({ connected: false });
    await expect(service.updateLight(COLOR_LIGHT_ID, { on: true })).rejects.toBeInstanceOf(
      HueNotConnectedError,
    );
    await expect(service.turnOff()).rejects.toBeInstanceOf(HueNotConnectedError);
    await expect(service.turnOff(ROOM_ID)).rejects.toBeInstanceOf(HueNotConnectedError);
    await expect(service.activateScene(SCENE_ID)).rejects.toBeInstanceOf(HueNotConnectedError);
  });

  it("oublie les caches a la remise a zero", async () => {
    const { service, gets } = setup();
    await service.getLights();
    await service.getScenes();
    service.reset();
    await service.getLights();
    await service.getScenes();
    expect(gets("light")).toBe(2);
    expect(gets("room")).toBe(2);
    expect(gets("scene")).toBe(2);
  });
});
