"use client";

import { RotateCw } from "lucide-react";
import { cn } from "./cn";

type Props = {
  message: string;
  onRetry: () => void;
  className?: string;
};

/** Message d'erreur court avec de quoi relancer le chargement. */
export function ErrorNote({ message, onRetry, className }: Props) {
  return (
    <div role="alert" className={cn("flex items-center justify-between gap-3", className)}>
      <p className="min-w-0 text-[15px] text-muted">{message}</p>
      <button
        type="button"
        onClick={onRetry}
        className="flex h-11 shrink-0 items-center gap-2 rounded-control bg-surface-2 px-4 text-[15px] font-semibold active:bg-surface-3"
      >
        <RotateCw aria-hidden="true" size={16} strokeWidth={2.25} />
        Réessayer
      </button>
    </div>
  );
}
