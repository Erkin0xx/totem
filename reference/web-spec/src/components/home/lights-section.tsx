"use client";

import Link from "next/link";
import { useLights, useSelectedLightId } from "@/lib/client/hooks";
import { lightsStore } from "@/lib/client/lights";
import { lightSelection, resolveSelectedLight } from "@/lib/client/selection";
import { cn } from "@/components/ui/cn";
import { DemoBadge } from "@/components/ui/demo-badge";
import { ErrorNote } from "@/components/ui/error-note";
import { SectionTitle } from "@/components/ui/section-title";
import { Skeleton } from "@/components/ui/skeleton";
import { LightTile } from "./light-tile";

const AREA = "h-[196px]";
const PANEL = "flex flex-col justify-center gap-3 rounded-card bg-surface px-6";

function litSummary(count: number): string {
  if (count === 0) return "Tout est éteint";
  return count === 1 ? "1 allumée" : `${count} allumées`;
}

export function LightsSection() {
  const { status, data, error, actionError } = useLights();
  const selectedId = useSelectedLightId();

  if (status === "loading") {
    return (
      <section aria-busy="true" className="flex flex-col gap-2.5">
        <SectionTitle title="Lumières" />
        <div className={cn(AREA, "grid grid-cols-2 gap-3")}>
          {[0, 1, 2, 3].map((index) => (
            <Skeleton key={index} className="rounded-card bg-surface" />
          ))}
        </div>
      </section>
    );
  }

  if (data === null) {
    return (
      <section className="flex flex-col gap-2.5">
        <SectionTitle title="Lumières" />
        <div className={cn(AREA, PANEL)}>
          <p className="text-[17px] font-semibold">Les lampes ne répondent pas</p>
          <ErrorNote message={error ?? "Une erreur est survenue."} onRetry={() => void lightsStore.refresh()} />
        </div>
      </section>
    );
  }

  if (!data.connected) {
    return (
      <section className="flex flex-col gap-2.5">
        <SectionTitle title="Lumières" />
        <div className={cn(AREA, PANEL)}>
          <p className="text-[17px] font-semibold">Hue n&apos;est pas encore relié</p>
          <div className="flex items-center justify-between gap-3">
            <p className="text-[15px] text-muted">Relie le pont Hue pour piloter les lampes d&apos;ici.</p>
            <Link
              href="/reglages"
              className="flex h-11 shrink-0 items-center rounded-control bg-primary px-4 text-[15px] font-semibold text-primary-text"
            >
              Ouvrir les réglages
            </Link>
          </div>
        </div>
      </section>
    );
  }

  const { lights } = data;
  const roomNames = [...new Set(lights.map((light) => light.roomName))];
  const singleRoom = roomNames.length === 1 ? (roomNames[0] ?? null) : null;
  const selected = resolveSelectedLight(lights, selectedId);
  const litCount = lights.filter((light) => light.on && light.reachable).length;

  return (
    <section className="flex flex-col gap-2.5">
      <SectionTitle title={singleRoom ?? "Lumières"}>
        {data.source === "demo" ? <DemoBadge /> : null}
        <p
          role="status"
          className={cn("ml-auto truncate text-[15px]", actionError !== null || error !== null ? "text-danger" : "text-muted")}
        >
          {actionError ?? (error !== null ? "Connexion perdue" : lights.length > 0 ? litSummary(litCount) : null)}
        </p>
      </SectionTitle>
      {lights.length === 0 ? (
        <div className={cn(AREA, PANEL)}>
          <p className="text-[15px] text-muted">Aucune lampe trouvée sur le pont Hue. Ajoute-les d&apos;abord dans l&apos;app Hue.</p>
        </div>
      ) : (
        <div
          className={cn(
            AREA,
            "no-scrollbar grid auto-rows-[92px] gap-3 overflow-y-auto overscroll-contain",
            lights.length > 4 ? "grid-cols-3" : "grid-cols-2",
          )}
        >
          {lights.map((light) => (
            <LightTile
              key={light.id}
              light={light}
              selected={selected?.id === light.id}
              showRoom={singleRoom === null}
              onToggle={() => {
                lightSelection.select(light.id);
                lightsStore.setOn(light.id, !light.on);
              }}
              onSelect={() => lightSelection.select(light.id)}
            />
          ))}
        </div>
      )}
    </section>
  );
}
