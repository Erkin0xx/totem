import "server-only";
import { z } from "zod";
import { log } from "@/lib/log";
import {
  ClipBridgeHomeSchema,
  ClipConnectivitySchema,
  ClipDeviceSchema,
  ClipGroupedLightSchema,
  ClipLightSchema,
  ClipRoomSchema,
  ClipSceneSchema,
  type ClipLightUpdate,
} from "./clip-types";
import { HUE_APPLICATION_KEY_HEADER, HUE_CLIP_BASE_URL, HUE_REQUEST_TIMEOUT_MS } from "./constants";
import { HueError } from "./errors";
import type { HueCredentials } from "./oauth";

type Deps = {
  getCredentials: () => Promise<HueCredentials>;
  fetch?: typeof fetch;
};

const EnvelopeSchema = z.object({
  data: z.array(z.unknown()).default([]),
  errors: z.array(z.object({ description: z.string().optional() })).default([]),
});

export type ClipClient = ReturnType<typeof createClipClient>;

/** Client CLIP v2 distant : memes ressources que le pont local, routees par le cloud Hue. */
export function createClipClient(deps: Deps) {
  const doFetch: typeof fetch = (...args) => (deps.fetch ?? fetch)(...args);

  async function call(method: "GET" | "PUT", path: string, body?: unknown) {
    const { accessToken, applicationKey } = await deps.getCredentials();
    const response = await doFetch(`${HUE_CLIP_BASE_URL}/resource/${path}`, {
      method,
      headers: {
        Authorization: `Bearer ${accessToken}`,
        [HUE_APPLICATION_KEY_HEADER]: applicationKey,
        Accept: "application/json",
        ...(body === undefined ? {} : { "Content-Type": "application/json" }),
      },
      body: body === undefined ? undefined : JSON.stringify(body),
      cache: "no-store",
      signal: AbortSignal.timeout(HUE_REQUEST_TIMEOUT_MS),
    });
    const envelope = EnvelopeSchema.safeParse(await response.json().catch(() => null));
    const detail = envelope.success
      ? envelope.data.errors
          .map((error) => error.description)
          .filter(Boolean)
          .join(" ; ")
          .slice(0, 300)
      : "";
    if (!response.ok) {
      throw new HueError(
        `CLIP ${method} ${path} : HTTP ${response.status}${detail ? ` (${detail})` : ""}`,
        response.status,
      );
    }
    if (!envelope.success) throw new HueError(`CLIP ${method} ${path} : reponse inattendue`);
    if (detail) log.warn(`hue.clip ${method} ${path} partiel`, detail);
    return envelope.data.data;
  }

  async function list<S extends z.ZodType>(type: string, schema: S): Promise<z.infer<S>[]> {
    const items = await call("GET", type);
    const parsed: z.infer<S>[] = [];
    for (const item of items) {
      const result = schema.safeParse(item);
      if (result.success) parsed.push(result.data);
    }
    if (parsed.length !== items.length) {
      log.warn(`hue.clip ${type} ressources ignorees`, items.length - parsed.length);
    }
    return parsed;
  }

  async function put(type: string, id: string, body: unknown): Promise<void> {
    await call("PUT", `${type}/${encodeURIComponent(id)}`, body);
  }

  return {
    lights: () => list("light", ClipLightSchema),
    rooms: () => list("room", ClipRoomSchema),
    devices: () => list("device", ClipDeviceSchema),
    scenes: () => list("scene", ClipSceneSchema),
    groupedLights: () => list("grouped_light", ClipGroupedLightSchema),
    bridgeHomes: () => list("bridge_home", ClipBridgeHomeSchema),
    connectivity: () => list("zigbee_connectivity", ClipConnectivitySchema),
    updateLight: (id: string, update: ClipLightUpdate) => put("light", id, update),
    recallScene: (id: string) => put("scene", id, { recall: { action: "active" } }),
    setGroupedLightOn: (id: string, on: boolean) => put("grouped_light", id, { on: { on } }),
  };
}
