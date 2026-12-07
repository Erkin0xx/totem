import "server-only";
import type { WeatherResponse } from "@/lib/contracts/weather";
import { env } from "@/lib/env";
import { createWeatherService } from "./service";

export { WeatherUnavailableError } from "./service";

const service = createWeatherService({
  fetch: (input, init) => fetch(input, init),
  now: () => Date.now(),
  location: {
    name: env.weather.locationName,
    latitude: env.weather.latitude,
    longitude: env.weather.longitude,
  },
  forceDemo: env.forceDemo,
});

export function getWeather(): Promise<WeatherResponse> {
  return service.get();
}
