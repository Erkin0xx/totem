import { cn } from "./cn";

/** Signale qu'une carte affiche un jeu d'exemple et non l'etat reel de la maison. */
export function DemoBadge({ className }: { className?: string }) {
  return (
    <span
      title="Service non configuré : données d'exemple"
      className={cn(
        "inline-flex h-5 shrink-0 items-center rounded-full border border-warning/50 px-2 text-[11px] font-semibold uppercase tracking-wide text-warning",
        className,
      )}
    >
      Démo
    </span>
  );
}
