# Spec contrats, règles et formats (résumé de reference/web-spec)

Résumé de `src/lib/contracts/`, `src/lib/data/`, `src/lib/format/`, `src/lib/audio/`, routes `api/{recipes,shopping,messages,modes,lamps}` et leurs tests.

**Absent de la référence, à concevoir** : génération de la liste de courses depuis une recette, déduplication, fusion de quantités, changement du nombre de portions. Seule règle existante : supprimer une recette détache ses articles (`recipeId` passe à nil).

## 1. Contrats

« Text(n) » : espaces retirés au début et à la fin, puis 1 à n caractères ; la valeur stockée est la version nettoyée.

- **Recipe** : `id` UUID, `title` Text(160), `servings` 1..50, `ingredients` (0 à 100), `steps` (1 à 60), `createdAt`.
  - **Ingredient** : `name` Text(160), `quantity` (texte libre nettoyé, 60 max, nil possible, `""` accepté).
  - **Step** : `text` Text(2000), `durationSec` 1..86400 ou nil.
- **ShoppingItem** : `id`, `label` Text(160), `quantity?` (60 max), `recipeId?`, `checked` (false à la création), `createdAt`. Modification : `label`, `quantity` (nil autorisé), `checked`, au moins une clé connue sinon « Aucun changement demandé ». `recipeId` inconnu : erreur « recette inconnue ».
- **Message** : `id`, `text` Text(500), `author?` (60 max), `showFrom?`, `expiresAt?`, `createdAt`. À l'écriture, dates ISO 8601 avec fuseau obligatoire, stockées en UTC. Pas de contrôle `expiresAt > showFrom`.
- **Modes** (référence : reveil, bonne-nuit, invite, concentration ; Totem V1 : cinéma, bonne nuit, invité) : `enabled`, `settings` libre, `updatedAt`. Défaut `enabled=false`, `settings={}`. Un enregistrement remplace tout `settings`.
- **LampPosition** : `hueId` (1 à 100 caractères), `name` Text(80), `room` Text(80), `x` et `y` en mètres depuis le coin de l'entrée, 0 à 50, 2 décimales. Enregistrer crée ou remplace sans doublon.
- **Light** : voir `hue.md`.
- **Weather**, **Calendar** : voir `meteo-agenda.md`.
- **Audio** (non porté) : utile pour la démo musique : lecture en cours, volume 42, morceaux « Lumière bleue » 245 s `#3B6FD9`, « Sable et néons » 212 s, « Les toits à cinq heures » 301 s ; next et previous bouclent ; la position avance avec l'horloge. Côté client : volume envoyé au plus toutes les 250 ms, mises à jour optimistes avec retour arrière, message d'erreur 6 s.
- **Commun** : source `live` ou `demo` (badge « Démo » dans l'UI). Couleur hex `^#[0-9a-fA-F]{6}$`.

## 2. Règles

- `isMessageVisible(msg, at)` : caché si `showFrom` renseigné et pas encore atteint (borne **incluse** : visible pile à `showFrom`) ; caché si `expiresAt` renseigné et atteint (borne **exclue** : caché pile à `expiresAt`) ; comparaison d'instants ; date illisible : caché. (La référence a un doublon `isWithinWindow` qui ignore les dates illisibles : ne garder que `isMessageVisible`.)
- `normalizeMessageInput` : nil reste nil ; date avec fuseau convertie en UTC ; sans fuseau ou illisible : refus.
- `newestFirst` : `createdAt` décroissant, à égalité le dernier ajouté d'abord. `oldestFirst` : croissant, ordre d'ajout conservé. Aucune ne modifie l'entrée. `byHueId` : tri croissant.
- Ordres : recettes et messages du plus récent au plus ancien, courses dans l'ordre d'ajout, lampes par `hueId`.
- Messages listés : seulement les visibles à l'instant présent (filtre dans l'app).
- Élément absent : lecture ou modification renvoie nil, suppression renvoie false. Id non UUID : nil ou false sans requête.

## 3. Lignes Supabase

| Table | Colonnes |
| --- | --- |
| `recipes` | `id` uuid, `title`, `servings` int > 0, `ingredients` jsonb `[{name, quantity}]`, `steps` jsonb `[{text, durationSec}]` (camelCase **dans** le JSON), `created_at` |
| `shopping_items` | `id`, `label`, `quantity?`, `recipe_id?` (FK `on delete set null`), `checked` (défaut false), `created_at` |
| `messages` | `id`, `text`, `author?`, `show_from?`, `expires_at?`, `created_at` |

- Dates Postgres du type `…21:00:00.123456+00:00` : décodeur `Date` qui accepte 0 à 6 chiffres de fraction et un décalage `+00:00`.
- Une ligne jsonb invalide faisait échouer toute la liste : en Swift, ignorer la ligne et la journaliser.
- `numeric` peut arriver en nombre ou en chaîne (`"12.50"` → 12.5).
- Insertion d'article `{label, quantity, recipe_id}` ; modification : seulement les clés renseignées, `quantity: null` envoyé explicitement.
- Erreur Postgres `23503` ou `recipe_id` non UUID : « recette inconnue ».
- `id` et `created_at` posés par la base.

## 4. Formatage FR (fuseau injecté)

