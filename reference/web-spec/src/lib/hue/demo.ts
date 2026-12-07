import type { Light, LightPatch, Room, Scene } from "@/lib/contracts/lights";
import { HueNotFoundError } from "./errors";
import { applyLightPatch } from "./mapping";
import type { LightsService } from "./types";

const ROOM: Room = { id: "demo-salon", name: "Salon", groupedLightId: "demo-salon-groupe" };

type DemoLightState = Pick<Light, "id" | "name" | "on" | "brightness" | "colorHex" | "mirek">;
type ScenePreset = Record<string, Pick<Light, "on" | "brightness" | "colorHex" | "mirek">>;

const INITIAL_LIGHTS: DemoLightState[] = [
  {
    id: "demo-lampadaire",
    name: "Lampadaire",
    on: true,
    brightness: 70,
    colorHex: "#FFC46B",
    mirek: null,
  },
  { id: "demo-buffet", name: "Buffet", on: true, brightness: 55, colorHex: "#FF5C93", mirek: null },
  { id: "demo-table", name: "Table", on: true, brightness: 40, colorHex: "#F6CE7E", mirek: 370 },
  { id: "demo-bureau", name: "Bureau", on: false, brightness: 60, colorHex: "#FFE3BF", mirek: 300 },
];

const SCENES: { id: string; name: string; preset: ScenePreset }[] = [
  {
    id: "demo-soiree",
    name: "Soirée",
    preset: {
      "demo-lampadaire": { on: true, brightness: 70, colorHex: "#FFC46B", mirek: null },
      "demo-buffet": { on: true, brightness: 55, colorHex: "#FF5C93", mirek: null },
      "demo-table": { on: true, brightness: 40, colorHex: "#F6CE7E", mirek: 370 },
      "demo-bureau": { on: false, brightness: 60, colorHex: "#FFE3BF", mirek: 300 },
    },
  },
  {
    id: "demo-cinema",
    name: "Cinéma",
    preset: {
      "demo-lampadaire": { on: true, brightness: 15, colorHex: "#FF8A3D", mirek: null },
      "demo-buffet": { on: true, brightness: 10, colorHex: "#7A5CFF", mirek: null },
      "demo-table": { on: false, brightness: 40, colorHex: "#F6CE7E", mirek: 370 },
      "demo-bureau": { on: false, brightness: 60, colorHex: "#FFE3BF", mirek: 300 },
    },
  },
  {
    id: "demo-lecture",
    name: "Lecture",
    preset: {
      "demo-lampadaire": { on: true, brightness: 90, colorHex: "#FFF1DE", mirek: 250 },
      "demo-buffet": { on: true, brightness: 40, colorHex: "#FFE3BF", mirek: 300 },
      "demo-table": { on: true, brightness: 80, colorHex: "#FFF1DE", mirek: 250 },
      "demo-bureau": { on: true, brightness: 100, colorHex: "#FFF1DE", mirek: 250 },
    },
  },
  {
    id: "demo-detente",
    name: "Détente",
    preset: {
      "demo-lampadaire": { on: true, brightness: 45, colorHex: "#FFB45C", mirek: null },
      "demo-buffet": { on: true, brightness: 30, colorHex: "#FF9A76", mirek: null },
      "demo-table": { on: true, brightness: 25, colorHex: "#F6CE7E", mirek: 370 },
      "demo-bureau": { on: false, brightness: 60, colorHex: "#FFE3BF", mirek: 300 },
    },
  },
];

function toLight(state: DemoLightState): Light {
  return {
    ...state,
    roomId: ROOM.id,
    roomName: ROOM.name,
    supportsColor: true,
    supportsTemperature: true,
    reachable: true,
  };
}

/** Jeu d'exemple modifiable, garde en memoire du processus : il repart de zero au redemarrage. */
export function createDemoLightsService(): LightsService {
  const lights = new Map(INITIAL_LIGHTS.map((light) => [light.id, toLight(light)]));

  return {
    source: "demo",

    async getLights() {
      return {
        source: "demo",
        connected: true,
        lights: [...lights.values()].map((light) => ({ ...light })),
        rooms: [{ ...ROOM }],
        fetchedAt: new Date().toISOString(),
      };
    },

    async updateLight(id: string, patch: LightPatch) {
      const current = lights.get(id);
      if (!current) throw new HueNotFoundError("light", id);
      const next = applyLightPatch(current, patch);
      lights.set(id, next);
      return { ...next };
    },

    async turnOff(roomId?: string) {
      if (roomId !== undefined && roomId !== ROOM.id) throw new HueNotFoundError("room", roomId);
      for (const [id, light] of lights) lights.set(id, { ...light, on: false });
    },

    async getScenes() {
      const scenes: Scene[] = SCENES.map(({ id, name }) => ({
        id,
        name,
        roomId: ROOM.id,
        roomName: ROOM.name,
      }));
      return { source: "demo", scenes };
    },

    async activateScene(id: string) {
      const scene = SCENES.find((candidate) => candidate.id === id);
      if (!scene) throw new HueNotFoundError("scene", id);
      for (const [lightId, state] of Object.entries(scene.preset)) {
        const current = lights.get(lightId);
        if (current) lights.set(lightId, { ...current, ...state });
      }
    },
  };
}
