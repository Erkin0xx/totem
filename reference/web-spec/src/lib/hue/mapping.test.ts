import { describe, expect, it } from "vitest";
import { LightSchema, RoomSchema, SceneSchema } from "@/lib/contracts/lights";
import {
  ClipConnectivitySchema,
  ClipDeviceSchema,
  ClipLightSchema,
  ClipRoomSchema,
  ClipSceneSchema,
} from "./clip-types";
import { HueUnsupportedError } from "./errors";
import {
  COLOR_LIGHT_ID,
  ORPHAN_LIGHT_ID,
  ROOM_GROUP_ID,
  ROOM_ID,
  SCENE_ID,
  WHITE_LIGHT_ID,
  clipConnectivity,
  clipDevices,
  clipLights,
  clipRooms,
  clipScenes,
} from "./fixtures";
import { applyLightPatch, patchToClip, toLights, toRooms, toScenes } from "./mapping";

const snapshot = {
  lights: clipLights.map((item) => ClipLightSchema.parse(item)),
  rooms: clipRooms.map((item) => ClipRoomSchema.parse(item)),
  devices: clipDevices.map((item) => ClipDeviceSchema.parse(item)),
  connectivity: clipConnectivity.map((item) => ClipConnectivitySchema.parse(item)),
};

describe("toLights", () => {
  const lights = toLights(snapshot);
  const byId = (id: string) => lights.find((light) => light.id === id);

  it("respecte le contrat et trie par piece puis par nom", () => {
    expect(lights.map((light) => light.name)).toEqual(["Bureau", "Lampadaire", "Prise"]);
    for (const light of lights) expect(() => LightSchema.parse(light)).not.toThrow();
  });

  it("convertit une lampe couleur et resout sa piece via room, device, service light", () => {
    expect(byId(COLOR_LIGHT_ID)).toEqual({
      id: COLOR_LIGHT_ID,
      name: "Lampadaire",
      roomId: ROOM_ID,
      roomName: "Salon",
      on: true,
      brightness: 70,
      colorHex: "#FF0000",
      mirek: null,
      supportsColor: true,
      supportsTemperature: true,
      reachable: true,
    });
  });

  it("convertit une lampe blanche eteinte, deduit la couleur du mirek", () => {
    const light = byId(WHITE_LIGHT_ID);
    expect(light).toMatchObject({
      roomName: "Salon",
      on: false,
      brightness: 1,
      mirek: 366,
      supportsColor: false,
      supportsTemperature: true,
      reachable: false,
    });
    expect(light?.colorHex).toMatch(/^#FF[0-9A-F]{4}$/);
  });

  it("accepte une lampe sans piece, sans variateur et sans appareil connu", () => {
    expect(byId(ORPHAN_LIGHT_ID)).toMatchObject({
      name: "Prise",
      roomId: null,
      roomName: null,
      brightness: 100,
      colorHex: null,
      mirek: null,
      supportsColor: false,
      supportsTemperature: false,
      reachable: true,
    });
  });

  it("retrouve la piece par le proprietaire de la lampe quand la liste des appareils manque", () => {
    const [light] = toLights({ ...snapshot, devices: [], lights: snapshot.lights.slice(0, 1) });
    expect(light?.roomId).toBe(ROOM_ID);
  });
});

describe("toRooms et toScenes", () => {
  it("expose le groupe de la piece", () => {
    const rooms = toRooms(snapshot.rooms);
    expect(rooms).toEqual([{ id: ROOM_ID, name: "Salon", groupedLightId: ROOM_GROUP_ID }]);
    expect(() => RoomSchema.parse(rooms[0])).not.toThrow();
  });

  it("rattache une scene a sa piece et laisse les scenes de zone sans piece", () => {
    const scenes = toScenes(
      clipScenes.map((item) => ClipSceneSchema.parse(item)),
      snapshot.rooms,
    );
    for (const scene of scenes) expect(() => SceneSchema.parse(scene)).not.toThrow();
    expect(scenes).toEqual([
      { id: SCENE_ID, name: "Soirée", roomId: ROOM_ID, roomName: "Salon" },
      { id: "5f4e3d2c-1b0a-4987-b6a5-d4c3b2a1f0e9", name: "Etage", roomId: null, roomName: null },
    ]);
  });
});

describe("patchToClip", () => {
  const color = { supportsColor: true, supportsTemperature: true };
  const white = { supportsColor: false, supportsTemperature: true };

  it("traduit chaque champ du contrat", () => {
    expect(
      patchToClip({ on: true, brightness: 42, colorHex: "#FF0000", transitionMs: 400 }, color),
    ).toEqual({
      on: { on: true },
      dimming: { brightness: 42 },
      color: { xy: { x: 0.64, y: 0.33 } },
      dynamics: { duration: 400 },
    });
  });

  it("borne le mirek entre 153 et 500", () => {
    expect(patchToClip({ mirek: 900 }, white)).toEqual({ color_temperature: { mirek: 500 } });
    expect(patchToClip({ mirek: 10 }, white)).toEqual({ color_temperature: { mirek: 153 } });
  });

  it("privilegie la couleur quand couleur et temperature arrivent ensemble", () => {
    const update = patchToClip({ colorHex: "#00FF00", mirek: 300 }, color);
    expect(update.color).toBeDefined();
    expect(update.color_temperature).toBeUndefined();
  });

  it("refuse ce que la lampe ne sait pas faire", () => {
    expect(() => patchToClip({ colorHex: "#00FF00" }, white)).toThrow(HueUnsupportedError);
    expect(() =>
      patchToClip({ mirek: 300 }, { supportsColor: false, supportsTemperature: false }),
    ).toThrow(HueUnsupportedError);
  });
});

describe("applyLightPatch", () => {
  it("calcule l'etat attendu sans toucher a l'original", () => {
    const light = toLights(snapshot).find((candidate) => candidate.id === COLOR_LIGHT_ID);
    if (!light) throw new Error("jeu d'essai vide");
    const next = applyLightPatch(light, {
      on: false,
      brightness: 12,
      mirek: 250,
      transitionMs: 200,
    });
    expect(next).toMatchObject({ on: false, brightness: 12, mirek: 250 });
    expect(next.colorHex).not.toBe(light.colorHex);
    expect(applyLightPatch(light, { colorHex: "#abcdef" })).toMatchObject({
      colorHex: "#ABCDEF",
      mirek: null,
    });
    expect(light.on).toBe(true);
  });
});
