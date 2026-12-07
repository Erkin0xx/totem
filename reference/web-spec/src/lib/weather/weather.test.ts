import { describe, expect, it, vi } from "vitest";
import { WeatherResponseSchema } from "@/lib/contracts/weather";
import { europeanAqiLabel, wmoLabel } from "./labels";
import {
  OpenMeteoAirQualitySchema,
  OpenMeteoForecastSchema,
  toWeatherResponse,
  type WeatherLocation,
} from "./open-meteo";
import {
  WEATHER_CACHE_MS,
  WEATHER_RETRY_MS,
  WeatherUnavailableError,
  createWeatherService,
} from "./service";

const LOCATION: WeatherLocation = { name: "Toulouse", latitude: 43.6045, longitude: 1.444 };
/** Lundi 7 decembre 2026, 14:20 a Paris. */
const NOW = Date.UTC(2026, 11, 7, 13, 20);
const DAY_ONE_MIDNIGHT_SEC = Date.UTC(2026, 11, 6, 23) / 1000;

/** Reponse d'exemple au format de la doc Open-Meteo (timeformat=unixtime, timezone=Europe/Paris), 6 jours. */
function sampleForecast() {
  const hours = Array.from({ length: 6 * 24 }, (_, index) => index);
  const days = [0, 1, 2, 3, 4, 5];
  return {
    latitude: 43.6,
    longitude: 1.44,
    generationtime_ms: 0.2,
    utc_offset_seconds: 3600,
    timezone: "Europe/Paris",
    timezone_abbreviation: "GMT+1",
    elevation: 150,
    current_units: { time: "unixtime", interval: "seconds", temperature_2m: "°C" },
    current: {
      time: NOW / 1000 - 300,
      interval: 900,
      temperature_2m: 9.3,
      apparent_temperature: 7.1,
      weather_code: 2,
      is_day: 1,
      wind_speed_10m: 12.6,
      relative_humidity_2m: 78,
    },
    hourly: {
      time: hours.map((hour) => DAY_ONE_MIDNIGHT_SEC + hour * 3600),
      temperature_2m: hours.map((hour) => 5 + (hour % 24) / 4),
      precipitation_probability: hours.map((hour) => (hour === 15 ? null : hour % 100)),
      weather_code: hours.map((hour) => (hour === 16 ? null : hour === 14 ? 61 : 3)),
    },
    daily: {
      time: days.map((day) => DAY_ONE_MIDNIGHT_SEC + day * 86_400),
      weather_code: [2, 61, 3, 0, 95, 71],
      temperature_2m_max: [11.2, 12, 10.4, 9, 13, 4],
      temperature_2m_min: [5.1, 6, 4.2, 2, 7, -1],
      precipitation_probability_max: [10, 70, 30, 0, null, 55],
    },
  };
}

function sampleAirQuality(europeanAqi: number | null = 32) {
  return {
    latitude: 43.6,
    longitude: 1.44,
    utc_offset_seconds: 3600,
    timezone: "Europe/Paris",
    current_units: { time: "unixtime", interval: "seconds", european_aqi: "EAQI" },
    current: { time: NOW / 1000, interval: 3600, european_aqi: europeanAqi },
  };
}

function snapshot(fetchedAtMs = NOW) {
  return {
    forecast: OpenMeteoForecastSchema.parse(sampleForecast()),
    airQuality: OpenMeteoAirQualitySchema.parse(sampleAirQuality()),
    fetchedAtMs,
  };
}

type Outcome = "ok" | "http-error" | "network-error";

function fakeFetch(state: { forecast: Outcome; airQuality: Outcome }) {
  return vi.fn<typeof fetch>(async (input) => {
    const url = new URL(String(input));
    const outcome = url.hostname.startsWith("air-quality") ? state.airQuality : state.forecast;
    if (outcome === "network-error") throw new TypeError("fetch failed");
    if (outcome === "http-error") {
      return Response.json(
        { error: true, reason: "Daily API request limit exceeded." },
        { status: 429 },
      );
    }
    return Response.json(
      url.hostname.startsWith("air-quality") ? sampleAirQuality() : sampleForecast(),
    );
  });
}

