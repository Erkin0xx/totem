# Totem, cahier des charges

Version du 7 décembre 2026. Source de vérité fonctionnelle : ce fichier. Le cadrage complet (comparatifs, sources, 66 usages) est dans `docs/cadrage.md`. Le projet Next.js de `reference/web-spec/` sert de spécification de comportement, pas de code à porter ligne à ligne.

## 1. Objectif

Totem transforme un vieil iPad fixé au mur de l'appartement (Toulouse) en tableau de bord et télécommande de la maison : lumières Philips Hue, son, météo, agenda, recettes envoyées par Claude, présence, énergie. L'app tourne seule sur l'iPad, sans serveur à soi. Le Mac ne sert qu'à compiler l'app et de récepteur AirPlay relié à l'enceinte Geneva.

Un seul utilisateur (Erki). Interface en français.

## 2. Contraintes non négociables

| Sujet | Contrainte |
| --- | --- |
| Appareil | iPad 6e génération (A1893, puce A10, 2 Go de RAM), écran 9,7 pouces 2048 x 1536, bloqué à iPadOS 17.7.11 |
| Cible | Deployment target iPadOS 17.0, iPad uniquement, paysage uniquement |
| Langage | Swift 5.10 ou plus, SwiftUI, framework Observation (`@Observable`), Swift Concurrency |
| Serveur | Aucun. L'app appelle directement chaque service |
| Signature | Compte développeur gratuit et SideStore au départ, compte payant possible plus tard. Donc : pas de notifications push APNs, pas de MusicKit (catalogue), pas de WeatherKit, pas d'App Groups exotiques. HealthKit et HomeKit sont à confirmer au premier build (V2, pas en V1) |
| Mode borne | L'app tourne en permanence au premier plan, en Accès guidé, branchée. Elle ne doit jamais dépendre d'un travail en arrière-plan |
| Performances | A10 et 2 Go : pas d'animation lourde en continu, pas de blur plein écran animé, listes paresseuses, images dimensionnées |
| Dépendances | Le moins possible. Autorisé : `supabase-swift`. Tout le reste en frameworks Apple. Toute autre dépendance se justifie par écrit dans `docs/decisions/` |
| Secrets | Dans le trousseau de l'iPad uniquement. Rien dans le dépôt. Saisis dans l'écran Réglages |

## 3. Architecture

```
Totem (app SwiftUI, iPad)
├── Pont Hue (réseau local, CLIP v2 + flux d'événements)
├── Open-Meteo (prévisions, quart d'heure, qualité de l'air)
├── Calendrier de l'iPad (EventKit, lecture et écriture, iCloud)
├── Contacts de l'iPad (anniversaires)
├── App Musique (MediaPlayer) ──AirPlay──> Mac (récepteur) ──> Geneva
│                               └──AirPlay──> HomePod, Apple TV
├── Supabase (recettes, messages, courses, commandes de Claude, présence, journal)
├── Conso API (Linky, veille)
├── API jours fériés (calendrier.api.gouv.fr)
└── ntfy (notifications vers l'iPhone)
```

Organisation du code, à affiner dans le plan :

- `App/` : point d'entrée, injection des services, cycle de vie (premier plan, retour de veille).
- `Core/` : modèles, erreurs, journalisation, horloge injectable, règles métier pures (testables sans réseau).
- `Services/` : un service par source (Hue, Musique, Météo, Agenda, Contacts, Supabase, Énergie, Notifications, Présence, Alimentation, Jours fériés). Chaque service expose un protocole et une implémentation de démonstration (données factices) pour le simulateur et pour travailler sans matériel.
- `Automations/` : moteur des automatisations horaires (lumière du matin, poubelles, luminosité, batterie, écran en absence).
- `Features/` : un dossier par page ou écran (Accueil, Plan, Musique, Recettes, Météo, Veille, BonneNuit, Invité, Réglages, Cuisine).
- `DesignSystem/` : thèmes, jetons de couleur, typographie, composants partagés.
- `Tests/` : tests unitaires des règles et des mappings.

Le projet Xcode est généré par XcodeGen (`project.yml` versionné, `.xcodeproj` ignoré), pour garder un fichier de projet lisible et sans conflit.

