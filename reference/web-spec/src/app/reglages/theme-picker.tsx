"use client";

import { Check, Plus } from "lucide-react";
import { useTheme } from "@/lib/client/hooks";
import { themeStore } from "@/lib/client/theme";
import { THEMES, type ThemeId } from "@/lib/theme/themes";
import { cn } from "@/components/ui/cn";

/** Apercu en miniature : les memes classes semantiques que l'accueil, rendues avec les variables du theme montre. */
function ThemePreview({ id }: { id: ThemeId }) {
  return (
    <div
      data-theme={id}
      aria-hidden="true"
      className="grid h-[132px] grid-cols-[minmax(0,1fr)_34%] gap-2 rounded-control border border-border bg-bg p-3 text-text"
    >
      <div className="flex min-w-0 flex-col gap-2">
        <div className="h-3 w-12 rounded-full bg-text" />
        <div className="grid flex-1 grid-cols-2 gap-1.5">
          <div className="flex items-center gap-1.5 rounded-lg bg-tile-on px-2">
            <span className="size-3 shrink-0 rounded-full bg-warning" />
            <span className="h-1.5 w-full rounded-full bg-muted" />
          </div>
          <div className="flex items-center gap-1.5 rounded-lg bg-tile-off px-2">
            <span className="size-3 shrink-0 rounded-full bg-tile-off-icon" />
            <span className="h-1.5 w-full rounded-full bg-tile-off-text" />
          </div>
        </div>
        <div className="flex gap-1.5">
          <div className="h-4 flex-1 rounded-md bg-surface" />
          <div className="h-4 flex-1 rounded-md bg-surface" />
          <div className="h-4 flex-1 rounded-md bg-primary" />
        </div>
      </div>
      <div className="flex flex-col justify-end gap-1.5 rounded-lg bg-surface p-2">
        <div className="flex-1 rounded-md bg-accent" />
        <div className="h-1.5 w-3/4 rounded-full bg-text" />
        <div className="h-1.5 rounded-full bg-track">
          <div className="h-full w-1/2 rounded-full bg-primary" />
        </div>
      </div>
    </div>
  );
}

export function ThemePicker() {
  const current = useTheme();

  return (
    <ul className="grid grid-cols-2 gap-3">
      {THEMES.map((theme) => {
        const selected = current === theme.id;
        return (
          <li key={theme.id}>
            <button
              type="button"
              aria-pressed={selected}
              onClick={() => themeStore.set(theme.id)}
              className={cn(
                "flex w-full flex-col gap-3 rounded-card bg-surface-2 p-3 text-left transition-transform active:scale-[0.99]",
                selected && "ring-2 ring-primary ring-inset",
              )}
            >
              <ThemePreview id={theme.id} />
              <span className="flex min-h-11 items-center justify-between gap-3 px-1">
                <span className="min-w-0">
                  <span className="block text-[17px] leading-6 font-semibold">{theme.label}</span>
                  <span className="block text-sm text-muted">{theme.description}</span>
                </span>
                <span
                  className={cn(
                    "flex size-7 shrink-0 items-center justify-center rounded-full",
                    selected ? "bg-primary text-primary-text" : "border border-border",
                  )}
                >
                  {selected ? <Check aria-hidden="true" size={16} strokeWidth={3} /> : null}
                </span>
              </span>
            </button>
          </li>
        );
      })}
      <li className="col-span-2 flex min-h-[76px] items-center gap-3 rounded-card border border-dashed border-surface-3 px-4 text-[15px] text-muted">
        <Plus aria-hidden="true" size={20} className="shrink-0" />
        D&apos;autres styles et d&apos;autres vues viendront s&apos;ajouter ici.
      </li>
    </ul>
  );
}
