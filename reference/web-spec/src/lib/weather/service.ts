import "server-only";
import type { z } from "zod";
import type { WeatherResponse } from "@/lib/contracts/weather";
import { log } from "@/lib/log";
import { demoWeather } from "./demo";
import {
  OpenMeteoAirQualitySchema,
  OpenMeteoForecastSchema,
  airQualityUrl,
  forecastUrl,
  toWeatherResponse,
  type WeatherLocation,
  type WeatherSnapshot,
} from "./open-meteo";

export const WEATHER_CACHE_MS = 10 * 60 * 1000;
/** Apres un echec, on ne rappelle pas Open-Meteo tout de suite (il renvoie 429 quand le quota est depasse). */
export const WEATHER_RETRY_MS = 60 * 1000;
const REQUEST_TIMEOUT_MS = 8000;

export class WeatherUnavailableError extends Error {
  constructor() {
    super("weather_unavailable");
    this.name = "WeatherUnavailableError";
  }
}

export type WeatherServiceOptions = {
  fetch: typeof fetch;
  now: () => number;
  location: WeatherLocation;
  forceDemo: boolean;
};

export type WeatherService = { get(): Promise<WeatherResponse> };

export function createWeatherService(options: WeatherServiceOptions): WeatherService {
  let snapshot: WeatherSnapshot | null = null;
  let retryAfterMs = 0;
  let inFlight: Promise<void> | null = null;

  async function fetchJson<S extends z.ZodType>(url: string, schema: S): Promise<z.infer<S>> {
    const response = await options.fetch(url, {
      cache: "no-store",
      signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS),
    });
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    const parsed = schema.safeParse(await response.json());
    if (!parsed.success) throw new Error("format inattendu");
    return parsed.data;
  }

  async function refresh(): Promise<void> {
    const [forecast, airQuality] = await Promise.allSettled([
      fetchJson(forecastUrl(options.location), OpenMeteoForecastSchema),
      fetchJson(airQualityUrl(options.location), OpenMeteoAirQualitySchema),
    ]);
    if (forecast.status === "rejected") {
      log.warn("weather.forecast indisponible", forecast.reason);
      retryAfterMs = options.now() + WEATHER_RETRY_MS;
      return;
    }
    if (airQuality.status === "rejected")
      log.warn("weather.airQuality indisponible", airQuality.reason);
    snapshot = {
      forecast: forecast.value,
      airQuality: airQuality.status === "fulfilled" ? airQuality.value : null,
      fetchedAtMs: options.now(),
    };
  }

  return {
    async get() {
      const now = options.now();
      if (options.forceDemo) return demoWeather(now, options.location);

      const fresh = snapshot !== null && now - snapshot.fetchedAtMs < WEATHER_CACHE_MS;
      if (!fresh && now >= retryAfterMs) {
        inFlight ??= refresh().finally(() => {
          inFlight = null;
        });
        await inFlight;
      }
      if (!snapshot) throw new WeatherUnavailableError();
      return toWeatherResponse(snapshot, options.location, options.now());
    },
  };
}
