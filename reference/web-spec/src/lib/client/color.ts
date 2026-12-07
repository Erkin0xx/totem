function channel(value: number): number {
  const normalized = value / 255;
  return normalized <= 0.04045 ? normalized / 12.92 : ((normalized + 0.055) / 1.055) ** 2.4;
}

/** Luminance relative WCAG d'une couleur "#rrggbb", entre 0 et 1. null si la couleur est illisible. */
export function relativeLuminance(hex: string): number | null {
  const match = /^#([0-9a-f]{2})([0-9a-f]{2})([0-9a-f]{2})$/i.exec(hex);
  if (match === null) return null;
  const [red, green, blue] = [match[1], match[2], match[3]].map((part) => channel(Number.parseInt(part ?? "0", 16)));
  return 0.2126 * (red ?? 0) + 0.7152 * (green ?? 0) + 0.0722 * (blue ?? 0);
}

/** Encre a poser sur une couleur venue des donnees (lampe, pochette) pour rester lisible. */
export function inkFor(hex: string): "dark" | "light" {
  const luminance = relativeLuminance(hex);
  if (luminance === null) return "dark";
  return luminance > 0.3 ? "dark" : "light";
}

export function sameColor(a: string | null, b: string | null): boolean {
  return a !== null && b !== null && a.toLowerCase() === b.toLowerCase();
}
