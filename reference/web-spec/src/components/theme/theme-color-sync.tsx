"use client";

import { useEffect } from "react";
import { syncThemeColor } from "@/lib/client/theme";

/** Le theme est applique avant l'hydratation par le script du layout ; ici on aligne la couleur de la barre d'etat. */
export function ThemeColorSync() {
  useEffect(() => {
    syncThemeColor();
  }, []);
  return null;
}
