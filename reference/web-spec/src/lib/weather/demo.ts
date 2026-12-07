import "server-only";
import { startOfZonedDay, toIsoDate, toZonedIso, wallClockAt } from "@/lib/calendar/zoned-time";
import type { WeatherResponse } from "@/lib/contracts/weather";
import { europeanAqiLabel, wmoLabel } from "./labels";
import { DAILY_COUNT, HOURLY_COUNT, type WeatherLocation } from "./open-meteo";

const HOUR_MS = 3_600_000;
const DEMO_DAYS: ReadonlyArray<{ minC: number; maxC: number; weatherCode: number; rain: number }> =
  [
    { minC: 5, maxC: 11, weatherCode: 2, rain: 10 },
    { minC: 6, maxC: 12, weatherCode: 61, rain: 70 },
    { minC: 4, maxC: 10, weatherCode: 3, rain: 30 },
    { minC: 2, maxC: 9, weatherCode: 0, rain: 0 },
    { minC: 3, maxC: 10, weatherCode: 1, rain: 5 },
  ];

/** Jeu d'exemple servi uniquement quand TOTEM_DEMO=1. Les valeurs reprennent la maquette (9 degres, nuageux). */
export function demoWeather(nowMs: number, location: WeatherLocation): WeatherResponse {
  const currentHourMs = Math.floor(nowMs / HOUR_MS) * HOUR_MS;
  const hourly: WeatherResponse["hourly"] = [];
  for (let index = 0; index < HOURLY_COUNT; index += 1) {
    const instant = currentHourMs + index * HOUR_MS;
    const { hour } = wallClockAt(instant);
    hourly.push({
      time: toZonedIso(instant),
      temperatureC: 8 + Math.round(3 * Math.sin(((hour - 9) / 24) * 2 * Math.PI)),
      precipitationProbability: index >= 8 ? 40 : 10,
      weatherCode: index >= 8 ? 61 : 2,
    });
  }

  const daily: WeatherResponse["daily"] = [];
  for (let index = 0; index < DAILY_COUNT; index += 1) {
    const day = DEMO_DAYS[index % DEMO_DAYS.length];
    if (!day) continue;
    daily.push({
      date: toIsoDate(wallClockAt(startOfZonedDay(nowMs, index))),
      minC: day.minC,
      maxC: day.maxC,
      weatherCode: day.weatherCode,
      label: wmoLabel(day.weatherCode),
      precipitationProbabilityMax: day.rain,
    });
  }

  const { hour } = wallClockAt(nowMs);
  const europeanAqi = 32;
  return {
    source: "demo",
    location,
    current: {
      temperatureC: 9,
      apparentC: 7,
      weatherCode: 2,
      label: wmoLabel(2),
      isDay: hour >= 8 && hour < 18,
      windKmh: 12,
      humidity: 78,
    },
    hourly,
    daily,
    airQuality: { europeanAqi, label: europeanAqiLabel(europeanAqi) },
    fetchedAt: new Date(nowMs).toISOString(),
  };
}
