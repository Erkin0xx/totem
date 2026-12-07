import "server-only";
import type { CalendarResponse } from "@/lib/contracts/calendar";
import { log } from "@/lib/log";
import { demoOccurrences } from "./demo";
import { eventsInWindow, parseIcs, type ParsedCalendar } from "./ics";

export const CALENDAR_CACHE_MS = 5 * 60 * 1000;
export const CALENDAR_RETRY_MS = 60 * 1000;
const REQUEST_TIMEOUT_MS = 10_000;
const DAY_MS = 86_400_000;

export class CalendarUnavailableError extends Error {
  constructor() {
    super("calendar_unavailable");
    this.name = "CalendarUnavailableError";
  }
}

/** iCloud donne un lien `webcal://` : c'est le meme fichier servi en HTTPS. */
export function normalizeIcsUrl(raw: string): string | null {
  try {
    const url = new URL(raw.trim().replace(/^webcal:\/\//i, "https://"));
    return url.protocol === "https:" || url.protocol === "http:" ? url.toString() : null;
  } catch {
    return null;
  }
}

export type CalendarServiceOptions = {
  fetch: typeof fetch;
  now: () => number;
  icsUrl: string | undefined;
  forceDemo: boolean;
};

export type CalendarService = { get(days: number): Promise<CalendarResponse> };

export function createCalendarService(options: CalendarServiceOptions): CalendarService {
  const configured = Boolean(options.icsUrl);
  const url = options.icsUrl ? normalizeIcsUrl(options.icsUrl) : null;
  let cached: { calendar: ParsedCalendar; fetchedAtMs: number } | null = null;
  let retryAfterMs = 0;
  let inFlight: Promise<void> | null = null;

  // Le lien ICS est un secret de fait et le contenu est prive : ni l'un ni l'autre ne vont dans les logs.
  async function refresh(): Promise<void> {
    if (!url) {
      log.error("calendar.ics CALENDAR_ICS_URL invalide");
      retryAfterMs = Number.POSITIVE_INFINITY;
      return;
    }
    let text: string;
    try {
      const response = await options.fetch(url, {
        cache: "no-store",
        headers: { Accept: "text/calendar" },
        signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS),
      });
      if (!response.ok) throw new Error(`HTTP ${response.status}`);
      text = await response.text();
    } catch (error) {
      const reason =
        error instanceof Error && /^HTTP \d+$/.test(error.message) ? error.message : "reseau";
      log.warn("calendar.ics indisponible", reason);
      retryAfterMs = options.now() + CALENDAR_RETRY_MS;
      return;
    }
    try {
      cached = { calendar: parseIcs(text), fetchedAtMs: options.now() };
    } catch {
      log.warn("calendar.ics illisible");
      retryAfterMs = options.now() + CALENDAR_RETRY_MS;
    }
  }

  return {
    async get(days) {
      const now = options.now();
      const until = now + days * DAY_MS;

      if (!configured || options.forceDemo) {
        return {
          source: "demo",
          configured,
          events: demoOccurrences(now)
            .filter((item) => item.startMs < until && item.endMs > now)
            .map((item) => item.event),
          fetchedAt: new Date(now).toISOString(),
        };
      }

      const fresh = cached !== null && now - cached.fetchedAtMs < CALENDAR_CACHE_MS;
      if (!fresh && now >= retryAfterMs) {
        inFlight ??= refresh().finally(() => {
          inFlight = null;
        });
        await inFlight;
      }
      if (!cached) throw new CalendarUnavailableError();
      return {
        source: "live",
        configured: true,
        events: eventsInWindow(cached.calendar, now, until),
        fetchedAt: new Date(cached.fetchedAtMs).toISOString(),
      };
    },
  };
}
