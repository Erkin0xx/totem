# API interne de Totem

Toutes les routes sont sous `/api`, renvoient du JSON et exigent la session (sauf `auth/login` et `health`).
Les formes exactes sont les schemas zod de `src/lib/contracts/`. Une erreur a toujours la forme `{ "error": { "code", "message" } }`.

`source: "demo"` signifie que le service n'est pas configure et que la reponse est un jeu d'exemple. L'interface l'affiche.

| Methode | Route | Corps | Reponse | Lot |
| --- | --- | --- | --- | --- |
| POST | /api/auth/login | `{ passcode }` | `{ ok }` + cookie | socle |
| POST | /api/auth/logout | | `{ ok }` | socle |
| GET | /api/health | | `{ ok, app }` | socle |
| GET | /api/lights | | `LightsResponse` | hue |
| PATCH | /api/lights/{id} | `LightPatch` | `Light` | hue |
| POST | /api/lights/off | `LightsOffBody` | `{ ok }` | hue |
| GET | /api/scenes | | `ScenesResponse` | hue |
| POST | /api/scenes/{id}/activate | | `{ ok }` | hue |
| GET | /api/hue/status | | `HueStatus` | hue |
| GET | /api/hue/authorize | | 302 vers Hue | hue |
| GET | /api/hue/callback | `?code&state` | 302 vers /reglages | hue |
| POST | /api/hue/disconnect | | `{ ok }` | hue |
| GET | /api/weather | | `WeatherResponse` | info |
| GET | /api/calendar | `?days=7` | `CalendarResponse` | info |
| GET | /api/audio/state | | `AudioState` | info |
| POST | /api/audio/command | `AudioCommand` | `AudioCommandResponse` | info |
| GET | /api/audio/stream | | SSE, evenement `state` = `AudioState` | info |
| GET, POST | /api/recipes | `RecipeInput` | `Recipe[]`, `Recipe` | data |
| GET, DELETE | /api/recipes/{id} | | `Recipe`, `{ ok }` | data |
| GET, POST | /api/shopping | `ShoppingItemInput` | `ShoppingItem[]`, `ShoppingItem` | data |
| PATCH, DELETE | /api/shopping/{id} | `ShoppingItemPatch` | `ShoppingItem`, `{ ok }` | data |
| GET, POST | /api/messages | `MessageInput`, `?all=1` pour tout voir | `Message[]` (visibles maintenant par defaut), `Message` | data |
| DELETE | /api/messages/{id} | | `{ ok }` | data |
| GET | /api/modes | | `ModeSettings[]` | data |
| GET, PUT | /api/modes/{name} | `ModeSettingsInput` | `ModeSettings` | data |
| GET | /api/lamps | | `LampPosition[]` | data |
| PUT, DELETE | /api/lamps/{hueId} | `LampPositionInput` | `LampPosition`, `{ ok }` | data |

## Codes d'erreur

| Statut | Code | Quand |
| --- | --- | --- |
| 400 | invalid_json, invalid_body, invalid_query, invalid_params | entree refusee par le schema |
| 400 | unknown_recipe | article de courses rattache a une recette inconnue |
| 401 | unauthorized, invalid_passcode | session absente, code incorrect |
| 404 | not_found, light_not_found, scene_not_found, room_not_found, unknown_output | identifiant inconnu |
| 409 | hue_not_connected | Hue configure mais pas encore relie |
| 422 | light_unsupported | couleur demandee a une lampe blanche |
| 429 | too_many_attempts | trop d'essais de code |
| 500 | storage_error | lecture ou ecriture des donnees impossible |
| 502 | hue_unavailable, weather_unavailable, calendar_unavailable, audio_unavailable | service tiers en panne, sans donnee en cache |
| 503 | misconfigured, audio_offline | code d'acces non configure en production, Mac absent |
| 504 | audio_timeout | le Mac n'a pas repondu |

`POST /api/lights/off` exige un corps JSON, au minimum `{}`.
