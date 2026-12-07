"use client";

import { useAudio, useCalendar, useLights, useWeather } from "@/lib/client/hooks";
import { cn } from "@/components/ui/cn";

type ServiceLevel = "live" | "demo" | "down" | "loading";

type ServiceRow = { name: string; level: ServiceLevel; detail: string };

const LEVEL_LABEL: Record<ServiceLevel, string> = {
  live: "Réel",
  demo: "Démo",
  down: "Indisponible",
  loading: "Vérification",
};

const LEVEL_DOT: Record<ServiceLevel, string> = {
  live: "bg-positive",
  demo: "bg-warning",
  down: "bg-danger",
  loading: "bg-track",
};

type Probe<T> = { status: "loading" | "ready" | "error"; data: T | null; error: string | null };

function describe<T extends { source: "live" | "demo" }>(
  name: string,
  probe: Probe<T>,
  detail: (data: T) => { level?: ServiceLevel; detail: string },
): ServiceRow {
  if (probe.status === "loading") return { name, level: "loading", detail: "" };
  if (probe.data === null) return { name, level: "down", detail: probe.error ?? "Pas de réponse." };
  const described = detail(probe.data);
  return { name, level: described.level ?? probe.data.source, detail: described.detail };
}

function count(value: number, singular: string, plural: string): string {
  return `${value} ${value === 1 ? singular : plural}`;
}

/** Etat de chaque service, deduit des reponses des API : reel, demo ou indisponible. */
export function ServicesList() {
  const lights = useLights();
  const audio = useAudio();
  const weather = useWeather();
  const calendar = useCalendar();

  const rows: ServiceRow[] = [
    describe("Lumières", lights, (data) =>
      data.connected
        ? { detail: data.source === "demo" ? "Lampes d'exemple." : `${count(data.lights.length, "lampe", "lampes")} sur le pont Hue.` }
        : { level: "down", detail: "Hue n'est pas relié." },
    ),
    describe("Son", audio, (data) => ({
      detail: data.source === "demo" ? "Lecteur d'exemple." : data.online ? "Le Mac répond." : "Le Mac est éteint.",
    })),
    describe("Météo", weather, (data) => ({
      detail: data.source === "demo" ? "Relevés d'exemple." : `Relevés pour ${data.location.name}.`,
    })),
    describe("Agenda", calendar, (data) => ({
      detail:
        data.source === "demo"
          ? "Événements d'exemple."
          : data.configured
            ? `${count(data.events.length, "événement", "événements")} sur 7 jours.`
            : "Le lien de l'agenda manque.",
    })),
  ];

  return (
    <ul className="mt-2 flex flex-col">
      {rows.map((row) => (
        <li key={row.name} className="flex min-h-[52px] items-center justify-between gap-3 border-t border-border first:border-t-0">
          <span className="min-w-0">
            <span className="block text-[16px] leading-5 font-semibold">{row.name}</span>
            {row.detail !== "" ? <span className="block text-[13px] leading-4 text-muted">{row.detail}</span> : null}
          </span>
          <span className={cn("flex shrink-0 items-center gap-2 text-[15px] font-semibold", row.level === "loading" && "text-muted")}>
            <span aria-hidden="true" className={cn("size-2.5 rounded-full", LEVEL_DOT[row.level])} />
            {LEVEL_LABEL[row.level]}
          </span>
        </li>
      ))}
    </ul>
  );
}
