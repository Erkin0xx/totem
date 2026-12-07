import "server-only";

/** Fuseau d'affichage de Totem : toutes les heures sortent en ISO avec le decalage de ce fuseau. */
export const DISPLAY_TIME_ZONE = "Europe/Paris";

export type WallClock = {
  year: number;
  month: number;
  day: number;
  hour: number;
  minute: number;
  second: number;
};

const formatters = new Map<string, Intl.DateTimeFormat>();

function formatterFor(timeZone: string): Intl.DateTimeFormat {
  let formatter = formatters.get(timeZone);
  if (!formatter) {
    formatter = new Intl.DateTimeFormat("en-US", {
      timeZone,
      hourCycle: "h23",
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
      hour: "2-digit",
      minute: "2-digit",
      second: "2-digit",
    });
    formatters.set(timeZone, formatter);
  }
  return formatter;
}

export function isKnownTimeZone(timeZone: string): boolean {
  try {
    formatterFor(timeZone);
    return true;
  } catch {
    return false;
  }
}

export function wallClockAt(instantMs: number, timeZone: string = DISPLAY_TIME_ZONE): WallClock {
  const parts: Record<string, number> = {};
  for (const part of formatterFor(timeZone).formatToParts(new Date(instantMs))) {
    if (part.type !== "literal") parts[part.type] = Number(part.value);
  }
  return {
    year: parts.year ?? 0,
    month: parts.month ?? 1,
    day: parts.day ?? 1,
    hour: parts.hour ?? 0,
    minute: parts.minute ?? 0,
    second: parts.second ?? 0,
  };
}

function wallClockAsUtc(wall: WallClock): number {
  return Date.UTC(wall.year, wall.month - 1, wall.day, wall.hour, wall.minute, wall.second);
}

function offsetMsAt(instantMs: number, timeZone: string): number {
  const wholeSecond = Math.floor(instantMs / 1000) * 1000;
  return wallClockAsUtc(wallClockAt(wholeSecond, timeZone)) - wholeSecond;
}

/**
 * Instant correspondant a une heure murale dans un fuseau. Pour une heure qui n'existe pas
 * (passage a l'heure d'ete) ou qui existe deux fois (passage a l'heure d'hiver), renvoie un instant voisin stable.
 */
export function wallClockToInstant(wall: WallClock, timeZone: string = DISPLAY_TIME_ZONE): number {
  const naive = wallClockAsUtc(wall);
  const firstGuess = naive - offsetMsAt(naive, timeZone);
  return naive - offsetMsAt(firstGuess, timeZone);
}

function pad(value: number, length = 2): string {
  return String(value).padStart(length, "0");
}

export function toIsoDate(wall: Pick<WallClock, "year" | "month" | "day">): string {
  return `${pad(wall.year, 4)}-${pad(wall.month)}-${pad(wall.day)}`;
}

/** Ex. 2026-12-07T09:30:00+01:00. */
export function toZonedIso(instantMs: number, timeZone: string = DISPLAY_TIME_ZONE): string {
  const wall = wallClockAt(instantMs, timeZone);
  const offsetMinutes = Math.round(offsetMsAt(instantMs, timeZone) / 60_000);
  const sign = offsetMinutes < 0 ? "-" : "+";
  const absolute = Math.abs(offsetMinutes);
  const offset = `${sign}${pad(Math.floor(absolute / 60))}:${pad(absolute % 60)}`;
  return `${toIsoDate(wall)}T${pad(wall.hour)}:${pad(wall.minute)}:${pad(wall.second)}${offset}`;
}

/** Minuit (heure murale) du jour situe `offsetDays` jours apres celui de l'instant donne. */
export function startOfZonedDay(
  instantMs: number,
  offsetDays = 0,
  timeZone: string = DISPLAY_TIME_ZONE,
): number {
  const wall = wallClockAt(instantMs, timeZone);
  const shifted = new Date(Date.UTC(wall.year, wall.month - 1, wall.day + offsetDays));
  return wallClockToInstant(
    {
      year: shifted.getUTCFullYear(),
      month: shifted.getUTCMonth() + 1,
      day: shifted.getUTCDate(),
      hour: 0,
      minute: 0,
      second: 0,
    },
    timeZone,
  );
}
