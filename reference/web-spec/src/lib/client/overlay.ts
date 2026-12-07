/**
 * Modifications optimistes en attente de confirmation, par cle (une lampe, le lecteur audio).
 * Chaque modification recoit un numero : seule la reponse de la plus recente a le droit de la lever,
 * ce qui evite qu'une reponse en retard ne remette l'interface dans un etat perime.
 */
export type Overlay<P extends object> = {
  apply(key: string, patch: Partial<P>): number;
  get(key: string): Partial<P> | undefined;
  latest(key: string): number | undefined;
  settle(key: string, seq: number): boolean;
  readonly size: number;
};

export function createOverlay<P extends object>(): Overlay<P> {
  const entries = new Map<string, { patch: Partial<P>; seq: number }>();
  let counter = 0;

  return {
    apply(key, patch) {
      counter += 1;
      entries.set(key, { patch: { ...entries.get(key)?.patch, ...patch }, seq: counter });
      return counter;
    },
    get: (key) => entries.get(key)?.patch,
    latest: (key) => entries.get(key)?.seq,
    settle(key, seq) {
      if (entries.get(key)?.seq !== seq) return false;
      entries.delete(key);
      return true;
    },
    get size() {
      return entries.size;
    },
  };
}
