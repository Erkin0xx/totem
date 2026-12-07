/** "2:14", "1:02:03". Les valeurs invalides donnent "0:00". */
export function formatTrackTime(seconds: number): string {
  const total = Number.isFinite(seconds) && seconds > 0 ? Math.floor(seconds) : 0;
  const hours = Math.floor(total / 3600);
  const minutes = Math.floor((total % 3600) / 60);
  const rest = String(total % 60).padStart(2, "0");
  if (hours > 0) return `${hours}:${String(minutes).padStart(2, "0")}:${rest}`;
  return `${minutes}:${rest}`;
}

/** Part ecoulee d'un morceau, entre 0 et 1. */
export function progressRatio(positionSec: number, durationSec: number | null): number {
  if (durationSec === null || !(durationSec > 0) || !Number.isFinite(positionSec)) return 0;
  return Math.min(1, Math.max(0, positionSec / durationSec));
}
