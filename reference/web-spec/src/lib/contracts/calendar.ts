import { z } from "zod";
import { DataSourceSchema, IsoDateTimeSchema } from "./common";

export const CalendarEventSchema = z.object({
  id: z.string(),
  title: z.string(),
  start: IsoDateTimeSchema,
  end: IsoDateTimeSchema,
  allDay: z.boolean(),
  location: z.string().nullable(),
});
export type CalendarEvent = z.infer<typeof CalendarEventSchema>;

export const CalendarResponseSchema = z.object({
  source: DataSourceSchema,
  configured: z.boolean(),
  /** Tries par date de debut, limites a la fenetre demandee. */
  events: z.array(CalendarEventSchema),
  fetchedAt: IsoDateTimeSchema,
});
export type CalendarResponse = z.infer<typeof CalendarResponseSchema>;

export const CalendarQuerySchema = z.object({ days: z.coerce.number().int().min(1).max(31).default(7) });