function setup(overrides: { forceDemo?: boolean } = {}) {
  const clock = { now: NOW };
  const upstream: { forecast: Outcome; airQuality: Outcome } = { forecast: "ok", airQuality: "ok" };
  const fetchMock = fakeFetch(upstream);
  const service = createWeatherService({
    fetch: fetchMock,
    now: () => clock.now,
    location: LOCATION,
    forceDemo: overrides.forceDemo ?? false,
  });
  return { clock, upstream, fetchMock, service };
}

describe("conversion Open-Meteo", () => {
  it("produit une reponse conforme au contrat", () => {
    const result = toWeatherResponse(snapshot(), LOCATION, NOW);
    expect(WeatherResponseSchema.safeParse(result).success).toBe(true);
    expect(result.source).toBe("live");
    expect(result.location).toEqual(LOCATION);
    expect(result.current).toEqual({
      temperatureC: 9.3,
      apparentC: 7.1,
      weatherCode: 2,
      label: "Nuageux",
      isDay: true,
      windKmh: 12.6,
      humidity: 78,
    });
    expect(result.airQuality).toEqual({ europeanAqi: 32, label: "Moyen" });
    expect(result.fetchedAt).toBe("2026-12-07T13:20:00.000Z");
  });

  it("garde 12 heures a partir de l'heure en cours, en heure de Paris", () => {
    const { hourly } = toWeatherResponse(snapshot(), LOCATION, NOW);
    expect(hourly).toHaveLength(12);
    expect(hourly[0]).toEqual({
      time: "2026-12-07T14:00:00+01:00",
      temperatureC: 8.5,
      precipitationProbability: 14,
      weatherCode: 61,
    });
    expect(hourly[1]?.precipitationProbability).toBeNull();
    expect(hourly.map((hour) => hour.time)).not.toContain("2026-12-07T16:00:00+01:00");
    expect(hourly[11]?.time).toBe("2026-12-08T02:00:00+01:00");
  });

  it("garde 5 jours a partir d'aujourd'hui avec leur libelle", () => {
    const { daily } = toWeatherResponse(snapshot(), LOCATION, NOW);
    expect(daily.map((day) => day.date)).toEqual([
      "2026-12-07",
      "2026-12-08",
      "2026-12-09",
      "2026-12-10",
      "2026-12-11",
    ]);
    expect(daily[0]).toEqual({
      date: "2026-12-07",
      minC: 5.1,
      maxC: 11.2,
      weatherCode: 2,
      label: "Nuageux",
      precipitationProbabilityMax: 10,
    });
    expect(daily[1]?.label).toBe("Pluie faible");
    expect(daily[4]).toMatchObject({ label: "Orage", precipitationProbabilityMax: null });
  });

  it("repart du jour courant quand l'instantane date de la veille", () => {
    const nextDay = NOW + 24 * 3_600_000;
    const { daily, hourly } = toWeatherResponse(snapshot(), LOCATION, nextDay);
    expect(daily.map((day) => day.date)).toEqual([
      "2026-12-08",
      "2026-12-09",
      "2026-12-10",
      "2026-12-11",
      "2026-12-12",
    ]);
    expect(hourly[0]?.time).toBe("2026-12-08T14:00:00+01:00");
  });
});

describe("libelles", () => {
  it("traduit les codes WMO", () => {
    expect(wmoLabel(0)).toBe("Dégagé");
    expect(wmoLabel(2)).toBe("Nuageux");
    expect(wmoLabel(3)).toBe("Couvert");
    expect(wmoLabel(45)).toBe("Brouillard");
    expect(wmoLabel(61)).toBe("Pluie faible");
    expect(wmoLabel(75)).toBe("Neige forte");
    expect(wmoLabel(82)).toBe("Averses violentes");
    expect(wmoLabel(95)).toBe("Orage");
    expect(wmoLabel(42)).toBe("Indéterminé");
  });

  it("classe l'indice europeen de qualite de l'air", () => {
    expect(europeanAqiLabel(0)).toBe("Bon");
    expect(europeanAqiLabel(19)).toBe("Bon");
    expect(europeanAqiLabel(20)).toBe("Moyen");
    expect(europeanAqiLabel(55)).toBe("Dégradé");
    expect(europeanAqiLabel(79)).toBe("Mauvais");
    expect(europeanAqiLabel(99)).toBe("Très mauvais");
    expect(europeanAqiLabel(140)).toBe("Extrêmement mauvais");
    expect(europeanAqiLabel(null)).toBeNull();
  });
});

