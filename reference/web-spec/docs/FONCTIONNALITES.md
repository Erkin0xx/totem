# Fonctionnalites de Totem

Reference de verite : tout ce qui existe dans le depot. A mettre a jour dans le meme commit que le code.

## Socle

- Projet Next.js 16 (App Router, Cache Components), TypeScript strict, Tailwind v4, zod, Vitest.
- Garde d'acces par code : `src/proxy.ts`, `src/lib/auth/session.ts`, `/login`, `/api/auth/login`, `/api/auth/logout`.
  Sans `TOTEM_PASSCODE` : acces libre en developpement, 503 en production.
- Themes : variables CSS par `[data-theme]` dans `src/app/globals.css`, registre `src/lib/theme/themes.ts`
  (Maison sombre par defaut, Maison claire). Le theme enregistre est applique avant le premier rendu.
- Contrats d'API : schemas zod dans `src/lib/contracts/`, table des routes dans `docs/API.md`.
- Utilitaires serveur : `src/lib/env.ts` (variables et drapeaux), `src/lib/http.ts` (reponses JSON, validation),
  `src/lib/log.ts` (logs `[NIVEAU] contexte valeur`), `src/lib/storage/json-file.ts` (stockage local provisoire).
- PWA : `src/app/manifest.ts`, icones dans `public/icons/`, mode plein ecran iOS.
- En-tetes de securite et noindex global : `next.config.ts`. CSP en mode rapport.
- Migration Supabase preparee, non appliquee : `supabase/migrations/0001_init.sql`.

## Lumieres (Philips Hue)

- `src/lib/hue/` : OAuth2 Hue Remote, rafraichissement du jeton sous verrou, cle d'application, client CLIP v2 distant,
  conversions hex/xy/mirek, file d'attente (10 commandes/s sur les lampes, 1/s sur les groupes), cache de lecture de 2 s.
- Jeton range derriere `HueTokenStore` (fichier `.data/hue-auth.json` aujourd'hui, table `hue_auth` plus tard).
- Fournisseur de demonstration quand Hue n'est pas configure : piece Salon, quatre lampes, quatre scenes, etat modifiable en memoire.
- Routes : lumieres, extinction, scenes, statut, liaison et deconnexion (voir `docs/API.md`).
- Non verifie avec de vrais identifiants : schema d'authentification du jeton (Basic suppose, Digest possible), creation de la
  cle d'application. Les hypotheses sont isolees dans `src/lib/hue/constants.ts`.

## Donnees

- `src/lib/data/` : un depot par entite (recettes, courses, messages, modes, positions des lampes), fabrique `getRepositories()`.
  Implementation fichier active (`.data/*.json`), implementation Supabase ecrite et jamais executee.
- Regles : messages visibles selon `showFrom` et `expiresAt` ; les quatre modes existent toujours avec une valeur par defaut ;
  supprimer une recette detache ses articles de courses.

## Meteo, agenda, son

- `src/lib/weather/` : Open-Meteo (previsions et qualite de l'air), libelles francais des codes WMO, cache de 10 minutes,
  repli sur la derniere reponse connue.
- `src/lib/calendar/` : lecture d'un lien ICS (series, exceptions, journees entieres, fuseaux), cache de 5 minutes,
  evenements d'exemple tant que `CALENDAR_ICS_URL` est vide.
- `src/lib/audio/` : interface `AudioTransport`, transport de demonstration (faux Mac en memoire), flux SSE.
  Le protocole que l'agent d'AirplayPersonalBridge devra parler est dans `docs/audio-protocol.md`.

## Interface

- Accueil `/` (`src/components/home/`) : heure, pastilles meteo, air et prochain evenement, lampes de la piece, scenes,
  "Tout eteindre", lecteur avec volume, reglage de la lampe selectionnee (interrupteur, luminosite, couleur), "A suivre".
  Tient dans 1024 x 768 sans defilement.
- Reglages `/reglages` : choix du theme (garde dans le navigateur), liaison Hue, etat des services, verrouillage.
- `src/lib/client/` : client `fetch` qui valide les reponses avec les contrats, rafraichissements mis en pause quand l'onglet
  est cache, mises a jour optimistes avec retour en arriere, envoi limite pour les curseurs, son par SSE avec repli en polling.
- Une etiquette "Demo" signale toute carte dont les donnees sont un jeu d'exemple.
- Captures de reference : `docs/captures/`.
