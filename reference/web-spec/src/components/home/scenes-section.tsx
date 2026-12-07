"use client";

import { useState } from "react";
import { Power } from "lucide-react";
import { useLights, useScenes } from "@/lib/client/hooks";
import { lightsStore, scenesResource } from "@/lib/client/lights";
import { cn } from "@/components/ui/cn";
import { DemoBadge } from "@/components/ui/demo-badge";
import { ErrorNote } from "@/components/ui/error-note";
import { SectionTitle } from "@/components/ui/section-title";
import { Skeleton } from "@/components/ui/skeleton";

const ALL_OFF = "all-off";

export function ScenesSection() {
  const scenes = useScenes();
  const lights = useLights();
  const [pending, setPending] = useState<string | null>(null);

  if (lights.data !== null && !lights.data.connected) return null;
  if (lights.status === "error") return null;

  async function run(key: string, action: () => Promise<unknown>) {
    if (pending !== null) return;
    setPending(key);
    try {
      await action();
    } finally {
      setPending(null);
    }
  }

  const list = scenes.data?.scenes ?? [];

  return (
    <section className="flex flex-col gap-2.5">
      <SectionTitle title="Scènes">{scenes.data?.source === "demo" ? <DemoBadge /> : null}</SectionTitle>
      <div className="flex h-14 gap-3">
        {scenes.status === "loading" ? (
          <div aria-busy="true" className="grid min-w-0 flex-1 grid-cols-4 gap-3">
            {[0, 1, 2, 3].map((index) => (
              <Skeleton key={index} className="bg-surface" />
            ))}
          </div>
        ) : scenes.data === null ? (
          <ErrorNote
            message="Les scènes sont indisponibles."
            onRetry={() => void scenesResource.refresh()}
            className="min-w-0 flex-1 rounded-control bg-surface pr-1.5 pl-4"
          />
        ) : list.length === 0 ? (
          <p className="flex min-w-0 flex-1 items-center rounded-control bg-surface px-4 text-[15px] text-muted">
            Aucune scène pour l&apos;instant. Crée-les dans l&apos;app Hue.
          </p>
        ) : (
          <ul className="no-scrollbar flex min-w-0 flex-1 gap-3 overflow-x-auto overscroll-contain">
            {list.map((scene) => (
              <li key={scene.id} className="min-w-[96px] flex-1">
                <button
                  type="button"
                  aria-busy={pending === scene.id}
                  onClick={() => void run(scene.id, () => lightsStore.activateScene(scene.id))}
                  className={cn(
                    "h-14 w-full truncate rounded-control bg-surface px-2 text-[15px] font-semibold transition-transform active:scale-[0.97] active:bg-surface-2",
                    pending === scene.id && "bg-surface-2 motion-safe:animate-pulse",
                  )}
                >
                  {scene.name}
                </button>
              </li>
            ))}
          </ul>
        )}
        <button
          type="button"
          aria-busy={pending === ALL_OFF}
          disabled={lights.data === null}
          onClick={() => void run(ALL_OFF, () => lightsStore.allOff())}
          className={cn(
            "flex h-14 shrink-0 items-center gap-2 rounded-control bg-primary px-4 text-[15px] font-semibold text-primary-text transition-transform active:scale-[0.97] disabled:opacity-40",
            pending === ALL_OFF && "motion-safe:animate-pulse",
          )}
        >
          <Power aria-hidden="true" size={17} strokeWidth={2.5} />
          Tout éteindre
        </button>
      </div>
    </section>
  );
}
