"use client";

import type { ReactNode } from "react";
import Link from "next/link";
import { Sun } from "lucide-react";
import { sameColor } from "@/lib/client/color";
import { useLights, useSelectedLightId } from "@/lib/client/hooks";
import { LIGHT_COLOR_PRESETS } from "@/lib/client/light-presets";
import { lightsStore } from "@/lib/client/lights";
import { resolveSelectedLight } from "@/lib/client/selection";
import { formatPercent } from "@/lib/format/number";
import { cn } from "@/components/ui/cn";
import { Range } from "@/components/ui/range";
import { CardLabel } from "@/components/ui/section-title";
import { Skeleton } from "@/components/ui/skeleton";
import { Switch } from "@/components/ui/switch";
import { lightStatus } from "./light-tile";

const CARD = "flex h-[236px] shrink-0 flex-col gap-2 rounded-card bg-surface p-5";

function Placeholder({ children }: { children: ReactNode }) {
  return (
    <section className={CARD}>
      <CardLabel>Lampe sélectionnée</CardLabel>
      <div className="flex flex-1 flex-col justify-center gap-3 text-[15px] text-muted">{children}</div>
    </section>
  );
}

export function SelectedLightCard() {
  const { status, data } = useLights();
  const selectedId = useSelectedLightId();

  if (status === "loading") {
    return (
      <section aria-busy="true" className={CARD}>
        <CardLabel>Lampe sélectionnée</CardLabel>
        <Skeleton className="h-11 w-2/3" />
        <Skeleton className="h-11" />
        <Skeleton className="h-11" />
      </section>
    );
  }
  if (data === null) {
    return (
      <Placeholder>
        <p>Les réglages reviendront dès que les lampes répondront.</p>
      </Placeholder>
    );
  }
  if (!data.connected) {
    return (
      <Placeholder>
        <p>Relie Hue pour régler la luminosité et la couleur de chaque lampe.</p>
        <Link href="/reglages" className="flex h-11 items-center self-start rounded-control bg-surface-2 px-4 font-semibold text-text active:bg-surface-3">
          Ouvrir les réglages
        </Link>
      </Placeholder>
    );
  }

  const light = resolveSelectedLight(data.lights, selectedId);
  if (light === null) {
    return (
      <Placeholder>
        <p>Aucune lampe à régler pour l&apos;instant.</p>
      </Placeholder>
    );
  }

  const disabled = !light.reachable;
  return (
    <section className={CARD}>
      <CardLabel>Lampe sélectionnée</CardLabel>

      <div className="flex h-11 items-center justify-between gap-3">
        <p className="min-w-0 truncate">
          <span className="text-[17px] font-semibold">{light.name}</span>
          <span className={cn("ml-2 text-sm", light.reachable ? "text-muted" : "text-warning")}>{lightStatus(light)}</span>
        </p>
        <Switch
          label={`${light.name} allumée`}
          checked={light.on && light.reachable}
          disabled={disabled}
          onChange={(on) => lightsStore.setOn(light.id, on)}
        />
      </div>

      <div className="flex items-center gap-3">
        <Sun aria-hidden="true" size={20} className={cn("shrink-0 text-muted", disabled && "opacity-40")} />
        <Range
          label={`Luminosité de ${light.name}`}
          min={1}
          value={Math.max(1, light.brightness)}
          valueText={formatPercent(light.brightness)}
          disabled={disabled}
          onChange={(brightness) => lightsStore.setBrightness(light.id, brightness)}
          onCommit={() => lightsStore.commitBrightness(light.id)}
        />
      </div>

      <div>
        <p className="mb-1.5 text-[13px] leading-4 text-muted">
          {light.supportsColor ? "Couleur" : "Cette lampe ne change pas de couleur"}
        </p>
        <ul className="flex justify-between">
          {LIGHT_COLOR_PRESETS.map((preset) => {
            const active = light.supportsColor && light.on && sameColor(light.colorHex, preset.colorHex);
            return (
              <li key={preset.colorHex}>
                <button
                  type="button"
                  aria-label={preset.label}
                  aria-pressed={active}
                  disabled={disabled || !light.supportsColor}
                  onClick={() => lightsStore.setColor(light.id, preset.colorHex)}
                  className="group flex size-11 items-center justify-center rounded-full disabled:opacity-30"
                >
                  <span
                    style={{ backgroundColor: preset.colorHex }}
                    className={cn(
                      "size-9 rounded-full transition-transform group-active:scale-90",
                      active && "ring-2 ring-primary ring-offset-2 ring-offset-surface",
                    )}
                  />
                </button>
              </li>
            );
          })}
        </ul>
      </div>
    </section>
  );
}
