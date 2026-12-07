import { apiError } from "@/lib/http";
import { log } from "@/lib/log";
import { isHueNotConnected, isHueNotFound, isHueUnsupported } from "./errors";

const NOT_FOUND_MESSAGES = {
  light: "Lampe introuvable",
  scene: "Scene introuvable",
  room: "Piece introuvable",
} as const;

/** Traduit une erreur du domaine Hue en reponse d'API. Le detail technique reste dans les logs. */
export function hueErrorResponse(context: string, error: unknown): Response {
  if (isHueNotConnected(error)) {
    return apiError(409, "hue_not_connected", "Hue n'est pas encore relie");
  }
  if (isHueNotFound(error)) {
    return apiError(404, `${error.resource}_not_found`, NOT_FOUND_MESSAGES[error.resource]);
  }
  if (isHueUnsupported(error)) {
    return apiError(422, "light_unsupported", error.message);
  }
  log.error(context, error);
  return apiError(502, "hue_unavailable", "Hue est indisponible pour le moment");
}
