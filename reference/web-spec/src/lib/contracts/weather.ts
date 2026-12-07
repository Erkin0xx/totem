import { z } from "zod";
import { DataSourceSchema, IsoDateTimeSchema } from "./common";

export const WeatherResponseSchema = z.object({
  source: DataSourceSchema,
  location: z.object({ name: z.string(), latitude: z.number(), longitude: z.number() }),
  current: z.object({
    temperatureC: z.number(),
    apparentC: z.number(),
    weatherCode: z.number().int(),
    /** Libelle francais court du code WMO, ex. "Nuageux". */
    label: z.string(),
    isDay: z.boolean(),
    windKmh: z.number(),
    humidity: z.number(),
  }),
  /** Les 12 prochaines heures. */
  hourly: z.array(
    z.object({
      time: IsoDateTimeSchema,
      temperatureC: z.number(),
      precipitationProbability: z.number().nullable(),
      weatherCode: z.number().int(),
    }),
  ),
  /** Aujourd'hui et les 4 jours suivants. */
  daily: z.array(
    z.object({
      date: z.string(),
      minC: z.number(),
      maxC: z.number(),
      weatherCode: z.number().int(),
      label: z.string(),
      precipitationProbabilityMax: z.number().nullable(),
    }),
  ),
  airQuality: z
    .object({ europeanAqi: z.number().nullable(), label: z.string().nullable() })
    .nullable(),
  fetchedAt: IsoDateTimeSchema,
});
export type WeatherResponse = z.infer<typeof WeatherResponseSchema>;
