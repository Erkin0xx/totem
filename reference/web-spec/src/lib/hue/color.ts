import { MIREK_MAX, MIREK_MIN } from "./constants";

export type Xy = { x: number; y: number };

const D65: Xy = { x: 0.3127, y: 0.329 };

function parseHex(hex: string): [number, number, number] {
  const value = Number.parseInt(hex.slice(1), 16);
  return [(value >> 16) & 0xff, (value >> 8) & 0xff, value & 0xff];
}

function toHex(rgb: readonly [number, number, number]): string {
  return `#${rgb
    .map((channel) =>
      Math.min(255, Math.max(0, Math.round(channel)))
        .toString(16)
        .padStart(2, "0"),
    )
    .join("")
    .toUpperCase()}`;
}

function srgbToLinear(channel: number): number {
  const c = channel / 255;
  return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
}

function linearToSrgb(value: number): number {
  const c = value <= 0.0031308 ? value * 12.92 : 1.055 * value ** (1 / 2.4) - 0.055;
  return c * 255;
}

function round4(value: number): number {
  return Math.round(value * 10_000) / 10_000;
}

/** Chromaticite CIE xy d'une couleur sRGB. La luminosite n'en fait pas partie : elle passe par `brightness`. */
export function hexToXy(hex: string): Xy {
  const [r, g, b] = parseHex(hex).map(srgbToLinear) as [number, number, number];
  const X = 0.4124564 * r + 0.3575761 * g + 0.1804375 * b;
  const Y = 0.2126729 * r + 0.7151522 * g + 0.072175 * b;
  const Z = 0.0193339 * r + 0.119192 * g + 0.9503041 * b;
  const sum = X + Y + Z;
  if (sum <= 0) return D65;
  return { x: round4(X / sum), y: round4(Y / sum) };
}

/**
 * Approximation sRGB d'un point xy, a pleine luminosite (le canal le plus fort vaut 255).
 * Les lampes Hue couvrent plus que sRGB : les composantes hors gamut sont ramenees a zero.
 */
export function xyToHex(xy: Xy): string {
  if (xy.y <= 0.0001) return "#FFFFFF";
  const X = xy.x / xy.y;
  const Z = (1 - xy.x - xy.y) / xy.y;
  const linear = [
    3.2404542 * X - 1.5371385 - 0.4985314 * Z,
    -0.969266 * X + 1.8760108 + 0.041556 * Z,
    0.0556434 * X - 0.2040259 + 1.0572252 * Z,
  ].map((value) => Math.max(0, value)) as [number, number, number];
  const max = Math.max(...linear);
  if (max <= 0) return "#FFFFFF";
  return toHex(linear.map((value) => linearToSrgb(value / max)) as [number, number, number]);
}

export function clampMirek(mirek: number): number {
  return Math.min(MIREK_MAX, Math.max(MIREK_MIN, Math.round(mirek)));
}

/** Couleur approchee d'un blanc donne en mirek (approximation de Tanner Helland sur la temperature en kelvins). */
export function mirekToHex(mirek: number): string {
  const temperature = 1_000_000 / Math.max(1, mirek) / 100;
  if (temperature <= 66) {
    const green = 99.4708025861 * Math.log(temperature) - 161.1195681661;
    const blue =
      temperature <= 19 ? 0 : 138.5177312231 * Math.log(temperature - 10) - 305.0447927307;
    return toHex([255, green, blue]);
  }
  const red = 329.698727446 * (temperature - 60) ** -0.1332047592;
  const green = 288.1221695283 * (temperature - 60) ** -0.0755148492;
  return toHex([red, green, 255]);
}
