import type { DataSource } from "@/lib/contracts/common";
import type { Light, LightPatch, LightsResponse, ScenesResponse } from "@/lib/contracts/lights";

/** Ce que les routes attendent des lumieres, que la source soit le pont Hue ou le jeu de demonstration. */
export interface LightsService {
  readonly source: DataSource;
  getLights(): Promise<LightsResponse>;
  updateLight(id: string, patch: LightPatch): Promise<Light>;
  /** Eteint une piece, ou toute la maison sans `roomId`. */
  turnOff(roomId?: string): Promise<void>;
  getScenes(): Promise<ScenesResponse>;
  activateScene(id: string): Promise<void>;
}
