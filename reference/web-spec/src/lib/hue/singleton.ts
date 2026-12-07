// En developpement, Next peut charger un meme module plusieurs fois (une instance par route, rechargement a chaud).
// L'etat qui doit rester unique dans le processus (verrou de rafraichissement, caches, etat de demo) passe par ici.

const registry = globalThis as typeof globalThis & { __totemHue?: Map<string, unknown> };

export function singleton<T>(key: string, create: () => T): T {
  const store = (registry.__totemHue ??= new Map<string, unknown>());
  if (!store.has(key)) store.set(key, create());
  return store.get(key) as T;
}
