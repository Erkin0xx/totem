import "server-only";
import type { CalendarResponse } from "@/lib/contracts/calendar";
import { env } from "@/lib/env";
import { createCalendarService } from "./service";

export { CalendarUnavailableError } from "./service";

const service = createCalendarService({
  fetch: (input, init) => fetch(input, init),
  now: () => Date.now(),
  icsUrl: env.calendarIcsUrl,
  forceDemo: env.forceDemo,
});

export function getCalendar(days: number): Promise<CalendarResponse> {
  return service.get(days);
}
