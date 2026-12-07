export const THEMES = [
  {
    id: "maison-sombre",
    label: "Maison sombre",
    description: "Cartes sombres sur fond noir, lisible de nuit.",
    themeColor: "#000000",
  },
  {
    id: "maison-claire",
    label: "Maison claire",
    description: "Cartes blanches sur fond gris clair.",
    themeColor: "#F2F2F7",
  },
] as const;

export type ThemeId = (typeof THEMES)[number]["id"];

export const DEFAULT_THEME: ThemeId = "maison-sombre";
export const THEME_STORAGE_KEY = "totem.theme";

export function isThemeId(value: unknown): value is ThemeId {
  return THEMES.some((theme) => theme.id === value);
}

// Applique le theme enregistre avant le premier rendu, pour eviter un flash du theme par defaut.
export const THEME_BOOT_SCRIPT = `try{var t=localStorage.getItem(${JSON.stringify(THEME_STORAGE_KEY)});if(${JSON.stringify(
  THEMES.map((theme) => theme.id),
)}.indexOf(t)>-1)document.documentElement.dataset.theme=t}catch(e){}`;
