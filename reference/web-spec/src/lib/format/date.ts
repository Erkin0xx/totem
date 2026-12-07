const LOCALE = "fr-FR";
const DAY_MS = 86_400_000;

type ZoneOption = { timeZone?: string };

function capitalize(text: string): string {
  return text.charAt(0).toUpperCase() + text.slice(1);
}

function parts(date: Date, options: Intl.DateTimeFormatOptions): Record<string, string> {
  const result: Record<string, string> = {};
  for (const part of new Intl.DateTimeFormat(LOCALE, options).formatToParts(date)) {
    result[part.type] = part.value;
  }
  return result;
}

/** Rang du jour civil dans le fuseau demande, pour comparer deux dates sans tenir compte de l'heure. */
function dayIndex(date: Date, timeZone?: string): number {
  const { year, month, day } = parts(date, { timeZone, year: "numeric", month: "numeric", day: "numeric" });
  return Math.round(Date.UTC(Number(year), Number(month) - 1, Number(day)) / DAY_MS);
}

/** "Dimanche 6 décembre" */
export function formatLongDate(date: Date, { timeZone }: ZoneOption = {}): string {
  const { weekday, day, month } = parts(date, { timeZone, weekday: "long", day: "numeric", month: "long" });
  return `${capitalize(weekday ?? "")} ${day === "1" ? "1er" : day} ${month}`;
}

/** "21:42", "9:05" */
export function formatClock(date: Date, { timeZone }: ZoneOption = {}): string {
  const { hour, minute } = parts(date, { timeZone, hour: "numeric", minute: "2-digit", hourCycle: "h23" });
  return `${Number(hour)}:${minute}`;
}

/** Nombre de jours civils entre maintenant et la date (0 = aujourd'hui, 1 = demain, negatif = passe). */
export function daysFromNow(date: Date, now: Date, { timeZone }: ZoneOption = {}): number {
  return dayIndex(date, timeZone) - dayIndex(now, timeZone);
}

/** "Aujourd'hui", "Demain", "Mardi 8". Avec short : "Mar. 8", pour les colonnes etroites. */
export function formatRelativeDay(date: Date, now: Date, { timeZone, short = false }: ZoneOption & { short?: boolean } = {}): string {
  const offset = daysFromNow(date, now, { timeZone });
  if (offset === 0) return "Aujourd'hui";
  if (offset === 1) return "Demain";
  if (offset === -1) return "Hier";
  const { weekday, day } = parts(date, { timeZone, weekday: short ? "short" : "long", day: "numeric" });
  return `${capitalize(weekday ?? "")} ${day === "1" ? "1er" : day}`;
}

export type EventTiming = { start: string; end: string; allDay: boolean };

/** Un evenement est a venir tant qu'il n'est pas termine. */
export function isUpcoming(event: EventTiming, now: Date): boolean {
  const end = new Date(event.end).getTime();
  return Number.isFinite(end) && end > now.getTime();
}

export function isOngoing(event: EventTiming, now: Date): boolean {
  const start = new Date(event.start).getTime();
  return Number.isFinite(start) && start <= now.getTime() && isUpcoming(event, now);
}

/** "9:30", "Journée" pour un evenement sur la journee entiere. */
export function formatEventTime(event: EventTiming, options: ZoneOption = {}): string {
  if (event.allDay) return "Journée";
  return formatClock(new Date(event.start), options);
}

/** "Demain 9:30", "Mar. 8 14:00", "En ce moment". Un evenement sur la journee n'affiche que son jour. */
export function formatEventWhen(event: EventTiming, now: Date, options: ZoneOption = {}): string {
  if (!event.allDay && isOngoing(event, now)) return "En ce moment";
  const day = formatRelativeDay(new Date(event.start), now, { ...options, short: true });
  return event.allDay ? day : `${day} ${formatClock(new Date(event.start), options)}`;
}

/** Vrai si la fenetre d'affichage d'un message contient l'instant donne. */
export function isWithinWindow(showFrom: string | null, expiresAt: string | null, now: Date): boolean {
  const time = now.getTime();
  if (showFrom !== null) {
    const from = new Date(showFrom).getTime();
    if (Number.isFinite(from) && from > time) return false;
  }
  if (expiresAt !== null) {
    const until = new Date(expiresAt).getTime();
    if (Number.isFinite(until) && until <= time) return false;
  }
  return true;
}
