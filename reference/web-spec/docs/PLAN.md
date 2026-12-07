# Plan de conception de Totem

Cadrage complet : https://claude.ai/artifact/UzBqPMWNkMP5qg4eNvpriz
Maquettes : https://claude.ai/artifact/TEg2fSCNeKbSq5Gtam7U6T (base retenue : 01 Maison claire, en theme sombre).

## 1. Resume

Totem transforme un iPad 6e generation (iPadOS 17.7, Safari 17) en tableau de bord de la maison :
lumieres Philips Hue, son d'AirplayPersonalBridge, meteo, agenda iCloud, recettes envoyees depuis Claude.
C'est une PWA privee pour un seul foyer, pas un site public : tout est en noindex, il n'y a ni SEO ni pages legales.

Profil de rendu A (Next complet). Le navigateur ne parle qu'aux routes `/api` de Totem ; ce sont elles qui
appellent Hue, Open-Meteo et le flux ICS. Raison : Safari bloque le certificat du pont Hue et les secrets
OAuth ne doivent pas sortir du serveur.

## 2. Ecrans

| Route | Role | Etat |
| --- | --- | --- |
| / | Accueil : heure, meteo, lumieres, son, scenes, a suivre | lot interface |
| /reglages | Theme, connexion Hue, etat des services | lot interface |
| /login | Code d'acces | socle |

Les themes sont des jeux de variables CSS (`src/app/globals.css`, registre `src/lib/theme/themes.ts`).
Aujourd'hui : Maison sombre (defaut) et Maison claire. D'autres styles et vues viendront dans les reglages.

## 3. Modele de donnees

Migration `supabase/migrations/0001_init.sql`, ecrite mais pas appliquee. Sept tables :
lamps, recipes, shopping_items, messages, mode_settings, parcels, hue_auth, plus `members` et `is_member()`.
RLS : tout membre du foyer lit et ecrit ; `hue_auth` n'a aucune policy (cle secrete uniquement).

## 4. Integrations

| Service | Acces | Etat |
| --- | --- | --- |
| Hue Remote API (clip v2 via api.meethue.com) | OAuth2, polling 5 a 10 s, pas d'eventstream | code pret, identifiants a fournir |
| Open-Meteo, meteo et qualite de l'air | sans cle | actif |
| Agenda iCloud | lien ICS public | code pret, lien a fournir |
| AirplayPersonalBridge | protocole commande/etat, transport Supabase Realtime prevu | transport de demo en attendant |
| Supabase | Auth, tables, Realtime | en attente du bon compte |

## 5. Lots

- Lot 0, socle (fait) : projet, Git, contrats d'API, themes, garde par code, migration, docs.
Les quatre lots suivants sont faits et fusionnes dans `dev` (2026-12-06).

- Lot hue : client Hue, OAuth, routes lumieres et scenes.
- Lot data : depots de donnees (fichiers JSON locaux, adaptateur Supabase pret), routes recettes, courses, messages, modes, lampes.
- Lot info : meteo, agenda, protocole audio et transport de demo.
- Lot interface : accueil Maison sombre, reglages, selecteur de theme.

## 6. Hypotheses a valider

1. Garde d'acces provisoire par code (`TOTEM_PASSCODE`) et cookie signe, a remplacer par Supabase Auth.
2. Sans Supabase, les donnees vivent dans `.data/` (JSON). Cela ne marche que sur une machine ou le disque est
   inscriptible : le Mac en local, pas Vercel. Tant que Supabase n'est pas branche, Totem tourne donc sur le Mac.
3. Le theme choisi est garde dans le navigateur (localStorage), pas encore synchronise entre appareils.
4. Le depot GitHub n'existe pas encore : cette session n'a pas pu le creer.
5. Les jeux de demonstration reprennent les donnees des maquettes (trois lampes allumees, "Lumiere bleue"...).
6. Hue : authentification Basic sur le point de jeton, non verifiee dans la doc officielle (derriere une connexion).
7. Le transport audio Supabase Realtime suppose une connexion permanente, donc un serveur qui tourne en continu :
   a trancher avant de viser Vercel (`docs/audio-protocol.md`, section 9).

## 7. A fournir

- Un projet Supabase sur le bon compte (region UE), puis application de la migration.
- Compte developpeur Hue : app "Remote Hue API", `HUE_CLIENT_ID`, `HUE_CLIENT_SECRET`, URL de retour.
- Lien ICS public du calendrier iCloud.
- Un depot GitHub prive `Erkin0xx/totem`.
- Cote AirplayPersonalBridge : l'agent qui parle le protocole de `docs/audio-protocol.md`.