- `formatLongDate` : « Dimanche 6 décembre », « Vendredi 1er janvier ».
- `formatClock` : 24 h, heure sans zéro : « 21:42 », « 9:05 », « 0:00 ».
- `daysFromNow` : écart en jours civils dans le fuseau, pas par tranches de 24 h.
- `formatRelativeDay` : « Aujourd'hui », « Demain », « Hier », sinon « Mardi 8 » ; court : « Mar. 8 ».
- `formatEventTime` : « Journée » ou heure de début. `formatEventWhen` : « En ce moment » si en cours (hors journée), sinon « Demain 9:30 » ; journée : jour seul (« Jeu. 10 »).
- `isUpcoming` : fin après maintenant. `isOngoing` : début ≤ maintenant < fin.
- `formatTrackTime` : « m:ss », « h:mm:ss » au-delà d'une heure, secondes tronquées ; négatif ou NaN : « 0:00 ». `progressRatio` : position / durée bornée [0, 1], 0 si durée nil ou ≤ 0.
- `formatTemperature` : « 9° », jamais « -0° ». `formatPercent` : « 70 % » avec U+00A0.
- **Piège** : l'arrondi JS va vers +∞ à mi-chemin (-2.5 → -2), `rounded()` Swift donne -3. Utiliser `(x + 0.5).rounded(.down)`.

## 5. Messages d'erreur FR (accents rétablis)

« Données invalides », « Recette liée introuvable », « Recette introuvable », « Article introuvable », « Message introuvable », « Stockage indisponible », « Aucun changement demandé », « Connexion impossible. », « Le service met trop de temps à répondre. » (10 s), « Réponse inattendue. », « Une erreur est survenue. », « Session expirée. », « Trop de demandes, réessaie dans un instant. ».

## 6. Tests à reproduire

**Règles** (now = 2026-12-06T12:00:00.000Z)
- Message sans dates : visible. `showFrom` 12:00:00.001Z caché, 12:00:00.000Z visible, la veille visible. `expiresAt` 12:00:00.001Z visible, 12:00:00.000Z caché, 1er décembre caché.
- `showFrom 13:30+02:00` et `expiresAt 13:00+00:30` : visible. Fenêtre 08:00 à 09:00Z : caché. Dates « demain », « bientot » : caché.
- Normalisation : nil inchangé ; `2026-12-07T08:00:00+01:00` → `07:00:00Z` ; refus pour « demain », `2026-12-07T08:00:00`, `2026-12-07`.
- Tris (a = 1er, b = c = 2, d = 3 décembre) : `newestFirst([a,b,c,d])` et `([d,b,a,c])` → d,c,b,a ; `oldestFirst([d,b,c,a])` → a,b,c,d ; `oldestFirst([c,b])` → c,b ; entrée non modifiée ; `byHueId(c,a,b)` → a,b,c.

**Lignes Supabase**
- `…21:00:00.123456+00:00` → 21:00:00.123Z ; `…22:00:00+01:00` → 21:00:00Z.
- Recette Gratin (4 portions, Pommes de terre 1 kg, « Cuire au four » 3600 s) décodée. Refus si une étape a la clé `texte`, ou si `ingredients` vaut `"farine"`.
- Article : `created_at …22:00+01:00` → 21:00Z ; `recipe_id` null → nil. Message : `show_from 2026-12-07T08:00+01:00` → 07:00Z.
- Lampe : `"12.50"` et `"0.00"` → 12.5 et 0.
- Charges utiles : insertion sans id ni date ; article en snake_case ; modification partielle (`{checked}` seul, `{quantity: null}` garde la clé, clé absente non envoyée).
- Aller-retour ligne → modèle → ligne identique ; clés encodées = colonnes de la migration.

**Formats** (Paris, now = 2026-12-06T21:42+01:00)
- « Dimanche 6 décembre » ; 1er janvier 2027 → « Vendredi 1er janvier ».
- « 21:42 », « 9:05 », « 0:00 ».
- `daysFromNow` : `2026-12-07T00:10+01:00` → 1 ; `2026-12-06T23:59+01:00` → 0 ; même instant `2026-12-07T00:10+01:00` mais fuseau UTC (now = 20:42Z le 6, cible = 23:10Z le 6) → 0.
- Jour relatif : maintenant → « Aujourd'hui » ; 7 déc. 9:30 → « Demain » ; 8 déc. → « Mardi 8 », court « Mar. 8 ».
- Réunion le 7 de 9:30 à 10:30 : « 9:30 » et « Demain 9:30 » ; anniversaire le 10 en journée : « Journée » et « Jeu. 10 » ; film 21:00 à 23:00 : « En ce moment », en cours ; la réunion n'est pas en cours.
- `isUpcoming` : faux pour un événement fini à 11:00, vrai pour le film.
- Pistes : 134 → « 2:14 », 245.9 → « 4:05 », 3725 → « 1:02:05 », -3 et NaN → « 0:00 ». Progression (134, 245) ≈ 0.547 ; (300, 245) → 1 ; durée nil ou 0 → 0.
- Températures : 9.2 → « 9° », -0.4 → « 0° », -2.5 → « -2° ». Pourcentage 69.6 → « 70 % ».

**Dépôts**
- Supprimer une recette met `recipeId` à nil sur ses articles ; recette inconnue : false, rien touché.
- Courses dans l'ordre d'ajout, non cochées à la création ; article lié à une recette inconnue : erreur, rien créé.
- La modification ne change que les champs demandés.
- Lampes : enregistrement sans doublon, liste triée ; suppression d'une inconnue : false.
- Validation : titre nettoyé ; étapes vides refusées ; libellé « ␣␣␣ » refusé ; message vide refusé ; lampe x = -1 refusée ; `hueId` de 101 caractères refusé.

## Ne s'applique plus

Code d'accès, cookies, middleware, routes HTTP, dépôts en fichiers JSON du serveur, clé secrète Supabase côté serveur (l'iPad ne l'embarque jamais), jeton Hue OAuth, transport audio (SSE, agent Mac, Realtime), PWA.
