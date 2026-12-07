import "server-only";
import type { CalendarEvent } from "@/lib/contracts/calendar";
import { startOfZonedDay, toZonedIso } from "./zoned-time";

const MINUTE_MS = 60_000;

type DemoEntry = {
  title: string;
  dayOffset: number;
  location: string | null;
} & ({ allDay: true } | { allDay: false; startMinutes: number; durationMinutes: number });

const DEMO_ENTRIES: readonly DemoEntry[] = [
  { title: "Télétravail", dayOffset: 0, allDay: true, location: null },
  {
    title: "Réunion d'équipe",
    dayOffset: 1,
    allDay: false,
    startMinutes: 9 * 60 + 30,
    durationMinutes: 60,
    location: "Salle Garonne",
  },
  {
    title: "Déjeuner en ville",
    dayOffset: 2,
    allDay: false,
    startMinutes: 12 * 60 + 30,
    durationMinutes: 90,
    location: "Centre-ville",
  },
  { title: "Collecte des encombrants", dayOffset: 3, allDay: true, location: null },
  {
    title: "Séance de sport",
    dayOffset: 4,
    allDay: false,
    startMinutes: 18 * 60 + 30,
    durationMinutes: 60,
    location: "Salle de sport",
  },
];

export type DemoOccurrence = { event: CalendarEvent; startMs: number; endMs: number };

/** Evenements d'exemple places par rapport au jour courant (heure de Paris). */
export function demoOccurrences(nowMs: number): DemoOccurrence[] {
  return DEMO_ENTRIES.map((entry, index) => {
    const dayStartMs = startOfZonedDay(nowMs, entry.dayOffset);
    const startMs = entry.allDay ? dayStartMs : dayStartMs + entry.startMinutes * MINUTE_MS;
    const endMs = entry.allDay
      ? startOfZonedDay(nowMs, entry.dayOffset + 1)
      : startMs + entry.durationMinutes * MINUTE_MS;
    return {
      startMs,
      endMs,
      event: {
        id: `demo-${index + 1}`,
        title: entry.title,
        start: toZonedIso(startMs),
        end: toZonedIso(endMs),
        allDay: entry.allDay,
        location: entry.location,
      },
    };
  });
}
