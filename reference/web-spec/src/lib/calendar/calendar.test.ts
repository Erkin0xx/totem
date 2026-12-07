import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { describe, expect, it, vi } from "vitest";
import { CalendarResponseSchema } from "@/lib/contracts/calendar";
import { eventsInWindow, parseIcs } from "./ics";
import {
  CALENDAR_CACHE_MS,
  CALENDAR_RETRY_MS,
  CalendarUnavailableError,
  createCalendarService,
  normalizeIcsUrl,
} from "./service";

const SAMPLE_ICS = readFileSync(
  fileURLToPath(new URL("./fixtures/sample.ics", import.meta.url)),
  "utf8",
);
const DAY_MS = 86_400_000;
/** Lundi 7 decembre 2026, 10:00 a Paris. */
const NOW = Date.UTC(2026, 11, 7, 9, 0);

function eventsFor(nowMs: number, days: number) {
  return eventsInWindow(parseIcs(SAMPLE_ICS), nowMs, nowMs + days * DAY_MS);
}

describe("analyse ICS", () => {
  it("renvoie la semaine a venir triee, evenements en cours inclus", () => {
    const events = eventsFor(NOW, 7);
    expect(events.map((event) => [event.title, event.start])).toEqual([
      ["Collecte des encombrants", "2026-12-07T00:00:00+01:00"],
      ["Atelier en cours", "2026-12-07T08:00:00+01:00"],
      ["Réunion d'équipe", "2026-12-07T09:30:00+01:00"],
      ["Séance de sport (avancée)", "2026-12-08T07:30:00+01:00"],
      ["Livraison", "2026-12-08T18:00:00+01:00"],
      ["Appel avec Tokyo", "2026-12-09T09:00:00+01:00"],
      ["Appel avec New York", "2026-12-10T16:00:00+01:00"],
    ]);
    expect(new Set(events.map((event) => event.id)).size).toBe(events.length);
  });

  it("developpe la recurrence hebdomadaire avec ses exceptions", () => {
    const meetings = eventsFor(NOW, 31).filter((event) => event.title.startsWith("Réunion"));
    expect(meetings.map((event) => [event.title, event.start, event.end, event.location])).toEqual([
      [
        "Réunion d'équipe",
        "2026-12-07T09:30:00+01:00",
        "2026-12-07T10:30:00+01:00",
        "Salle Garonne",
      ],
      [
        "Réunion d'équipe (décalée)",
        "2026-12-22T14:00:00+01:00",
        "2026-12-22T15:00:00+01:00",
        "Visio",
      ],
      [
        "Réunion d'équipe",
        "2026-12-28T09:30:00+01:00",
        "2026-12-28T10:30:00+01:00",
        "Salle Garonne",
      ],
      [
        "Réunion d'équipe",
        "2027-01-04T09:30:00+01:00",
        "2027-01-04T10:30:00+01:00",
        "Salle Garonne",
      ],
    ]);
  });

  it("respecte la fin d'une serie et ne double pas une occurrence deplacee", () => {
    const sport = eventsFor(NOW, 31).filter((event) => event.title.startsWith("Séance"));
    expect(sport.map((event) => event.start)).toEqual(["2026-12-08T07:30:00+01:00"]);
  });

  it("retrouve une occurrence avancee depuis l'exterieur de la fenetre", () => {
    const earlyTuesday = Date.UTC(2026, 11, 8, 5, 0);
    const titles = eventsFor(earlyTuesday, 1).map((event) => event.title);
    expect(titles).toContain("Séance de sport (avancée)");
  });

  it("garde l'heure murale d'une serie apres le passage a l'heure d'ete", () => {
    const march = Date.UTC(2027, 2, 22, 7, 0);
    const meetings = eventsFor(march, 8).filter((event) => event.title === "Réunion d'équipe");
    expect(meetings.map((event) => event.start)).toEqual([
      "2027-03-22T09:30:00+01:00",
      "2027-03-29T09:30:00+02:00",
    ]);
  });

  it("traite les journees entieres avec une fin exclusive", () => {
    const events = eventsFor(NOW, 31);
    expect(events.find((event) => event.title === "Vacances")).toEqual({
      id: "vacances@exemple.totem",
      title: "Vacances",
      start: "2026-12-24T00:00:00+01:00",
      end: "2026-12-27T00:00:00+01:00",
      allDay: true,
      location: null,
    });
    expect(events.find((event) => event.title === "Collecte des encombrants")).toMatchObject({
      allDay: true,
      end: "2026-12-08T00:00:00+01:00",
    });
  });

  it("convertit les fuseaux vers l'heure de Paris", () => {
    const events = eventsFor(NOW, 7);
    expect(events.find((event) => event.title === "Appel avec New York")).toMatchObject({
      start: "2026-12-10T16:00:00+01:00",
      end: "2026-12-10T16:45:00+01:00",
      allDay: false,
    });
    expect(events.find((event) => event.title === "Livraison")).toMatchObject({
      start: "2026-12-08T18:00:00+01:00",
      location: null,
    });
    // TZID sans VTIMEZONE dans le fichier : resolu par la base IANA.
    expect(events.find((event) => event.title === "Appel avec Tokyo")?.end).toBe(
      "2026-12-09T09:30:00+01:00",
    );
  });

  it("ecarte les evenements passes et annules", () => {
    const titles = eventsFor(NOW, 31).map((event) => event.title);
    expect(titles).not.toContain("Rendez-vous passé");
    expect(titles).not.toContain("Dîner annulé");
  });
});

