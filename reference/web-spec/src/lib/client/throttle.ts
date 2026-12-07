export type Throttle<A> = {
  /** Envoie tout de suite si l'intervalle est ecoule, sinon retient la derniere valeur pour l'envoi suivant. */
  call(arg: A): void;
  /** Envoie sans attendre la valeur retenue, s'il y en a une. */
  flush(): void;
  cancel(): void;
};

/**
 * Limite les appels a un par intervalle, sans jamais perdre la derniere valeur :
 * un curseur envoie donc quelques requetes pendant le geste, puis la valeur finale.
 */
export function createThrottle<A>(send: (arg: A) => void, intervalMs: number): Throttle<A> {
  let lastSentAt = Number.NEGATIVE_INFINITY;
  let timer: ReturnType<typeof setTimeout> | null = null;
  let pending: { arg: A } | null = null;

  function fire(arg: A) {
    lastSentAt = Date.now();
    send(arg);
  }

  function flush() {
    if (timer !== null) {
      clearTimeout(timer);
      timer = null;
    }
    if (pending !== null) {
      const { arg } = pending;
      pending = null;
      fire(arg);
    }
  }

  return {
    call(arg) {
      const elapsed = Date.now() - lastSentAt;
      if (timer === null && elapsed >= intervalMs) {
        fire(arg);
        return;
      }
      pending = { arg };
      if (timer === null) timer = setTimeout(flush, Math.max(0, intervalMs - elapsed));
    },
    flush,
    cancel() {
      if (timer !== null) clearTimeout(timer);
      timer = null;
      pending = null;
    },
  };
}