Chaque service a un mode démo activable dans les Réglages. Le simulateur démarre en démo par défaut : pas de pont Hue ni de Musique dans le simulateur.

## 4. Navigation

Six pages côte à côte, balayage horizontal façon CarPlay, l'accueil en premier, indicateur de page discret. Les écrans dédiés s'ouvrent par-dessus en plein écran et ramènent à la page d'origine.

| Page | Contenu | Version |
| --- | --- | --- |
| 1. Accueil | Heure, volume général, météo et pluie dans l'heure, pièces à allumer ou éteindre, musique en cours, agenda du jour (le sien et celui de sa copine), anniversaires proches, bac à sortir, consommation de la veille | V1 |
| 2. Plan | Plan de l'appartement avec chaque lampe à sa place. Toucher : allume ou éteint. Appui long : réglage (luminosité, couleur). Mode édition « Placer les lampes » (positions en mètres) | V1 |
| 3. Musique | Volume, bouton AirPlay, pastille « Geneva prête », titre et pochette en cours, lecture, pause, piste suivante et précédente, playlists en affiches, mode cinéma | V1 |
| 4. Recettes | Recettes envoyées par Claude, liste de courses ; une recette ouvre le mode cuisine | V1 |
| 5. Météo | Heure par heure, 7 jours, pluie dans l'heure, qualité de l'air et pollens, lever et coucher du soleil | V1 |
| 6. Sport | F1 et rugby | V2, ne pas construire |

Toujours visibles sur chaque page : un engrenage (Réglages) et l'accès au profil (bouton QR code du Wi-Fi).

Écrans dédiés en V1 : Veille, Bonne nuit, Invité, Mode cuisine, Réglages, QR code du Wi-Fi.

## 5. Fonctionnalités V1

Chaque bloc donne le comportement attendu et les critères d'acceptation. Les comportements déjà décrits dans `reference/web-spec` (contrats `src/lib/contracts`, règles `src/lib/data/rules.ts`, mapping Hue `src/lib/hue/mapping.ts` et `color.ts`, météo `src/lib/weather`, agenda `src/lib/calendar`) font foi pour les détails non précisés ici.

### 5.1 Lumières Hue (local)

- Découverte du pont par Bonjour (`_hue._tcp`) ou saisie manuelle de l'IP. Déclarer `NSLocalNetworkUsageDescription` et `NSBonjourServices`.
- Appairage : l'utilisateur appuie sur le bouton du pont, l'app appelle `POST https://<ip>/api` avec `{"devicetype":"totem#ipad","generateclientkey":true}` jusqu'à 30 s, garde la clé (`username`) dans le trousseau.
- Toutes les requêtes CLIP v2 : `https://<ip>/clip/v2/resource/...` avec l'en-tête `hue-application-key`. Certificat auto-signé accepté seulement s'il correspond à l'empreinte enregistrée lors de l'appairage (épinglage, via `URLSessionDelegate`).
- Ressources utilisées : `light`, `room`, `zone`, `grouped_light`, `scene`, `device`, `bridge_home`.
- Flux d'événements : `GET https://<ip>/eventstream/clip/v2` (`Accept: text/event-stream`), reconnexion avec backoff, relance au retour au premier plan. L'état affiché suit le flux, sans relecture périodique sauf au démarrage et après reconnexion.
- Cadence : file d'attente qui limite à 10 commandes/s sur les lampes et 1/s par `grouped_light`, avec fusion des commandes successives d'un même curseur.
- Effets : bougie, feu, scintillement et effets temporisés (`timed_effects` sunrise et sunset) seulement si la lampe les annonce.
- Critères : allumer une pièce depuis l'accueil se voit en moins de 500 ms ; un changement fait dans l'app Hue apparaît dans Totem sans action ; pont injoignable : bandeau clair, pas de plantage, nouvelle tentative automatique.

### 5.2 Son

