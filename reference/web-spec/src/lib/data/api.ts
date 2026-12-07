import "server-only";
import { z } from "zod";
import { apiError } from "@/lib/http";
import { log } from "@/lib/log";
import { getRepositories, type Repositories } from "./index";

export const IdParamSchema = z.guid();
export const HueIdParamSchema = z.string().trim().min(1).max(100);

export function notFound(message: string): Response {
  return apiError(404, "not_found", message);
}

/** Execute un acces aux depots. Toute erreur de stockage devient un 500 generique, le detail va dans les logs. */
export async function withRepositories(
  context: string,
  run: (repositories: Repositories) => Promise<Response>,
): Promise<Response> {
  try {
    return await run(getRepositories());
  } catch (error) {
    log.error(context, error);
    return apiError(500, "storage_error", "Stockage indisponible");
  }
}
