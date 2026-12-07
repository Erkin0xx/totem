export type TtlCache<T> = {
  get: () => Promise<T>;
  invalidate: () => void;
};

/**
 * Cache d'une lecture asynchrone. La promesse est partagee : deux lectures simultanees ne font qu'un appel.
 * Un echec n'est jamais garde.
 */
export function createTtlCache<T>(
  ttlMs: number,
  load: () => Promise<T>,
  now: () => number = Date.now,
): TtlCache<T> {
  let entry: { at: number; value: Promise<T> } | null = null;

  return {
    get() {
      if (entry && now() - entry.at < ttlMs) return entry.value;
      const current = { at: now(), value: load() };
      entry = current;
      current.value.catch(() => {
        if (entry === current) entry = null;
      });
      return current.value;
    },
    invalidate() {
      entry = null;
    },
  };
}
