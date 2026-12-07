import { cn } from "./cn";

export function Skeleton({ className }: { className?: string }) {
  return <div aria-hidden="true" className={cn("rounded-control bg-surface-2 motion-safe:animate-pulse", className)} />;
}