- Volume : `MPVolumeView` intégré dans un composant au style de Totem. Les boutons + et - qui déplacent le curseur passent par le slider interne de `MPVolumeView` ; isoler ce contournement dans un seul fichier commenté.
- Sortie : `AVRoutePickerView` habillé au style de Totem. L'app ne choisit pas la sortie elle-même (iOS l'interdit).
- Pastille « Geneva prête » : navigation Bonjour sur `_airplay._tcp` et `_raop._tcp`, recherche du nom du Mac réglé dans les Réglages. Verte si visible, grise sinon.
- Lecture : `MPMusicPlayerController.systemMusicPlayer` pour lecture, pause, suivante, précédente, titre et artiste en cours, pochette si fournie (souvent absente en streaming : prévoir un visuel de repli).
- Playlists en affiches : `MPMediaQuery.playlists()`, l'utilisateur choisit ses favorites dans les Réglages, un toucher lance la playlist.
- Mode cinéma : active la scène Hue choisie pour le salon et met en avant le bouton AirPlay ; « Fin du film » restaure l'état précédent des lampes concernées.
- Autorisation Musique : `NSAppleMusicUsageDescription`.

### 5.3 Accueil et météo

- Open-Meteo, appelé directement, sans clé :
  - prévisions : `https://api.open-meteo.com/v1/forecast` avec `current`, `hourly`, `daily`, `minutely_15` (précipitations), `timezone=Europe/Paris` ;
  - qualité de l'air et pollens : `https://air-quality-api.open-meteo.com/v1/air-quality`.
- Mention « Weather data by Open-Meteo.com » visible sur la page Météo.
- Rafraîchissement : 15 min pour les prévisions, 5 min pour la pluie dans l'heure, cache local pour afficher la dernière valeur hors ligne avec son heure.
- Coordonnées de l'appartement saisies dans les Réglages (quartier Hippodrome, Toulouse, par défaut).
- Pluie dans l'heure : bandeau « pluie dans 20 min » quand `minutely_15` annonce de la pluie dans l'heure.
- Lever et coucher du soleil : depuis `daily` d'Open-Meteo, aussi utilisés par les automatisations.
- Bac à sortir : règle fixe réglable, par défaut mardi bac vert, jeudi bac jaune ; rappel affiché la veille à partir de 18 h, bouton « fait ».

### 5.4 Agenda, contacts et statut du jour

- EventKit, accès complet au calendrier (`NSCalendarsFullAccessUsageDescription`, iOS 17). L'iPad doit être connecté au compte iCloud.
- Accueil : événements du jour et du lendemain matin. Le calendrier partagé de sa copine s'affiche dans une couleur à part (calendrier choisi dans les Réglages).
- Statut du jour : bouton qui pose un statut RTT, CP, JTT ou Limoges pour un jour ou une période, aujourd'hui ou à l'avance. Totem crée un événement « toute la journée » dans un calendrier dédié « Totem » (créé s'il n'existe pas), titre exact `RTT`, `CP`, `JTT` ou `Limoges`. Retirer un statut supprime l'événement créé par Totem et lui seul.
- Jours fériés : `https://calendrier.api.gouv.fr/jours-feries/metropole.json`, mis en cache pour l'année.
- Anniversaires : framework Contacts (`NSContactsUsageDescription`), les 3 prochains sur l'accueil, rappel la veille et le jour même.
- Critère : un statut posé depuis Totem apparaît dans l'app Calendrier de l'iPhone.

### 5.5 Automatisations horaires

Moteur unique, piloté par une horloge injectable (testable), qui évalue les règles à chaque minute tant que l'app est au premier plan :

- Lumière du matin : jours au bureau seulement (pas de statut RTT, CP, JTT ou Limoges, pas de jour férié, du lundi au vendredi), la chambre s'allume à 8 h 40 et s'éteint à 9 h 10. Heures et pièce réglables.
- Luminosité de l'écran selon l'heure : pleine le jour, basse la nuit (courbe calée sur lever et coucher du soleil, réglable). `UIScreen.main.brightness`.
- Écran éteint en absence : luminosité minimale et écran noir quand l'état de présence est « absent », rallumé à l'arrivée ou au toucher.
- Batterie de l'iPad : avec une prise Hue sur le chargeur, coupure à 80 % et remise sous tension à 30 % (`UIDevice.batteryLevel`, surveillance activée). Prise choisie dans les Réglages. Si la prise est injoignable, alerte.
- Écran toujours allumé : `isIdleTimerDisabled = true` tant que l'app est affichée.
- Critère : chaque règle a des tests unitaires qui couvrent jours fériés, statuts, week-end, changement d'heure.

