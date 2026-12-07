import { connection } from "next/server";
import { apiError, json } from "@/lib/http";
import { log } from "@/lib/log";
import { WeatherUnavailableError, getWeather } from "@/lib/weather";

export async function GET() {
  await connection();
  try {
    return json(await getWeather());
  } catch (error) {
    if (!(error instanceof WeatherUnavailableError)) log.error("weather.route", error);
    return apiError(502, "weather_unavailable", "Meteo indisponible");
  }
}
