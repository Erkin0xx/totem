import "server-only";
import ICAL from "ical.js";
import type { CalendarEvent } from "@/lib/contracts/calendar";
import { log } from "@/lib/log";
import { DISPLAY_TIME_ZONE, isKnownTimeZone, toZonedIso, wallClockToInstant } from "./zoned-time";

type IcalEvent = InstanceType<typeof ICAL.Event>;
type IcalTime = InstanceType<typeof ICAL.Time>;
type IcalComponent = InstanceType<typeof ICAL.Component>;

export type ParsedCalendar = { events: IcalEvent[] };

const DAY_MS = 86_400_000;
/** Garde-fou : une serie quotidienne commencee il y a vingt ans reste tres en dessous. */
const MAX_OCCURRENCES_PER_SERIES = 20_000;
const UNTITLED = "Sans titre";

function uidOf(component: IcalComponent): string {
  const uid = component.getFirstPropertyValue("uid");
  return typeof uid === "string" ? uid : "";
}

function isCancelled(event: IcalEvent): boolean {
  const status = event.component.getFirstPropertyValue("status");
  return typeof status === "string" && status.toUpperCase() === "CANCELLED";
}

export function parseIcs(text: string): ParsedCalendar {
  const root = new ICAL.Component(ICAL.parse(text));
  const components = root
    .getAllSubcomponents("vevent")
    .filter((item) => item.hasProperty("dtstart"));

  const exceptionsByUid = new Map<string, IcalComponent[]>();
  for (const component of components) {
    if (!component.hasProperty("recurrence-id")) continue;
    const uid = uidOf(component);
    exceptionsByUid.set(uid, [...(exceptionsByUid.get(uid) ?? []), component]);
  }

  // ical.js rattache par defaut toutes les exceptions du fichier a chaque evenement : on les passe par UID.
  const events: IcalEvent[] = [];
  const seriesUids = new Set<string>();
  for (const component of components) {
    if (component.hasProperty("recurrence-id")) continue;
    const uid = uidOf(component);
    seriesUids.add(uid);
    events.push(
      new ICAL.Event(component, {
        strictExceptions: true,
        exceptions: exceptionsByUid.get(uid) ?? [],
      }),
    );
  }
  for (const [uid, orphans] of exceptionsByUid) {
    if (seriesUids.has(uid)) continue;
    for (const orphan of orphans) events.push(new ICAL.Event(orphan, { exceptions: [] }));
  }
  return { events };
}

function tzidParameter(event: IcalEvent, property: "dtstart" | "dtend"): string | null {
  const tzid = event.component.getFirstProperty(property)?.getParameter("tzid");
  return typeof tzid === "string" ? tzid : null;
}

/**
 * Le fuseau est resolu par la base IANA du moteur quand le TZID y figure, sinon par le VTIMEZONE du fichier.
 * Une heure sans fuseau (flottante) est lue dans le fuseau d'affichage.
 */
function toInstantMs(time: IcalTime, tzidHint: string | null): number {
  const zoneId = time.zone?.tzid ?? "floating";
  if (zoneId === "UTC") return time.toUnixTime() * 1000;
  const wall = {
    year: time.year,
    month: time.month,
    day: time.day,
    hour: time.isDate ? 0 : time.hour,
    minute: time.isDate ? 0 : time.minute,
    second: time.isDate ? 0 : time.second,
  };
  if (time.isDate) return wallClockToInstant(wall, DISPLAY_TIME_ZONE);
  const tzid = zoneId === "floating" ? tzidHint : zoneId;
  if (tzid && isKnownTimeZone(tzid)) return wallClockToInstant(wall, tzid);
  if (zoneId !== "floating") return time.toUnixTime() * 1000;
  return wallClockToInstant(wall, DISPLAY_TIME_ZONE);
}

type Occurrence = { event: CalendarEvent; startMs: number; endMs: number };