### 5.6 Présence

- L'iPhone signale arrivée et départ par des automatisations Raccourcis qui insèrent une ligne dans la table `presence_events` de Supabase (`kind` = `arrive` ou `leave`, `source` = `wifi`, `location` ou `carplay`). Le déclencheur exact reste à choisir : l'app accepte les trois sources.
- Totem écoute la table en temps réel et tient un état `present` ou `absent`. Une arrivée alors qu'il est déjà `present` est ignorée.
- À l'arrivée : salon et entrée allumés si le soleil est couché, dernière ambiance restaurée, écran rallumé, résumé (messages arrivés, rappels).
- Au départ : tout s'éteint, musique en pause, écran éteint ; si des lampes restent allumées malgré tout, notification « Lampes oubliées » avec un bouton d'action « Éteindre » (ntfy, voir 5.10).
- Pense-bête au départ le matin : notification avec ce qu'il ne faut pas oublier (parapluie si pluie prévue, éléments notés pour le jour).
- Livrer dans `docs/raccourcis.md` la recette pas à pas des raccourcis iPhone à créer.

### 5.7 Énergie (Linky)

- Conso API (conso.boris.sh), jeton personnel et numéro PRM saisis dans les Réglages. Vérifier les routes exactes dans la documentation de Conso API avant de coder (courbe de charge à la demi-heure et consommation journalière, en-tête `Authorization: Bearer`, `User-Agent` obligatoire).
- Vue jour façon Engie sur la veille : courbe par demi-heure, total en kWh, coût estimé (prix du kWh réglable), puissance maximale, comparaison avec le même jour de la semaine précédente.
- Données disponibles au mieux le lendemain : l'afficher clairement.
- Résumé sur l'accueil (kWh de la veille et écart), écran détaillé en plein écran.

### 5.8 Recettes et cuisine

- Supabase, table `recipes`, écoutée en temps réel : une recette écrite par Claude apparaît aussitôt.
- Mode cuisine : une étape à la fois en très gros caractères, toucher n'importe où pour passer à l'étape suivante, minuteur lancé depuis l'étape.
- Minuteurs par aliment : plusieurs minuteurs nommés en parallèle (riz, pâtes, poulet), durées prédéfinies modifiables. À la fin : son, lampe de la cuisine qui clignote (effet ou alerte Hue), notification locale et notification ntfy vers l'iPhone.
- Liste de courses (`shopping_items`) : générée depuis une recette, cochable, envoyée vers l'iPhone via ntfy.

### 5.9 Claude pilote la maison

- Claude, depuis une conversation, insère une ligne dans `commands` grâce à son connecteur Supabase.
- Totem écoute `commands` en temps réel, n'exécute que les actions d'une liste blanche, et met à jour `status` (`done`, `rejected`, `failed`) et `result`.
- Liste blanche V1 : `scene.activate` (scène, pièce), `room.set` (pièce, allumé, luminosité), `all.off`, `music.play`, `music.pause`, `music.next`, `mode.activate` (cinéma, bonne nuit, invité). Toute autre action est refusée et journalisée.
- Une commande plus vieille que 10 minutes est refusée (`expired`).
- Livrer dans `docs/commandes-claude.md` la description des actions pour que Claude sache quoi écrire.

### 5.10 Notifications vers l'iPhone

