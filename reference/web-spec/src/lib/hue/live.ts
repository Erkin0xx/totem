import "server-only";
import type { LightPatch, LightsResponse, ScenesResponse } from "@/lib/contracts/lights";
import { log } from "@/lib/log";
import { createTtlCache } from "./cache";
import type { ClipClient } from "./clip";
import {
  HUE_GROUP_COMMAND_INTERVAL_MS,
  HUE_LIGHTS_CACHE_MS,
  HUE_LIGHT_COMMAND_INTERVAL_MS,
  HUE_TOPOLOGY_CACHE_MS,
} from "./constants";
import { HueError, HueNotFoundError, isHueNotConnected } from "./errors";
import { applyLightPatch, patchToClip, toLights, toRooms, toScenes } from "./mapping";
import { createRateLimiter, type Schedule } from "./rate-limit";
import type { LightsService } from "./types";

type Deps = {
  clip: ClipClient;
  now?: () => number;
  lightSchedule?: Schedule;
  groupSchedule?: Schedule;
};

export type LiveLightsService = LightsService & {
  /** Oublie tout ce qui est en cache (apres liaison ou deconnexion du compte). */
  reset(): void;
};

export function createLiveLightsService(deps: Deps): LiveLightsService {
  const { clip } = deps;
  const now = deps.now ?? Date.now;
  const lightSchedule = deps.lightSchedule ?? createRateLimiter(HUE_LIGHT_COMMAND_INTERVAL_MS);
  const groupSchedule = deps.groupSchedule ?? createRateLimiter(HUE_GROUP_COMMAND_INTERVAL_MS);

  const topology = createTtlCache(
    HUE_TOPOLOGY_CACHE_MS,
    async () => {
      const [rooms, devices] = await Promise.all([clip.rooms(), clip.devices()]);
      return { rooms, devices };
    },
    now,
  );

  const lightsCache = createTtlCache(
    HUE_LIGHTS_CACHE_MS,
    async (): Promise<LightsResponse> => {
      const [lights, connectivity, { rooms, devices }] = await Promise.all([
        clip.lights(),
        clip.connectivity().catch((error: unknown) => {
          if (isHueNotConnected(error)) throw error;
          log.warn("hue.live etat de connexion des lampes indisponible", error);
          return [];
        }),
        topology.get(),
      ]);
      return {
        source: "live",
        connected: true,
        lights: toLights({ lights, rooms, devices, connectivity }),
        rooms: toRooms(rooms),
        fetchedAt: new Date(now()).toISOString(),
      };
    },
    now,
  );

  const scenesCache = createTtlCache(
    HUE_TOPOLOGY_CACHE_MS,
    async (): Promise<ScenesResponse> => {
      const [scenes, { rooms }] = await Promise.all([clip.scenes(), topology.get()]);
      return { source: "live", scenes: toScenes(scenes, rooms) };
    },
    now,
  );

  let homeGroupId: string | null = null;

  /** `grouped_light` de la maison entiere, annonce par `bridge_home`. */
  async function findHomeGroupId(): Promise<string> {
    if (homeGroupId) return homeGroupId;
    const homes = await clip.bridgeHomes();
    let id = homes
      .flatMap((home) => home.services)
      .find((service) => service.rtype === "grouped_light")?.rid;
    if (!id) {
      const groups = await clip.groupedLights();
      id = groups.find((group) => group.owner?.rtype === "bridge_home")?.id;
    }
    if (!id) throw new HueError("Groupe de la maison introuvable sur le pont Hue");
    homeGroupId = id;
    return id;
  }

  return {
    source: "live",

    async getLights() {
      try {
        return await lightsCache.get();
      } catch (error) {
        if (!isHueNotConnected(error)) throw error;
        return {
          source: "live",
          connected: false,
          lights: [],
          rooms: [],
          fetchedAt: new Date(now()).toISOString(),
        };
      }
    },

    async updateLight(id: string, patch: LightPatch) {
      const { lights } = await lightsCache.get();
      const light = lights.find((candidate) => candidate.id === id);
      if (!light) throw new HueNotFoundError("light", id);
      const update = patchToClip(patch, light);
      await lightSchedule(() => clip.updateLight(id, update));
      lightsCache.invalidate();
      return applyLightPatch(light, patch);
    },

    async turnOff(roomId?: string) {
      let groupId: string | null;
      if (roomId === undefined) {
        groupId = await findHomeGroupId();
      } else {
        const { rooms } = await lightsCache.get();
        const room = rooms.find((candidate) => candidate.id === roomId);
        if (!room) throw new HueNotFoundError("room", roomId);
        groupId = room.groupedLightId;
      }
      if (!groupId) return;
      const target = groupId;
      await groupSchedule(() => clip.setGroupedLightOn(target, false));
      lightsCache.invalidate();
    },

    async getScenes() {
      try {
        return await scenesCache.get();
      } catch (error) {
        if (!isHueNotConnected(error)) throw error;
        return { source: "live", scenes: [] };
      }
    },

    async activateScene(id: string) {
      const known = async () => (await scenesCache.get()).scenes.some((scene) => scene.id === id);
      if (!(await known())) {
        // Une scene creee depuis moins d'une minute n'est pas encore dans le cache.
        scenesCache.invalidate();
        if (!(await known())) throw new HueNotFoundError("scene", id);
      }
      await groupSchedule(() => clip.recallScene(id));
      lightsCache.invalidate();
    },

    reset() {
      topology.invalidate();
      lightsCache.invalidate();
      scenesCache.invalidate();
      homeGroupId = null;
    },
  };
}