type Outcome = "ok" | "http-error" | "network-error" | "garbage";

function setup(overrides: { icsUrl?: string | undefined; forceDemo?: boolean } = {}) {
  const clock = { now: NOW };
  const upstream: { outcome: Outcome } = { outcome: "ok" };
  const fetchMock = vi.fn<typeof fetch>(async () => {
    if (upstream.outcome === "network-error") throw new TypeError("fetch failed");
    if (upstream.outcome === "http-error") return new Response("introuvable", { status: 404 });
    if (upstream.outcome === "garbage") return new Response("<html>erreur</html>");
    return new Response(SAMPLE_ICS, { headers: { "Content-Type": "text/calendar" } });
  });
  const service = createCalendarService({
    fetch: fetchMock,
    now: () => clock.now,
    icsUrl: "icsUrl" in overrides ? overrides.icsUrl : "webcal://exemple.test/published/2/abc",
    forceDemo: overrides.forceDemo ?? false,
  });
  return { clock, upstream, fetchMock, service };
}

describe("service agenda", () => {
  it("convertit webcal en https", async () => {
    expect(normalizeIcsUrl("webcal://exemple.test/a b")).toBe("https://exemple.test/a%20b");
    expect(normalizeIcsUrl("https://exemple.test/x.ics")).toBe("https://exemple.test/x.ics");
    expect(normalizeIcsUrl("pas une url")).toBeNull();
    expect(normalizeIcsUrl("ftp://exemple.test/x.ics")).toBeNull();

    const { service, fetchMock } = setup();
    await service.get(7);
    expect(String(fetchMock.mock.calls[0]?.[0])).toBe("https://exemple.test/published/2/abc");
  });

  it("renvoie les evenements du lien ICS au format du contrat", async () => {
    const { service } = setup();
    const result = await service.get(7);
    expect(CalendarResponseSchema.safeParse(result).success).toBe(true);
    expect(result).toMatchObject({ source: "live", configured: true });
    expect(result.events).toHaveLength(7);
  });

  it("garde le fichier 5 minutes et recalcule la fenetre a chaque appel", async () => {
    const { service, fetchMock, clock } = setup();
    await service.get(7);
    clock.now += CALENDAR_CACHE_MS - 1000;
    const later = await service.get(1);
    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(later.events.map((event) => event.title)).toContain("Réunion d'équipe");
    clock.now += 2000;
    await service.get(7);
    expect(fetchMock).toHaveBeenCalledTimes(2);
  });

  it("sert le dernier fichier connu quand le lien echoue", async () => {
    const { service, fetchMock, clock, upstream } = setup();
    const first = await service.get(7);
    clock.now += CALENDAR_CACHE_MS + 1000;
    upstream.outcome = "http-error";
    const stale = await service.get(7);
    expect(stale.fetchedAt).toBe(first.fetchedAt);
    expect(stale.events.length).toBeGreaterThan(0);

    clock.now += CALENDAR_RETRY_MS - 1000;
    await service.get(7);
    expect(fetchMock).toHaveBeenCalledTimes(2);

    upstream.outcome = "garbage";
    clock.now += 2000;
    expect((await service.get(7)).fetchedAt).toBe(first.fetchedAt);
    expect(fetchMock).toHaveBeenCalledTimes(3);
  });

  it("echoue sans cache quand le lien est injoignable ou illisible", async () => {
    for (const outcome of ["network-error", "garbage"] as const) {
      const { service, upstream } = setup();
      upstream.outcome = outcome;
      await expect(service.get(7)).rejects.toBeInstanceOf(CalendarUnavailableError);
    }
  });

  it("sert des exemples dates par rapport a aujourd'hui quand l'agenda n'est pas configure", async () => {
    const { service, fetchMock } = setup({ icsUrl: undefined });
    const result = await service.get(7);
    expect(CalendarResponseSchema.safeParse(result).success).toBe(true);
    expect(result).toMatchObject({ source: "demo", configured: false });
    expect(result.events.find((event) => event.title === "Réunion d'équipe")).toMatchObject({
      start: "2026-12-08T09:30:00+01:00",
      end: "2026-12-08T10:30:00+01:00",
      allDay: false,
    });
    expect(result.events.map((event) => event.start)).toEqual(
      [...result.events.map((event) => event.start)].sort(),
    );
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("force la demo meme avec un lien configure", async () => {
    const { service, fetchMock } = setup({ forceDemo: true });
    const result = await service.get(7);
    expect(result).toMatchObject({ source: "demo", configured: true });
    expect(fetchMock).not.toHaveBeenCalled();
  });
});