- ntfy : `POST https://ntfy.sh/<sujet>` avec en-têtes `Title`, `Priority`, `Tags`, `Click` (lien à ouvrir) et `Actions` (bouton d'action HTTP). Sujet long et aléatoire, saisi dans les Réglages.
- Usages V1 : fin de minuteur, lampes oubliées (bouton « Éteindre » qui insère une commande `all.off` dans Supabase), pense-bête, trajet Waze.
- Trajet Waze : boutons de destination réglables (Limoges, bureau, etc.) qui envoient une notification avec `Click: https://waze.com/ul?ll=<lat>,<lon>&navigate=yes`.
- Notifications locales de l'iPad pour les minuteurs quand l'écran affiche autre chose.

### 5.11 Écrans dédiés

- Veille : horloge géante, fond calme, prochain rendez-vous, météo ; un toucher ouvre l'accueil. S'affiche après N minutes sans interaction (réglable).
- Bonne nuit : routine en étapes (fondu des lumières, chevet, musique en pause, écran sombre) et résumé du lendemain (agenda, météo, bac).
- Invité : QR code du Wi-Fi, 2 scènes, lecteur simplifié, infos pratiques ; masque agenda, messages et énergie ; sortie par code à 4 chiffres.
- QR code du Wi-Fi : depuis le profil, en un toucher, plein écran. Format `WIFI:T:WPA;S:<ssid>;P:<mot de passe>;;`, généré par Core Image, mot de passe dans le trousseau.

### 5.12 Réglages et styles

- Engrenage sur chaque page. Sections : Pont Hue, Pièces et scènes, Musique (nom du Mac, playlists favorites), Météo (coordonnées), Agenda (calendriers), Poubelles, Automatisations, Présence, Énergie (jeton, PRM, prix du kWh), Supabase (URL, clé publishable, connexion), ntfy (sujet), Wi-Fi invités, Destinations Waze, Style, Démo, État des services, Signature (date d'expiration du profil, lue dans `embedded.mobileprovision`, bandeau d'alerte à J-2).
- Style : liste des styles réalisés avec aperçu, changement immédiat, choix gardé sur l'iPad. Un seul style en V1 : « Maison », thème noir (voir section 8). Le système de thèmes doit permettre d'ajouter d'autres styles sans toucher aux écrans.

## 6. V1 bis : le chat

- Distributeur Xiaoyo Feeder Wi-Fi, app Elspet, qui est une app Tuya en marque blanche.
- Réappairer le distributeur dans Smart Life, le lier à un projet cloud Tuya, déclencher une portion par l'API cloud Tuya (requêtes signées HMAC-SHA256).
- Bouton « Nourrir » sur l'accueil, heure du dernier repas et du prochain repas programmé, alerte si le distributeur est hors ligne.
- Ne pas commencer avant que la V1 soit livrée.

## 7. Hors périmètre V1

Ne pas construire, mais ne rien fermer qui les empêcherait :

- V2 : accueil qui change selon le moment ; page Sport (F1 via Jolpica et agenda, rugby Stade Toulousain et UBB via API-Sports) ; métro Tisséo, vélos, carte du trafic (MapKit), radar de pluie (RainViewer), météo de destination ; pas et calories (HealthKit, Yazio), calories des recettes, idées repas, recettes favorites ; courses partagées, mot depuis son téléphone, dates importantes ; compteur RTT et CP, ponts à poser, état des sites ; Totem sur la télé, ambiance cheminée ; socle HomeKit ; abonnements, échéances, épargne, vacances scolaires ; rapports, mails importants, ciel du soir, sorties du week-end.
- Backlog : Mercedes, absence prolongée, écran réveillé par la caméra, mini-Totem, Shazam, fond qui vit, cadre photo, lumière accordée à la musique, lampe de départ, signal de déploiement, température intérieure, annonces Jinka, encart Batteries.
- Abandonnés : réveil lumineux, concentration, résumé du matin, mode visio, suivi de colis.

## 8. Design

- Base : direction « 01 Maison claire » de la planche de maquettes, déclinée en thème noir. Référence visuelle : `reference/web-spec/docs/maquettes/01-maison-claire.png` et `.html`, et la planche https://claude.ai/artifact/TEg2fSCNeKbSq5Gtam7U6T.
- Jetons du thème noir, repris de `reference/web-spec/src/app/globals.css` (`maison-sombre`) : fond `#000000`, surfaces `#1c1c1e`, `#2c2c2e`, `#3a3a3c`, texte `#ffffff`, texte secondaire `#a1a1a8`, accent `#0a84ff`, positif `#30d158`, alerte `#ff9f0a`, danger `#ff453a`, tuile allumée `#2c2c2e`, tuile éteinte `#141416`.
- Typographie système (SF Pro), chiffres tabulaires pour l'heure et les mesures.
- Lisible à 2 m : heure et valeurs clés en très grand, cibles tactiles d'au moins 60 pt.
- Contraste AA minimum.

## 9. Données

### Supabase (projet à créer sur le bon compte, pas encore disponible)

Tables V1 : `recipes`, `shopping_items`, `messages`, `commands`, `presence_events`, `daily_log`. Tables V2 déjà décrites dans le cadrage : `meal_ideas`, `food_preferences`.

- RLS activée partout, lecture et écriture réservées au compte d'Erki (fonction `is_member()` reprise de `reference/web-spec/supabase/migrations/0001_init.sql`).
- Migration à écrire dans `supabase/migrations/`, en partant de `0001_init.sql` de la référence : retirer `hue_auth`, `lamps`, `mode_settings` et `parcels` ; ajouter `commands` et `presence_events` ; activer Realtime sur `recipes`, `shopping_items`, `messages`, `commands`, `presence_events`.
- L'app se connecte avec la clé publishable et une session utilisateur (connexion par e-mail et mot de passe dans les Réglages, session dans le trousseau).
- Tant que le projet n'existe pas, le service Supabase tourne en démo : l'app doit être entièrement utilisable sans lui.

### Sur l'iPad (SwiftData)

`lamps` (position sur le plan), réglages des modes, cache météo, état des automatisations, historique local des minuteurs.

## 10. Qualité

- Tests unitaires (Swift Testing ou XCTest) pour toutes les règles pures : automatisations, jours fériés, statuts, poubelles, mapping Hue, couleurs, cadence, parsing du flux d'événements, liste blanche des commandes, calcul énergie.
- Build et tests en ligne de commande : `xcodegen generate` puis `xcodebuild test` sur un simulateur iPad sous iOS 17 si le runtime est installé, sinon le plus ancien disponible, en le signalant.
- Aucun avertissement de compilation, concurrence stricte activée.
- Journalisation par `os.Logger`, sobre : niveau, contexte, valeur utile. Pas d'emoji.
- Commentaires seulement pour les points non évidents (contournement `MPVolumeView`, épinglage du certificat Hue, limites de cadence).
- Accessibilité : Dynamic Type respecté là où c'est possible, libellés VoiceOver sur les commandes.

## 11. Livraison et signature

- `project.yml` XcodeGen, bundle id réglable (par défaut `fr.piegelin.totem`), équipe de signature lue depuis un fichier local ignoré par git.
- Installation : par Xcode sur l'iPad branché pendant le développement ; SideStore ensuite.
- GitHub Actions (plus tard dans la V1) : compilation d'un `.ipa` non signé à chaque push sur `main` et publication d'une source SideStore (JSON) pour les mises à jour automatiques.

## 12. Ordre de construction suggéré

1. Socle : XcodeGen, structure, thème noir, navigation à 6 pages (Sport en espace réservé), Réglages, trousseau, mode démo, journalisation, tests.
2. Hue local : découverte, appairage, CLIP v2, flux d'événements, accueil et page Plan.
3. Son : volume, AirPlay, pastille Geneva, lecture, playlists, mode cinéma.
4. Météo et agenda : Open-Meteo, page Météo, EventKit, statut du jour, jours fériés, anniversaires, poubelles.
5. Automatisations : moteur, lumière du matin, luminosité, batterie et prise Hue.
6. Supabase : connexion, recettes, mode cuisine, minuteurs, courses, commandes de Claude, présence.
7. ntfy, écrans Veille, Bonne nuit, Invité, QR code.
8. Énergie Linky.
9. Signature (date d'expiration), GitHub Actions, source SideStore.

Les lots 3, 4 et 8 sont parallélisables une fois le socle posé.

## 13. Ce qu'Erki doit fournir

- Adresse IP du pont Hue (ou laisser Bonjour la trouver) et appui sur son bouton au moment de l'appairage.
- Nom du Mac tel qu'il apparaît en AirPlay.
- Projet Supabase sur le bon compte (URL, clé publishable, compte utilisateur).
- Jeton Conso API et numéro PRM Linky, après accord dans l'espace Enedis et activation de la courbe de charge.
- Sujet ntfy et app ntfy sur l'iPhone.
- SSID et mot de passe du Wi-Fi invités.
- Coordonnées des destinations Waze.
- Équipe de signature Xcode (Apple ID).
- Prise Hue pour le chargeur de l'iPad.
