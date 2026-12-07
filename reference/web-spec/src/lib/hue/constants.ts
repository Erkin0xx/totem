// Points d'acces de la Remote API Hue. La documentation officielle (developers.meethue.com) est derriere
// une connexion : chaque valeur ci-dessous est isolee ici pour etre corrigee en un seul endroit.

export const HUE_API_ORIGIN = "https://api.meethue.com";

export const HUE_AUTHORIZE_URL = `${HUE_API_ORIGIN}/v2/oauth2/authorize`;
export const HUE_TOKEN_URL = `${HUE_API_ORIGIN}/v2/oauth2/token`;

/** Authentification du client sur le point d'acces de jeton : en-tete Basic client_id:client_secret. */
export const HUE_TOKEN_AUTH_SCHEME = "Basic";

/** Appui distant sur le bouton du pont, puis creation de la cle d'application (API v1 routee). */
export const HUE_LINK_BUTTON_URL = `${HUE_API_ORIGIN}/route/api/0/config`;
export const HUE_CREATE_KEY_URL = `${HUE_API_ORIGIN}/route/api`;
export const HUE_DEVICE_TYPE = "totem#ipad";

export const HUE_CLIP_BASE_URL = `${HUE_API_ORIGIN}/route/clip/v2`;
export const HUE_APPLICATION_KEY_HEADER = "hue-application-key";

/** Duree de vie supposee du jeton d'acces quand la reponse ne donne pas `expires_in`. */
export const HUE_DEFAULT_ACCESS_TTL_SEC = 60 * 60;

export const HUE_REFRESH_MARGIN_MS = 5 * 60 * 1000;
export const HUE_REQUEST_TIMEOUT_MS = 10_000;

/** Limites conseillees par Hue : environ 10 commandes/s sur /light, 1/s sur /grouped_light. */
export const HUE_LIGHT_COMMAND_INTERVAL_MS = 100;
export const HUE_GROUP_COMMAND_INTERVAL_MS = 1000;

export const HUE_LIGHTS_CACHE_MS = 2000;
/** Pieces, appareils et scenes changent rarement : relus moins souvent pour menager le cloud Hue. */
export const HUE_TOPOLOGY_CACHE_MS = 60_000;

export const MIREK_MIN = 153;
export const MIREK_MAX = 500;
