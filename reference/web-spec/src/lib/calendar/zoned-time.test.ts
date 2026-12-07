import { describe, expect, it } from "vitest";
import {
  isKnownTimeZone,
  startOfZonedDay,
  toZonedIso,
  wallClockAt,
  wallClockToInstant,
} from "./zoned-time";

describe("zoned-time", () => {
  it("ecrit un instant en ISO avec le decalage de Paris, ete comme hiver", () => {
    expect(toZonedIso(Date.UTC(2026, 11, 7, 8, 30))).toBe("2026-12-07T09:30:00+01:00");
    expect(toZonedIso(Date.UTC(2026, 6, 14, 8, 30))).toBe("2026-07-14T10:30:00+02:00");
    expect(toZonedIso(Date.UTC(2026, 11, 7, 8, 30), "America/New_York")).toBe(
      "2026-12-07T03:30:00-05:00",
    );
  });

  it("convertit une heure murale en instant de part et d'autre du changement d'heure", () => {
    const winter = { year: 2026, month: 3, day: 28, hour: 9, minute: 30, second: 0 };
    const summer = { ...winter, day: 30 };
    expect(wallClockToInstant(winter)).toBe(Date.UTC(2026, 2, 28, 8, 30));
    expect(wallClockToInstant(summer)).toBe(Date.UTC(2026, 2, 30, 7, 30));
    expect(wallClockAt(wallClockToInstant(summer))).toEqual(summer);
  });

  it("trouve minuit du jour courant et des jours voisins", () => {
    const now = Date.UTC(2026, 11, 6, 23, 30);
    expect(toZonedIso(startOfZonedDay(now))).toBe("2026-12-07T00:00:00+01:00");
    expect(toZonedIso(startOfZonedDay(now, 1))).toBe("2026-12-08T00:00:00+01:00");
    expect(toZonedIso(startOfZonedDay(Date.UTC(2026, 2, 29, 12), 1))).toBe(
      "2026-03-30T00:00:00+02:00",
    );
  });

  it("reconnait un fuseau IANA", () => {
    expect(isKnownTimeZone("Europe/Paris")).toBe(true);
    expect(isKnownTimeZone("Romance Standard Time")).toBe(false);
  });
});
