import { connection, type NextRequest } from "next/server";
import { CalendarUnavailableError, getCalendar } from "@/lib/calendar";
import { CalendarQuerySchema } from "@/lib/contracts/calendar";
import { apiError, json } from "@/lib/http";
import { log } from "@/lib/log";

export async function GET(request: NextRequest) {
  await connection();
  const query = CalendarQuerySchema.safeParse({
    days: request.nextUrl.searchParams.get("days") ?? undefined,
  });
  if (!query.success) return apiError(400, "invalid_query", "Parametres invalides");

  try {
    return json(await getCalendar(query.data.days));
  } catch (error) {
    if (!(error instanceof CalendarUnavailableError)) log.error("calendar.route", error);
    return apiError(502, "calendar_unavailable", "Agenda indisponible");
  }
}
