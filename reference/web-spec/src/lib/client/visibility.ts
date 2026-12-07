export type VisibilityEnv = {
  isHidden(): boolean;
  onChange(listener: () => void): () => void;
};

/** Visibilite de l'onglet : les rafraichissements se mettent en pause quand Totem n'est pas a l'ecran. */
export const browserVisibility: VisibilityEnv = {
  isHidden: () => typeof document !== "undefined" && document.visibilityState === "hidden",
  onChange(listener) {
    if (typeof document === "undefined") return () => {};
    document.addEventListener("visibilitychange", listener);
    return () => document.removeEventListener("visibilitychange", listener);
  },
};
