import { describe, expect, it } from "vitest";
import { clampMirek, hexToXy, mirekToHex, xyToHex } from "./color";

function channels(hex: string): [number, number, number] {
  const value = Number.parseInt(hex.slice(1), 16);
  return [(value >> 16) & 0xff, (value >> 8) & 0xff, value & 0xff];
}

describe("hexToXy", () => {
  it("donne les primaires sRGB et le blanc D65", () => {
    expect(hexToXy("#FF0000")).toEqual({ x: 0.64, y: 0.33 });
    expect(hexToXy("#00FF00")).toEqual({ x: 0.3, y: 0.6 });
    expect(hexToXy("#0000FF")).toEqual({ x: 0.15, y: 0.06 });
    const white = hexToXy("#FFFFFF");
    expect(white.x).toBeCloseTo(0.3127, 3);
    expect(white.y).toBeCloseTo(0.329, 3);
  });

  it("ignore la luminosite et accepte les minuscules", () => {
    expect(hexToXy("#800000")).toEqual(hexToXy("#ff0000"));
  });

  it("retombe sur le blanc pour le noir", () => {
    expect(hexToXy("#000000")).toEqual({ x: 0.3127, y: 0.329 });
  });
});

describe("xyToHex", () => {
  it("retrouve la couleur de depart a pleine luminosite", () => {
    for (const hex of ["#FF0000", "#00FF00", "#0000FF", "#FFC46B", "#FF5C93", "#F6CE7E"]) {
      const back = channels(xyToHex(hexToXy(hex)));
      const source = channels(hex);
      const scale = 255 / Math.max(...source);
      source.forEach((channel, index) => {
        expect(Math.abs((back[index] ?? 0) - channel * scale)).toBeLessThanOrEqual(3);
      });
    }
  });

  it("normalise pour que le canal le plus fort vaille 255", () => {
    expect(Math.max(...channels(xyToHex({ x: 0.4, y: 0.4 })))).toBe(255);
  });

  it("borne un point hors du gamut sRGB (rouge du gamut C)", () => {
    expect(xyToHex({ x: 0.6915, y: 0.3083 })).toBe("#FF0000");
  });

  it("ne divise pas par zero", () => {
    expect(xyToHex({ x: 0.3, y: 0 })).toBe("#FFFFFF");
  });
});

describe("mirek", () => {
  it("borne entre 153 et 500 et arrondit", () => {
    expect(clampMirek(100)).toBe(153);
    expect(clampMirek(800)).toBe(500);
    expect(clampMirek(300.4)).toBe(300);
  });

  it("rend un blanc chaud plus orange qu'un blanc froid", () => {
    const [warmR, , warmB] = channels(mirekToHex(500));
    const [coldR, , coldB] = channels(mirekToHex(153));
    expect(warmR).toBe(255);
    expect(warmB).toBeLessThan(100);
    expect(coldB).toBeGreaterThan(240);
    expect(coldR).toBeGreaterThan(240);
    expect(mirekToHex(370)).toMatch(/^#[0-9A-F]{6}$/);
  });
});