function toOccurrence(item: IcalEvent, start: IcalTime, end: IcalTime, id: string): Occurrence {
  const allDay = start.isDate;
  const startMs = toInstantMs(start, tzidParameter(item, "dtstart"));
  let endMs = toInstantMs(end, tzidParameter(item, "dtend") ?? tzidParameter(item, "dtstart"));
  if (endMs < startMs) endMs = startMs;
  if (allDay && endMs === startMs) endMs = startMs + DAY_MS;
  const title = typeof item.summary === "string" ? item.summary.trim() : "";
  const location = typeof item.location === "string" ? item.location.trim() : "";
  return {
    startMs,
    endMs,
    event: {
      id,
      title: title || UNTITLED,
      start: toZonedIso(startMs),
      end: toZonedIso(endMs),
      allDay,
      location: location || null,
    },
  };
}

function overlaps(occurrence: Occurrence, fromMs: number, toMs: number): boolean {
  if (occurrence.startMs >= toMs) return false;
  if (occurrence.endMs === occurrence.startMs) return occurrence.startMs >= fromMs;
  return occurrence.endMs > fromMs;
}

function expandSeries(event: IcalEvent, fromMs: number, toMs: number): Occurrence[] {
  const uid = event.uid || event.summary || "serie";
  const found = new Map<string, Occurrence>();
  const dtstartTzid = tzidParameter(event, "dtstart");
  const iterator = event.iterator();
  let count = 0;
  for (let next = iterator.next(); next; next = iterator.next()) {
    count += 1;
    if (count > MAX_OCCURRENCES_PER_SERIES) {
      log.warn("calendar.ics serie tronquee", count);
      break;
    }
    if (toInstantMs(next, dtstartTzid) >= toMs) break;
    const details = event.getOccurrenceDetails(next);
    if (isCancelled(details.item)) continue;
    const id = `${uid}_${next.toString()}`;
    const occurrence = toOccurrence(details.item, details.startDate, details.endDate, id);
    if (overlaps(occurrence, fromMs, toMs)) found.set(id, occurrence);
  }

  // Une occurrence prevue apres la fenetre peut avoir ete avancee dedans : la boucle ci-dessus ne la voit pas.
  for (const exception of Object.values(event.exceptions ?? {})) {
    if (isCancelled(exception) || exception.modifiesFuture()) continue;
    const id = `${uid}_${exception.recurrenceId.toString()}`;
    if (found.has(id)) continue;
    const occurrence = toOccurrence(exception, exception.startDate, exception.endDate, id);
    if (overlaps(occurrence, fromMs, toMs)) found.set(id, occurrence);
  }
  return [...found.values()];
}

/** Evenements qui recoupent [fromMs, toMs[, evenements en cours inclus, tries par debut. */
export function eventsInWindow(
  calendar: ParsedCalendar,
  fromMs: number,
  toMs: number,
): CalendarEvent[] {
  const occurrences: Occurrence[] = [];
  for (const event of calendar.events) {
    try {
      if (event.isRecurring()) {
        if (!isCancelled(event)) occurrences.push(...expandSeries(event, fromMs, toMs));
        continue;
      }
      if (isCancelled(event)) continue;
      const suffix = event.isRecurrenceException() ? `_${event.recurrenceId.toString()}` : "";
      const fallbackId = `${event.summary ?? "evenement"}_${event.startDate.toString()}`;
      const occurrence = toOccurrence(
        event,
        event.startDate,
        event.endDate,
        event.uid ? `${event.uid}${suffix}` : fallbackId,
      );
      if (overlaps(occurrence, fromMs, toMs)) occurrences.push(occurrence);
    } catch {
      log.warn("calendar.ics evenement ignore");
    }
  }
  return occurrences
    .sort((a, b) => a.startMs - b.startMs || a.event.title.localeCompare(b.event.title, "fr"))
    .map((occurrence) => occurrence.event);
}
