"use client";

import { useNow } from "@/lib/client/hooks";
import { formatClock, formatLongDate } from "@/lib/format/date";

/** Date et heure. Rendues dans le navigateur seulement : le serveur ne connait pas l'heure de l'iPad. */
export function Clock() {
  const now = useNow();
  const date = now === null ? null : new Date(now);

  return (
    <div className="shrink-0">
      <p className="h-[22px] text-[15px] font-semibold text-muted">{date === null ? null : formatLongDate(date)}</p>
      <h1 className="mt-0.5 text-[64px] leading-none font-bold tracking-[-2px] tabular-nums">
        {date === null ? (
          <span aria-hidden="true" className="text-surface-3">
            --:--
          </span>
        ) : (
          <time dateTime={date.toISOString()}>{formatClock(date)}</time>
        )}
      </h1>
    </div>
  );
}
