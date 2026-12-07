const listeners = new Set<() => void>();
let selectedLightId: string | null = null;

/** Lampe choisie sur l'accueil, partagee entre la grille des lampes et la carte de reglage. */
export const lightSelection = {
  subscribe(listener: () => void): () => void {
    listeners.add(listener);
    return () => listeners.delete(listener);
  },
  getSnapshot: (): string | null => selectedLightId,
  getServerSnapshot: (): string | null => null,
  select(id: string) {
    if (selectedLightId === id) return;
    selectedLightId = id;
    for (const listener of [...listeners]) listener();
  },
};

/** La lampe choisie si elle existe encore, sinon la premiere allumee, sinon la premiere. */
export function resolveSelectedLight<L extends { id: string; on: boolean }>(lights: readonly L[], selectedId: string | null): L | null {
  return lights.find((light) => light.id === selectedId) ?? lights.find((light) => light.on) ?? lights[0] ?? null;
}
