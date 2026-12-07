// Les erreurs se reconnaissent a leur champ `hueKind`, pas avec `instanceof` : en developpement, Next peut
// charger ce module une fois par route, et une erreur creee par un service partage vient alors d'une autre copie.

export type HueErrorKind = "unavailable" | "not_connected" | "not_found" | "unsupported";
export type HueResourceKind = "light" | "scene" | "room";

export class HueError extends Error {
  readonly hueKind: HueErrorKind = "unavailable";

  constructor(
    message: string,
    readonly status?: number,
  ) {
    super(message);
    this.name = "HueError";
  }
}

/** Hue est configure mais aucun jeton valide n'est enregistre : l'utilisateur doit relier son compte. */
export class HueNotConnectedError extends HueError {
  override readonly hueKind = "not_connected";

  constructor() {
    super("Hue n'est pas relie");
    this.name = "HueNotConnectedError";
  }
}

export class HueNotFoundError extends HueError {
  override readonly hueKind = "not_found";

  constructor(
    readonly resource: HueResourceKind,
    id: string,
  ) {
    super(`Ressource Hue introuvable : ${resource} ${id}`);
    this.name = "HueNotFoundError";
  }
}

/** La lampe ne sait pas faire ce qui est demande (couleur sur une lampe blanche, par exemple). */
export class HueUnsupportedError extends HueError {
  override readonly hueKind = "unsupported";

  constructor(message: string) {
    super(message);
    this.name = "HueUnsupportedError";
  }
}

function kindOf(error: unknown): unknown {
  return typeof error === "object" && error !== null && "hueKind" in error
    ? error.hueKind
    : undefined;
}

export function isHueNotConnected(error: unknown): error is HueNotConnectedError {
  return kindOf(error) === "not_connected";
}

export function isHueNotFound(error: unknown): error is HueNotFoundError {
  return kindOf(error) === "not_found";
}

export function isHueUnsupported(error: unknown): error is HueUnsupportedError {
  return kindOf(error) === "unsupported";
}
