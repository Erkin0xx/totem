import Link from "next/link";
import { Settings } from "lucide-react";

export function SettingsLink() {
  return (
    <Link
      href="/reglages"
      aria-label="Réglages"
      className="flex size-11 shrink-0 items-center justify-center self-end rounded-full bg-surface text-muted active:bg-surface-2"
    >
      <Settings aria-hidden="true" size={20} strokeWidth={2} />
    </Link>
  );
}
