import "server-only";
import { mkdir, readFile, rename, writeFile } from "node:fs/promises";
import path from "node:path";

// Stockage local provisoire, utilise tant que Supabase n'est pas branche.
// Ne fonctionne que la ou le disque est inscriptible (Mac, serveur Node), pas sur Vercel.
const DATA_DIR = process.env.TOTEM_DATA_DIR ?? path.join(process.cwd(), ".data");

const queues = new Map<string, Promise<unknown>>();

function fileFor(name: string): string {
  if (!/^[a-z0-9-]+$/.test(name)) throw new Error(`Nom de fichier de donnees invalide : ${name}`);
  return path.join(DATA_DIR, `${name}.json`);
}

export async function readJson<T>(name: string, fallback: T): Promise<T> {
  try {
    return JSON.parse(await readFile(fileFor(name), "utf8")) as T;
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code === "ENOENT") return fallback;
    throw error;
  }
}

export async function writeJson<T>(name: string, value: T): Promise<void> {
  const target = fileFor(name);
  await mkdir(DATA_DIR, { recursive: true });
  const temporary = `${target}.${process.pid}.tmp`;
  await writeFile(temporary, JSON.stringify(value, null, 2), "utf8");
  await rename(temporary, target);
}

/** Lecture, modification, ecriture en serie par fichier : deux requetes ne s'ecrasent pas. */
export function updateJson<T>(name: string, fallback: T, mutate: (current: T) => T | Promise<T>): Promise<T> {
  const previous = queues.get(name) ?? Promise.resolve();
  const next = previous
    .catch(() => undefined)
    .then(async () => {
      const updated = await mutate(await readJson(name, fallback));
      await writeJson(name, updated);
      return updated;
    });
  queues.set(name, next);
  return next;
}
