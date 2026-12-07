import "server-only";
import { features } from "@/lib/env";
import { createFileRepositories } from "./file";
import { createSupabaseRepositories } from "./supabase";
import type { Repositories } from "./types";

export type { Repositories } from "./types";
export { UnknownRecipeError } from "./types";

let repositories: Repositories | undefined;

/** Seul point d'entree des routes : Supabase des que ses variables sont renseignees, fichiers JSON sinon. */
export function getRepositories(): Repositories {
  repositories ??= features.supabaseConfigured
    ? createSupabaseRepositories()
    : createFileRepositories();
  return repositories;
}
