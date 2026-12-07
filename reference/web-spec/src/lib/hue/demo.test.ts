import { describe, expect, it } from "vitest";
import { LightsResponseSchema, ScenesResponseSchema } from "@/lib/contracts/lights";
import { createDemoLightsService } from "./demo";
import { HueNotFoundError } from "./errors";

describe("fournisseur de demonstration", () => {
  it("expose le salon, quatre lampes et quatre scenes, marques demo", async () => {
    const demo = createDemoLightsService();
    const response = LightsResponseSchema.parse(await demo.getLights());
    expect(response.source).toBe("demo");
    expect(response.connected).toBe(true);
    expect(response.rooms.map((room) => room.name)).toEqual(["Salon"]);
    expect(
      response.lights.map(({ name, on, brightness, colorHex }) => ({
        name,
        on,
        brightness,
        colorHex,
      })),
    ).toEqual([
      { name: "Lampadaire", on: true, brightness: 70, colorHex: "#FFC46B" },
      { name: "Buffet", on: true, brightness: 55, colorHex: "#FF5C93" },
      { name: "Table", on: true, brightness: 40, colorHex: "#F6CE7E" },
      { name: "Bureau", on: false, brightness: 60, colorHex: "#FFE3BF" },
    ]);
    expect(response.lights.every((light) => light.roomName === "Salon")).toBe(true);

    const scenes = ScenesResponseSchema.parse(await demo.getScenes());
    expect(scenes.source).toBe("demo");
    expect(scenes.scenes.map((scene) => scene.name)).toEqual([
      "Soirée",
      "Cinéma",
      "Lecture",
      "Détente",
    ]);
  });

  it("garde les modifications pour les lectures suivantes", async () => {
    const demo = createDemoLightsService();
    const updated = await demo.updateLight("demo-bureau", {
      on: true,
      brightness: 80,
      colorHex: "#00ff88",
    });
    expect(updated).toMatchObject({ on: true, brightness: 80, colorHex: "#00FF88", mirek: null });

    const warm = await demo.updateLight("demo-table", { mirek: 500 });
    expect(warm.mirek).toBe(500);
    expect(warm.colorHex).toMatch(/^#[0-9A-F]{6}$/);

    const { lights } = await demo.getLights();
    expect(lights.find((light) => light.id === "demo-bureau")).toMatchObject({
      on: true,
      brightness: 80,
    });
    expect(lights.find((light) => light.id === "demo-table")?.mirek).toBe(500);
  });

  it("eteint le salon ou toute la maison", async () => {
    const demo = createDemoLightsService();
    await demo.turnOff("demo-salon");
    expect((await demo.getLights()).lights.every((light) => !light.on)).toBe(true);

    await demo.updateLight("demo-buffet", { on: true });
    await demo.turnOff();
    const { lights } = await demo.getLights();
    expect(lights.every((light) => !light.on)).toBe(true);
    expect(lights.find((light) => light.id === "demo-lampadaire")?.brightness).toBe(70);
  });

  it("applique une scene", async () => {
    const demo = createDemoLightsService();
    await demo.activateScene("demo-cinema");
    const { lights } = await demo.getLights();
    expect(lights.find((light) => light.id === "demo-lampadaire")).toMatchObject({
      on: true,
      brightness: 15,
    });
    expect(lights.find((light) => light.id === "demo-table")?.on).toBe(false);
  });

  it("refuse les identifiants inconnus", async () => {
    const demo = createDemoLightsService();
    await expect(demo.updateLight("inconnue", { on: true })).rejects.toBeInstanceOf(
      HueNotFoundError,
    );
    await expect(demo.turnOff("cuisine")).rejects.toBeInstanceOf(HueNotFoundError);
    await expect(demo.activateScene("inconnue")).rejects.toBeInstanceOf(HueNotFoundError);
  });

  it("isole deux instances", async () => {
    const first = createDemoLightsService();
    const second = createDemoLightsService();
    await first.turnOff();
    expect((await second.getLights()).lights.some((light) => light.on)).toBe(true);
  });
});
