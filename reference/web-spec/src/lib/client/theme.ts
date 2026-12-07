import { DEFAULT_THEME, THEMES, THEME_STORAGE_KEY, isThemeId, type ThemeId } from "@/lib/theme/themes";

const listeners = new Set<() => void>();

function readTheme(): ThemeId {
  const current = document.documentElement.dataset.theme;
  return isThemeId(current) ? current : DEFAULT_THEME;
}

/** Aligne la balise theme-color (barre d'etat de l'iPad) sur le theme affiche. */
export function syncThemeColor(): void {
  const theme = THEMES.find((entry) => entry.id === readTheme());
  if (theme === undefined) return;
  let meta = document.querySelector<HTMLMetaElement>('meta[name="theme-color"]');
  if (meta === null) {
    meta = document.createElement("meta");
    meta.name = "theme-color";
    document.head.appendChild(meta);
  }
  meta.content = theme.themeColor;
}

export const themeStore = {
  subscribe(listener: () => void): () => void {
    listeners.add(listener);
    return () => listeners.delete(listener);
  },
  getSnapshot: readTheme,
  getServerSnapshot: (): ThemeId | null => null,
  set(id: ThemeId) {
    document.documentElement.dataset.theme = id;
    try {
      window.localStorage.setItem(THEME_STORAGE_KEY, id);
    } catch {
      // Stockage indisponible (navigation privee) : le theme reste applique pour cette session.
    }
    syncThemeColor();
    for (const listener of [...listeners]) listener();
  },
};
