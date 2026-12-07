import type { Light, LightPatch, Room, Scene } from "@/lib/contracts/lights";
import type {
  ClipConnectivity,
  ClipDevice,
  ClipLight,
  ClipLightUpdate,
  ClipRoom,
  ClipScene,
} from "./clip-types";
import { clampMirek, hexToXy, mirekToHex, xyToHex } from "./color";
import { HueUnsupportedError } from "./errors";

export type HueSnapshot = {
  lights: ClipLight[];
  rooms: ClipRoom[];
  devices: ClipDevice[];
  connectivity: ClipConnectivity[];
};

type Named = { name: string };
type Placed = Named & { roomName: string | null };

const byName = (a: Named, b: Named) => a.name.localeCompare(b.name, "fr");

/** Par piece puis par nom ; ce qui n'a pas de piece passe a la fin. */
function byRoomThenName(a: Placed, b: Placed): number {
  if (a.roomName === b.roomName) return byName(a, b);
  if (a.roomName === null) return 1;
  if (b.roomName === null) return -1;
  return a.roomName.localeCompare(b.roomName, "fr") || byName(a, b);
}

export function toRooms(rooms: ClipRoom[]): Room[] {
  return rooms
    .map((room) => ({
      id: room.id,
      name: room.metadata?.name ?? "Piece",
      groupedLightId:
        room.services.find((service) => service.rtype === "grouped_light")?.rid ?? null,
    }))
    .sort(byName);
}

function toBrightness(light: ClipLight): number {
  if (!light.dimming) return 100;
  return Math.min(100, Math.max(1, Math.round(light.dimming.brightness)));
}

function toMirek(light: ClipLight): number | null {
  const temperature = light.color_temperature;
  if (!temperature || temperature.mirek_valid === false || typeof temperature.mirek !== "number")
    return null;
  return Math.round(temperature.mirek);
}

/** Lampes au format du contrat. La piece est resolue par room -> device -> service light. */
export function toLights(snapshot: HueSnapshot): Light[] {
  const deviceByLight = new Map<string, string>();
  const deviceNames = new Map<string, string>();
  for (const device of snapshot.devices) {
    if (device.metadata?.name) deviceNames.set(device.id, device.metadata.name);
    for (const service of device.services) {
      if (service.rtype === "light") deviceByLight.set(service.rid, device.id);
    }
  }

  const roomByChild = new Map<string, ClipRoom>();
  for (const room of snapshot.rooms) {
    for (const child of room.children) roomByChild.set(child.rid, room);
  }

  const statusByDevice = new Map<string, string>();
  for (const item of snapshot.connectivity) {
    if (item.owner && item.status) statusByDevice.set(item.owner.rid, item.status);
  }

  return snapshot.lights
    .map((light): Light => {
      const deviceId =
        deviceByLight.get(light.id) ??
        (light.owner?.rtype === "device" ? light.owner.rid : undefined);
      const room = (deviceId ? roomByChild.get(deviceId) : undefined) ?? roomByChild.get(light.id);
      const mirek = toMirek(light);
      const status = deviceId ? statusByDevice.get(deviceId) : undefined;
      return {
        id: light.id,
        name: light.metadata?.name ?? (deviceId ? deviceNames.get(deviceId) : undefined) ?? "Lampe",
        roomId: room?.id ?? null,
        roomName: room?.metadata?.name ?? null,
        on: light.on?.on ?? false,
        brightness: toBrightness(light),
        colorHex: light.color ? xyToHex(light.color.xy) : mirek !== null ? mirekToHex(mirek) : null,
        mirek,
        supportsColor: Boolean(light.color),
        supportsTemperature: Boolean(light.color_temperature),
        reachable: status === undefined || status === "connected",
      };
    })
    .sort(byRoomThenName);
}

/** Les scenes de zone ou de maison entiere n'ont pas de piece : `roomId` et `roomName` restent a null. */
export function toScenes(scenes: ClipScene[], rooms: ClipRoom[]): Scene[] {
  const roomNames = new Map(rooms.map((room) => [room.id, room.metadata?.name ?? null]));
  return scenes
    .map((scene) => {
      const roomId =
        scene.group?.rtype === "room" && roomNames.has(scene.group.rid) ? scene.group.rid : null;
      return {
        id: scene.id,
        name: scene.metadata?.name ?? "Scene",
        roomId,
        roomName: roomId ? (roomNames.get(roomId) ?? null) : null,
      };
    })
    .sort(byRoomThenName);
}

type Capabilities = Pick<Light, "supportsColor" | "supportsTemperature">;

/**
 * Corps CLIP v2 d'une modification. Couleur et temperature demandees ensemble : seule la couleur part,
 * c'est aussi la regle du pont (xy l'emporte sur ct).
 */
export function patchToClip(patch: LightPatch, capabilities: Capabilities): ClipLightUpdate {
  if (patch.colorHex !== undefined && !capabilities.supportsColor) {
    throw new HueUnsupportedError("Cette lampe ne gere pas la couleur");
  }
  if (
    patch.mirek !== undefined &&
    patch.colorHex === undefined &&
    !capabilities.supportsTemperature
  ) {
    throw new HueUnsupportedError("Cette lampe ne gere pas la temperature de blanc");
  }

  const update: ClipLightUpdate = {};
  if (patch.on !== undefined) update.on = { on: patch.on };
  if (patch.brightness !== undefined) update.dimming = { brightness: patch.brightness };
  if (patch.colorHex !== undefined) update.color = { xy: hexToXy(patch.colorHex) };
  else if (patch.mirek !== undefined) update.color_temperature = { mirek: clampMirek(patch.mirek) };
  if (patch.transitionMs !== undefined) update.dynamics = { duration: patch.transitionMs };
  return update;
}

/** Etat attendu apres une modification, sans relire le pont. Sert aussi au fournisseur de demonstration. */
export function applyLightPatch(light: Light, patch: LightPatch): Light {
  const next: Light = { ...light };
  if (patch.on !== undefined) next.on = patch.on;
  if (patch.brightness !== undefined) next.brightness = patch.brightness;
  if (patch.colorHex !== undefined) {
    next.colorHex = patch.colorHex.toUpperCase();
    next.mirek = null;
  } else if (patch.mirek !== undefined) {
    next.mirek = clampMirek(patch.mirek);
    next.colorHex = mirekToHex(next.mirek);
  }
  return next;
}
