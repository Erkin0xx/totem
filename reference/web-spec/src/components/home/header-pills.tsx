"use client";

import type { ReactNode } from "react";
import { RotateCw } from "lucide-react";
import { useCalendar, useNow, useWeather } from "@/lib/client/hooks";
import { calendarResource, weatherResource } from "@/lib/client/stores";
import { formatEventTime, formatRelativeDay, isOngoing, isUpcoming } from "@/lib/format/date";
import { formatTemperature } from "@/lib/format/number";
import { cn } from "@/components/ui/cn";
import { DemoBadge } from "@/components/ui/demo-badge";
import { Skeleton } from "@/components/ui/skeleton";

const PILL = "flex h-[76px] min-w-[92px] flex-col justify-center rounded-control bg-surface px-3.5 text-left";

function Pill({ caption, value, detail, demo, className }: { caption: string; value: ReactNode; detail: string; demo?: boolean; className?: string }) {
  return (
    <div className={cn(PILL, "relative", className)}>
      {demo ? <DemoBadge className="absolute -top-3 right-2 bg-bg" /> : null}
      <p className="truncate text-[13px] leading-4 font-semibold text-muted">{caption}</p>
      <p className="truncate text-[26px] leading-8 font-semibold tabular-nums">{value}</p>
      <p className="truncate text-[13px] leading-4 text-muted">{detail}</p>
    </div>
  );
}

function RetryPill({ caption, onRetry }: { caption: string; onRetry: () => void }) {
  return (
    <button type="button" onClick={onRetry} aria-label={`${caption} indisponible, réessayer`} className={cn(PILL, "active:bg-surface-2")}>
      <span className="text-[13px] leading-4 font-semibold text-muted">{caption}</span>
      <span className="flex h-8 items-center text-muted">
        <RotateCw aria-hidden="true" size={22} strokeWidth={2.25} />
      </span>
      <span className="text-[13px] leading-4 text-muted">Réessayer</span>
    </button>
  );
}

function WeatherPills() {
  const weather = useWeather();
  if (weather.status === "loading") return <Skeleton className="h-[76px] w-[92px]" />;
  if (weather.data === null) return <RetryPill caption="Météo" onRetry={() => void weatherResource.refresh()} />;

  const { location, current, airQuality, source } = weather.data;
  const showAir = airQuality !== null && (airQuality.europeanAqi !== null || airQuality.label !== null);
  return (
    <>
      <Pill
        caption={location.name}
        value={formatTemperature(current.temperatureC)}
        detail={current.label}
        demo={source === "demo"}
        className="max-w-[150px]"
      />
      {showAir ? (
        <Pill
          caption="Air"
          value={airQuality.europeanAqi === null ? airQuality.label : Math.round(airQuality.europeanAqi)}
          detail={airQuality.europeanAqi === null ? "Qualité de l'air" : (airQuality.label ?? "Indice européen")}
          className="max-w-[130px]"
        />
      ) : null}
    </>
  );
}

function NextEventPill() {
  const calendar = useCalendar();
  const now = useNow();
  if (calendar.status === "loading" || now === null) return <Skeleton className="h-[76px] w-[120px]" />;
  if (calendar.data === null) return <RetryPill caption="Agenda" onRetry={() => void calendarResource.refresh()} />;

  const today = new Date(now);
  const next = calendar.data.events.find((event) => isUpcoming(event, today));
  if (next === undefined) return null;
  return (
    <Pill
      caption={isOngoing(next, today) && !next.allDay ? "En ce moment" : formatRelativeDay(new Date(next.start), today)}
      value={formatEventTime(next)}
      detail={next.title}
      demo={calendar.data.source === "demo"}
      className="max-w-[176px] min-w-0 shrink"
    />
  );
}

/** Pastilles de l'en-tete : uniquement ce que les API fournissent (meteo, qualite de l'air, prochain evenement). */
export function HeaderPills() {
  return (
    <div className="flex min-w-0 justify-end gap-2.5">
      <WeatherPills />
      <NextEventPill />
    </div>
  );
}
