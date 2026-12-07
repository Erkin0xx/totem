export type Schedule = <T>(task: () => Promise<T>) => Promise<T>;

type Clock = { now: () => number; sleep: (ms: number) => Promise<void> };

const realClock: Clock = {
  now: () => Date.now(),
  sleep: (ms) => new Promise((resolve) => setTimeout(resolve, ms)),
};

/**
 * File d'attente qui espace les departs d'au moins `minIntervalMs`, dans l'ordre d'arrivee.
 * Seul le depart est espace : une commande lente ne retient pas les suivantes.
 */
export function createRateLimiter(minIntervalMs: number, clock: Clock = realClock): Schedule {
  let lastStart = Number.NEGATIVE_INFINITY;
  let tail: Promise<void> = Promise.resolve();

  return function schedule<T>(task: () => Promise<T>): Promise<T> {
    const slot = tail.then(async () => {
      const wait = lastStart + minIntervalMs - clock.now();
      if (wait > 0) await clock.sleep(wait);
      lastStart = clock.now();
    });
    tail = slot;
    return slot.then(task);
  };
}
