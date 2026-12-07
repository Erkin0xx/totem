"use client";

import { useSearchParams } from "next/navigation";
import { Check } from "lucide-react";

/** Message de retour apres le passage par l'autorisation Hue (?hue=ok ou ?hue=erreur). */
export function HueFeedback() {
  const result = useSearchParams().get("hue");
  if (result === "ok") {
    return (
      <p role="status" className="mt-2 flex items-center gap-2 text-[15px] font-semibold">
        <Check aria-hidden="true" size={18} strokeWidth={3} className="shrink-0 text-positive" />
        C&apos;est fait, Hue est relié.
      </p>
    );
  }
  if (result === "erreur") {
    return (
      <p role="alert" className="mt-2 text-[15px] font-semibold text-danger">
        La liaison avec Hue a échoué. Réessaie dans un instant.
      </p>
    );
  }
  return null;
}
