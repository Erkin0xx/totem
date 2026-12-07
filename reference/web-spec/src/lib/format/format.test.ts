import { describe, expect, it } from "vitest";
import {
  daysFromNow,
  formatClock,
  formatEventTime,
  formatEventWhen,
  formatLongDate,
  formatRelativeDay,
  isOngoing,
  isUpcoming,
  isWithinWindow,
} from "./date";
import { formatTrackTime, progressRatio } from "./duration";
import { formatPercent, formatTemperature } from "./number";

const paris = { timeZone: "Europe/Paris" };
const now = new Date("2026-12-06T21:42:00+01:00");

describe("dates", () => {
  it("ecrit la date en clair et l'heure sans zero inutile", () => {
    expect(formatLongDate(now, paris)).toBe("Dimanche 6 décembre");
    expect(formatLongDate(new Date("2027-01-01T08:00:00+01:00"), paris)).toBe("Vendredi 1er janvier");
    expect(formatClock(now, paris)).toBe("21:42");
    expect(formatClock(new Date("2026-12-07T09:05:00+01:00"), paris)).toBe("9:05");
    expect(formatClock(new Date("2026-12-07T00:00:00+01:00"), paris)).toBe("0:00");
  });

  it("compte les jours civils dans le fuseau demande, pas par tranches de 24 h", () => {
    expect(daysFromNow(new Date("2026-12-07T00:10:00+01:00"), now, paris)).toBe(1);
    expect(daysFromNow(new Date("2026-12-06T23:59:00+01:00"), now, paris)).toBe(0);
    expect(daysFromNow(new Date("2026-12-07T00:10:00+01:00"), now, { timeZone: "UTC" })).toBe(0);
  });

  it("nomme le jour par rapport a aujourd'hui", () => {
    expect(formatRelativeDay(now, now, paris)).toBe("Aujourd'hui");
    expect(formatRelativeDay(new Date("2026-12-07T09:30:00+01:00"), now, paris)).toBe("Demain");
    expect(formatRelativeDay(new Date("2026-12-08T14:00:00+01:00"), now, paris)).toBe("Mardi 8");
    expect(formatRelativeDay(new Date("2026-12-08T14:00:00+01:00"), now, { ...paris, short: true })).toBe("Mar. 8");
  });

  it("decrit le moment d'un evenement", () => {
    const meeting = { start: "2026-12-07T09:30:00+01:00", end: "2026-12-07T10:30:00+01:00", allDay: false };
    const birthday = { start: "2026-12-10T00:00:00+01:00", end: "2026-12-11T00:00:00+01:00", allDay: true };
    const film = { start: "2026-12-06T21:00:00+01:00", end: "2026-12-06T23:00:00+01:00", allDay: false };
    expect(formatEventTime(meeting, paris)).toBe("9:30");
    expect(formatEventTime(birthday, paris)).toBe("Journée");
    expect(formatEventWhen(meeting, now, paris)).toBe("Demain 9:30");
    expect(formatEventWhen(birthday, now, paris)).toBe("Jeu. 10");
    expect(formatEventWhen(film, now, paris)).toBe("En ce moment");
    expect(isOngoing(film, now)).toBe(true);
    expect(isOngoing(meeting, now)).toBe(false);
  });

  it("ecarte les evenements termines et les dates illisibles", () => {
    expect(isUpcoming({ start: "2026-12-06T10:00:00+01:00", end: "2026-12-06T11:00:00+01:00", allDay: false }, now)).toBe(false);
    expect(isUpcoming({ start: "2026-12-06T21:00:00+01:00", end: "2026-12-06T23:00:00+01:00", allDay: false }, now)).toBe(true);
    expect(isUpcoming({ start: "?", end: "?", allDay: false }, now)).toBe(false);
  });

  it("respecte la fenetre d'affichage d'un message", () => {
    expect(isWithinWindow(null, null, now)).toBe(true);
    expect(isWithinWindow("2026-12-07T08:00:00+01:00", null, now)).toBe(false);
    expect(isWithinWindow("2026-12-06T08:00:00+01:00", "2026-12-06T22:00:00+01:00", now)).toBe(true);
    expect(isWithinWindow(null, "2026-12-06T21:42:00+01:00", now)).toBe(false);
  });
});

describe("durees", () => {
  it("ecrit la position d'un morceau", () => {
    expect(formatTrackTime(134)).toBe("2:14");
    expect(formatTrackTime(245.9)).toBe("4:05");
    expect(formatTrackTime(3725)).toBe("1:02:05");
    expect(formatTrackTime(-3)).toBe("0:00");
    expect(formatTrackTime(Number.NaN)).toBe("0:00");
  });

  it("borne la progression entre 0 et 1", () => {
    expect(progressRatio(134, 245)).toBeCloseTo(0.547, 3);
    expect(progressRatio(300, 245)).toBe(1);
    expect(progressRatio(10, null)).toBe(0);
    expect(progressRatio(10, 0)).toBe(0);
  });
});

describe("nombres", () => {
  it("arrondit les temperatures et les pourcentages", () => {
    expect(formatTemperature(9.2)).toBe("9°");
    expect(formatTemperature(-0.4)).toBe("0°");
    expect(formatTemperature(-2.5)).toBe("-2°");
    expect(formatPercent(69.6)).toBe("70 %");
  });
});
