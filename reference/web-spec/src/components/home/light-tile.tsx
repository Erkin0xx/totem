"use client";

import { Lightbulb, LightbulbOff } from "lucide-react";
import type { Light } from "@/lib/contracts";
import { inkFor } from "@/lib/client/color";
import { formatPercent } from "@/lib/format/number";
import { cn } from "@/components/ui/cn";

type Props = {
  light: Light;
  selected: boolean;
  showRoom: boolean;
  onToggle: () => void;
  onSelect: () => void;
};

export function lightStatus(light: Light): string {
  if (!light.reachable) return "Injoignable";
  return light.on ? formatPercent(light.brightness) : "Éteinte";
}

/** Tuile d'une lampe : l'ampoule allume ou eteint, le reste de la tuile la choisit pour la regler. */
export function LightTile({ light, selected, showRoom, onToggle, onSelect }: Props) {
  const lit = light.on && light.reachable;
  const status = lightStatus(light);
  const Icon = light.reachable ? Lightbulb : LightbulbOff;

  return (
    <div
      className={cn(
        "flex min-h-[92px] items-stretch rounded-card transition-colors",
        lit ? "bg-tile-on" : "bg-tile-off",
        selected && "ring-2 ring-primary ring-inset",
      )}
    >
      <button
        type="button"
        aria-pressed={light.on}
        aria-label={`${light.on ? "Éteindre" : "Allumer"} ${light.name}`}
        disabled={!light.reachable}
        onClick={onToggle}
        className="group flex w-[74px] shrink-0 items-center justify-center rounded-l-card pl-1"
      >
        <span
          style={lit && light.colorHex !== null ? { backgroundColor: light.colorHex } : undefined}
          className={cn(
            "flex size-11 items-center justify-center rounded-full transition-transform group-active:scale-90",
            !lit && "bg-tile-off-icon text-tile-off-text",
            lit && light.colorHex === null && "bg-primary text-primary-text",
            lit && light.colorHex !== null && (inkFor(light.colorHex) === "dark" ? "text-ink-dark" : "text-ink-light"),
          )}
        >
          <Icon aria-hidden="true" size={22} strokeWidth={2} />
        </span>
      </button>
      <button
        type="button"
        aria-pressed={selected}
        aria-label={`Régler ${light.name}, ${status}`}
        onClick={onSelect}
        className="flex min-w-0 flex-1 flex-col justify-center rounded-r-card pr-4 text-left"
      >
        <span className="w-full truncate text-[17px] leading-6 font-semibold">{light.name}</span>
        <span className={cn("w-full truncate text-sm", !light.reachable ? "text-warning" : lit ? "text-muted" : "text-tile-off-text")}>
          {showRoom && light.roomName !== null ? `${status} · ${light.roomName}` : status}
        </span>
      </button>
    </div>
  );
}
