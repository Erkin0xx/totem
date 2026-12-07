const MINUTE = 60_000;

const listeners = new Set<() => void>();
let timer: ReturnType<typeof setTimeout> | null = null;

function currentMinute(): number {
  return Math.floor(Date.now() / MINUTE) * MINUTE;
}

function notify() {
  for (const listener of [...listeners]) listener();
}

function arm() {
  if (timer !== null) clearTimeout(timer);
  timer = setTimeout(() => {
    notify();
    arm();
  }, MINUTE - (Date.now() % MINUTE) + 50);
}

function onVisible() {
  if (document.visibilityState === "visible") {
    notify();
    arm();
  }
}

/** Horloge a la minute : previent ses abonnes a chaque changement de minute et au retour de l'onglet. */
export const minuteClock = {
  subscribe(listener: () => void): () => void {
    listeners.add(listener);
    if (listeners.size === 1) {
      arm();
      document.addEventListener("visibilitychange", onVisible);
    }
    return () => {
      listeners.delete(listener);
      if (listeners.size === 0) {
        if (timer !== null) clearTimeout(timer);
        timer = null;
        document.removeEventListener("visibilitychange", onVisible);
      }
    };
  },
  getSnapshot: currentMinute,
  /** Cote serveur l'heure n'est pas connue : le rendu attend le navigateur. */
  getServerSnapshot: (): number | null => null,
};
