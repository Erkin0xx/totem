import "server-only";

/** Codes WMO renvoyes par Open-Meteo (table "WMO Weather interpretation codes" de sa documentation). */
const WMO_LABELS: Record<number, string> = {
  0: "Dégagé",
  1: "Peu nuageux",
  2: "Nuageux",
  3: "Couvert",
  45: "Brouillard",
  48: "Brouillard givrant",
  51: "Bruine faible",
  53: "Bruine",
  55: "Bruine forte",
  56: "Bruine verglaçante",
  57: "Forte bruine verglaçante",
  61: "Pluie faible",
  63: "Pluie",
  65: "Pluie forte",
  66: "Pluie verglaçante",
  67: "Forte pluie verglaçante",
  71: "Neige faible",
  73: "Neige",
  75: "Neige forte",
  77: "Grains de neige",
  80: "Averses faibles",
  81: "Averses",
  82: "Averses violentes",
  85: "Averses de neige",
  86: "Fortes averses de neige",
  95: "Orage",
  96: "Orage avec grêle",
  97: "Orage fort",
  99: "Orage avec forte grêle",
};

export const UNKNOWN_WEATHER_LABEL = "Indéterminé";

export function wmoLabel(code: number): string {
  return WMO_LABELS[code] ?? UNKNOWN_WEATHER_LABEL;
}

/**
 * Indice europeen de qualite de l'air tel que le publie Open-Meteo :
 * 0-20 bon, 20-40 moyen, 40-60 degrade, 60-80 mauvais, 80-100 tres mauvais, au-dela extremement mauvais.
 * Une valeur pile sur un seuil est rangee dans la classe superieure.
 */
const AQI_BANDS: ReadonlyArray<{ below: number; label: string }> = [
  { below: 20, label: "Bon" },
  { below: 40, label: "Moyen" },
  { below: 60, label: "Dégradé" },
  { below: 80, label: "Mauvais" },
  { below: 100, label: "Très mauvais" },
];

export function europeanAqiLabel(aqi: number | null): string | null {
  if (aqi === null || !Number.isFinite(aqi) || aqi < 0) return null;
  return AQI_BANDS.find((band) => aqi < band.below)?.label ?? "Extrêmement mauvais";
}
