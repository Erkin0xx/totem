import "server-only";
import { z } from "zod";
import { DISPLAY_TIME_ZONE, toIsoDate, toZonedIso, wallClockAt } from "@/lib/calendar/zoned-time";
import type { WeatherResponse } from "@/lib/contracts/weather";
import { europeanAqiLabel, wmoLabel } from "./labels";

export type WeatherLocation = { name: string; latitude: number; longitude: number };

export const HOURLY_COUNT = 12;
export const DAILY_COUNT = 5;

const FORECAST_URL = "https://api.open-meteo.com/v1/forecast";
const AIR_QUALITY_URL = "https://air-quality-api.open-meteo.com/v1/air-quality";

/**
 * `timeformat=unixtime` : la doc Open-Meteo precise que les heures ISO locales utilisent un decalage fige
 * pour toute la reponse, donc faux apres un changement d'heure. Les instants Unix n'ont pas ce defaut.
 * Un jour de marge sur `forecast_days` pour garder 5 jours quand le cache passe minuit.
 */
export function forecastUrl(location: WeatherLocation): string {
  const params = new URLSearchParams({
    latitude: String(location.latitude),
    longitude: String(location.longitude),
    current:
      "temperature_2m,apparent_temperature,weather_code,is_day,wind_speed_10m,relative_humidity_2m",
    hourly: "temperature_2m,precipitation_probability,weather_code",
    daily: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max",
    timezone: DISPLAY_TIME_ZONE,
    timeformat: "unixtime",
    wind_speed_unit: "kmh",
    forecast_days: String(DAILY_COUNT + 1),
  });
  return `${FORECAST_URL}?${params.toString()}`;
}

export function airQualityUrl(location: WeatherLocation): string {
  const params = new URLSearchParams({
    latitude: String(location.latitude),
    longitude: String(location.longitude),
    current: "european_aqi",
    timezone: DISPLAY_TIME_ZONE,
    timeformat: "unixtime",
  });
  return `${AIR_QUALITY_URL}?${params.toString()}`;
}

const Series = z.array(z.number().nullable());

export const OpenMeteoForecastSchema = z.object({
  utc_offset_seconds: z.number(),
  current: z.object({
    temperature_2m: z.number(),
    apparent_temperature: z.number(),
    weather_code: z.number(),
    is_day: z.number(),
    wind_speed_10m: z.number(),
    relative_humidity_2m: z.number(),
  }),
  hourly: z.object({
    time: z.array(z.number()),
    temperature_2m: Series,
    precipitation_probability: Series,
    weather_code: Series,
  }),
  daily: z.object({
    time: z.array(z.number()),
    weather_code: Series,
    temperature_2m_max: Series,
    temperature_2m_min: Series,
    precipitation_probability_max: Series,
  }),
});
export type OpenMeteoForecast = z.infer<typeof OpenMeteoForecastSchema>;

export const OpenMeteoAirQualitySchema = z.object({
  current: z.object({ european_aqi: z.number().nullable() }),
});
export type OpenMeteoAirQuality = z.infer<typeof OpenMeteoAirQualitySchema>;

export type WeatherSnapshot = {
  forecast: OpenMeteoForecast;
  /** null quand la requete de qualite de l'air a echoue. */
  airQuality: OpenMeteoAirQuality | null;
  fetchedAtMs: number;
};

function hourlyFrom(forecast: OpenMeteoForecast, nowMs: number): WeatherResponse["hourly"] {
  const { time, temperature_2m, precipitation_probability, weather_code } = forecast.hourly;
  const nowSec = nowMs / 1000;
  const hours: WeatherResponse["hourly"] = [];
  for (let index = 0; index < time.length && hours.length < HOURLY_COUNT; index += 1) {
    const startSec = time[index];
    const temperature = temperature_2m[index];
    const code = weather_code[index];
    if (startSec === undefined || startSec + 3600 <= nowSec) continue;
    if (temperature === undefined || temperature === null || code === undefined || code === null)
      continue;
    hours.push({
      time: toZonedIso(startSec * 1000),
      temperatureC: temperature,
      precipitationProbability: precipitation_probability[index] ?? null,
      weatherCode: Math.round(code),
    });
  }
  return hours;
}

function dailyFrom(forecast: OpenMeteoForecast, nowMs: number): WeatherResponse["daily"] {
  const {
    time,
    weather_code,
    temperature_2m_max,
    temperature_2m_min,
    precipitation_probability_max,
  } = forecast.daily;
  const today = toIsoDate(wallClockAt(nowMs));
  const days: WeatherResponse["daily"] = [];
  for (let index = 0; index < time.length && days.length < DAILY_COUNT; index += 1) {
    const startSec = time[index];
    const code = weather_code[index];
    const min = temperature_2m_min[index];
    const max = temperature_2m_max[index];
    if (startSec === undefined) continue;
    if (code === undefined || code === null || min === undefined || min === null) continue;
    if (max === undefined || max === null) continue;
    const date = new Date((startSec + forecast.utc_offset_seconds) * 1000)
      .toISOString()
      .slice(0, 10);
    if (date < today) continue;
    const weatherCode = Math.round(code);
    days.push({
      date,
      minC: min,
      maxC: max,
      weatherCode,
      label: wmoLabel(weatherCode),
      precipitationProbabilityMax: precipitation_probability_max[index] ?? null,
    });
  }
  return days;
}

/** Les heures et les jours sont recalcules par rapport a `nowMs`, meme quand l'instantane sort du cache. */
export function toWeatherResponse(
  snapshot: WeatherSnapshot,
  location: WeatherLocation,
  nowMs: number,
): WeatherResponse {
  const { forecast, airQuality } = snapshot;
  const weatherCode = Math.round(forecast.current.weather_code);
  const europeanAqi = airQuality ? airQuality.current.european_aqi : null;
  return {
    source: "live",
    location,
    current: {
      temperatureC: forecast.current.temperature_2m,
      apparentC: forecast.current.apparent_temperature,
      weatherCode,
      label: wmoLabel(weatherCode),
      isDay: forecast.current.is_day === 1,
      windKmh: forecast.current.wind_speed_10m,
      humidity: forecast.current.relative_humidity_2m,
    },
    hourly: hourlyFrom(forecast, nowMs),
    daily: dailyFrom(forecast, nowMs),
    airQuality: airQuality ? { europeanAqi, label: europeanAqiLabel(europeanAqi) } : null,
    fetchedAt: new Date(snapshot.fetchedAtMs).toISOString(),
  };
}