describe("service meteo", () => {
  it("interroge Open-Meteo avec les parametres attendus", async () => {
    const { service, fetchMock } = setup();
    await service.get();
    const urls = fetchMock.mock.calls.map(([input]) => new URL(String(input)));
    const forecast = urls.find((url) => url.hostname === "api.open-meteo.com");
    const air = urls.find((url) => url.hostname === "air-quality-api.open-meteo.com");
    expect(forecast?.pathname).toBe("/v1/forecast");
    expect(forecast?.searchParams.get("latitude")).toBe("43.6045");
    expect(forecast?.searchParams.get("timezone")).toBe("Europe/Paris");
    expect(forecast?.searchParams.get("current")).toContain("apparent_temperature");
    expect(forecast?.searchParams.get("daily")).toContain("precipitation_probability_max");
    expect(air?.pathname).toBe("/v1/air-quality");
    expect(air?.searchParams.get("current")).toBe("european_aqi");
  });

  it("garde le resultat 10 minutes", async () => {
    const { service, fetchMock, clock } = setup();
    await service.get();
    expect(fetchMock).toHaveBeenCalledTimes(2);
    clock.now += WEATHER_CACHE_MS - 1000;
    await service.get();
    expect(fetchMock).toHaveBeenCalledTimes(2);
    clock.now += 2000;
    const refreshed = await service.get();
    expect(fetchMock).toHaveBeenCalledTimes(4);
    expect(refreshed.fetchedAt).toBe(new Date(clock.now).toISOString());
  });

  it("sert le dernier resultat connu quand Open-Meteo echoue", async () => {
    const { service, fetchMock, clock, upstream } = setup();
    const first = await service.get();
    clock.now += WEATHER_CACHE_MS + 1000;
    upstream.forecast = "http-error";
    const stale = await service.get();
    expect(stale.source).toBe("live");
    expect(stale.fetchedAt).toBe(first.fetchedAt);
    expect(stale.current).toEqual(first.current);

    const callsAfterFailure = fetchMock.mock.calls.length;
    clock.now += WEATHER_RETRY_MS - 1000;
    await service.get();
    expect(fetchMock).toHaveBeenCalledTimes(callsAfterFailure);

    upstream.forecast = "ok";
    clock.now += 2000;
    const recovered = await service.get();
    expect(recovered.fetchedAt).toBe(new Date(clock.now).toISOString());
  });

  it("echoue sans cache quand Open-Meteo est injoignable", async () => {
    const { service, upstream } = setup();
    upstream.forecast = "network-error";
    await expect(service.get()).rejects.toBeInstanceOf(WeatherUnavailableError);
  });

  it("renvoie airQuality null quand seule la qualite de l'air echoue", async () => {
    const { service, upstream } = setup();
    upstream.airQuality = "network-error";
    const result = await service.get();
    expect(result.airQuality).toBeNull();
    expect(result.current.label).toBe("Nuageux");
  });

  it("ne lance qu'un appel pour des demandes simultanees", async () => {
    const { service, fetchMock } = setup();
    await Promise.all([service.get(), service.get(), service.get()]);
    expect(fetchMock).toHaveBeenCalledTimes(2);
  });

  it("ne sert le jeu d'exemple que si la demo est forcee", async () => {
    const { service, fetchMock } = setup({ forceDemo: true });
    const result = await service.get();
    expect(WeatherResponseSchema.safeParse(result).success).toBe(true);
    expect(result.source).toBe("demo");
    expect(result.hourly).toHaveLength(12);
    expect(result.hourly[0]?.time).toBe("2026-12-07T14:00:00+01:00");
    expect(result.daily.map((day) => day.date)[4]).toBe("2026-12-11");
    expect(fetchMock).not.toHaveBeenCalled();
  });
});
