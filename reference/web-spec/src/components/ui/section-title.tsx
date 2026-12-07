import type { ReactNode } from "react";

export function SectionTitle({ title, children }: { title: string; children?: ReactNode }) {
  return (
    <div className="flex h-7 items-center gap-2.5">
      <h2 className="truncate text-xl font-bold tracking-tight">{title}</h2>
      {children}
    </div>
  );
}

/** Intitule en petites capitales des cartes de la colonne de droite. */
export function CardLabel({ children }: { children: ReactNode }) {
  return <h2 className="text-[13px] font-semibold uppercase tracking-wide text-muted">{children}</h2>;
}
