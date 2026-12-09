# Totem, cahier des charges

Version du 7 décembre 2026, mise à jour le 8 décembre 2026 avec la V2 livrée sur la branche `v2` (`docs/V2.md`). Source de vérité fonctionnelle : ce fichier. Le cadrage complet (comparatifs, sources, 66 usages) est dans `docs/cadrage.md`. Le projet Next.js de `reference/web-spec/` sert de spécification de comportement, pas de code à porter ligne à ligne.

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
| Signature | Compte développeur gratuit et SideStore au départ, compte payant possible plus tard. Donc : pas de notifications push APNs, pas de MusicKit (catalogue), pas de WeatherKit, pas d'App Groups exotiques. HealthKit et HomeKit ne sont pas accordés par SideStore : Santé et Maison connectée restent en démo (décisions 016 et 018) |
| Mode borne | L'app tourne en permanence au premier plan, en Accès guidé, branchée. Elle ne doit jamais dépendre d'un travail en arrière-plan |
| Performances | A10 et 2 Go : pas d'animation lourde en continu, pas de blur plein écran animé, listes paresseuses, images dimensionnées |
| Dépendances | Le moins possible. Autorisé : `supabase-swift`. Tout le reste en frameworks Apple. Toute autre dépendance se justifie par écrit dans `docs/decisions/` |
| Secrets | Dans le trousseau de l'iPad uniquement. Rien dans le dépôt. Saisis dans l'écran Réglages |

## 3. Architecture

```
Totem (app SwiftUI, iPad)
├── Pont Hue (réseau local, CLIP v2 + flux d'événements)
├── Open-Meteo (prévisions, quart d'heure)
├── Calendrier de l'iPad (EventKit, lecture et écriture, iCloud)
├── Contacts de l'iPad (anniversaires)
├── App Musique (MediaPlayer) ──AirPlay──> Mac (récepteur) ──> Geneva
│                               └──AirPlay──> HomePod, Apple TV
├── Supabase (recettes, messages, courses, commandes de Claude, présence, journal)
├── Conso API (Linky, veille)
├── API jours fériés (calendrier.api.gouv.fr)
├── Sources V2 (docs/V2.md) : Jolpica et API-Sports, Tisséo, MapKit, RainViewer,
│   vacances scolaires (data.education.gouv.fr), OpenAgenda, RDAP
└── PWA Totem sur l'iPhone (Web Push, notifications)
```

Organisation du code, à affiner dans le plan :

- `App/` : point d'entrée, injection des services, cycle de vie (premier plan, retour de veille).
- `Core/` : modèles, erreurs, journalisation, horloge injectable, règles métier pures (testables sans réseau).
- `Services/` : un service par source (Hue, Musique, Météo, Agenda, Contacts, Supabase, Énergie, Notifications, Présence, Alimentation, Jours fériés). Chaque service expose un protocole et une implémentation de démonstration (données factices) pour le simulateur et pour travailler sans matériel.
- `Automations/` : moteur des automatisations horaires (lumière du matin, poubelles, luminosité, batterie, écran en absence).
- `Features/` : un dossier par page ou écran (Accueil, Plan, Musique, Recettes, Météo, Sport, Trajets, Quotidien, Bonne nuit, Invité, Énergie, Cheminée, Réveils, Réglages, Cuisine).
- `DesignSystem/` : thèmes (palette, typographie, matériaux, mise en page), verre, composants partagés.
- `Tests/` : tests unitaires des règles et des mappings.

Le projet Xcode est généré par XcodeGen (`project.yml` versionné, `.xcodeproj` ignoré), pour garder un fichier de projet lisible et sans conflit.

Chaque service a un mode démo activable dans les Réglages. Le simulateur démarre en démo par défaut : pas de pont Hue ni de Musique dans le simulateur.

## 4. Navigation

Huit pages côte à côte sur toute la largeur, l'accueil en premier. On passe de l'une à l'autre par le balayage horizontal (la page suit le doigt puis se cale) ou par le dock en verre centré en bas de l'écran, à la manière de celui d'iPadOS (décision 028) : un rond par page, la page affichée en blanc, puis, après un filet, le menu lune (Bonne nuit, Cheminée, Invité, Réveils de demain), le bouton Wi-Fi et l'engrenage des Réglages. Un toucher dans le dock fait défiler jusqu'à la page en ressort doux. Le dock se pose par-dessus les pages et se cache seul après quelques secondes sans toucher (délai réglable, 5 s par défaut) ; une poignée discrète reste en bas, et seul un toucher dessus le montre. Il n'apparaît pas en mode Invité ni en Bonne nuit. Plus d'indicateur de page. Les écrans dédiés s'ouvrent par-dessus en plein écran et ramènent à la page d'origine.

| Page | Contenu | Version |
| --- | --- | --- |
| 1. Accueil | Heure et date, actions rapides (réveil de demain, sortie AirPlay, QR du Wi-Fi invités), météo et pluie dans l'heure, une pastille de contexte (bacs à sortir, prochain rendez-vous, demain matin), lampes par pièce avec deux modes, agenda en journée ou en semaine (le sien et celui de sa copine), musique en cours, messages, anniversaires dans la semaine, consommation. En V2 : cartes choisies selon le moment de la journée (décision 012), dates importantes, Waze ; mise en page de l'Accueil v3 (décision 029) | V1, enrichie en V2 |
| 2. Plan | Plan de l'appartement avec chaque lampe à sa place. Toucher : allume ou éteint. Appui long : réglage (luminosité, couleur). Mode édition « Placer les lampes » (positions en mètres) | V1 |
| 3. Musique | Volume, bouton AirPlay, pastille « Geneva prête », titre et pochette en cours, lecture, pause, piste suivante et précédente, playlists en affiches, mode cinéma | V1 |
| 4. Recettes | Recettes envoyées par Claude, liste de courses ; une recette ouvre le mode cuisine. En V2 : calories, favorites, idées repas | V1, enrichie en V2 |
| 5. Météo | Maintenant avec le ressenti, 24 heures en bande, 10 jours avec barres de plage, pluie dans l'heure, vent, indice UV, lever et coucher du soleil (décision 030 ; plus de qualité de l'air ni de pollens). En V2 : radar de pluie et météo des destinations | V1, enrichie en V2 |
| 6. Sport | F1 (calendrier, compte à rebours, classements, résultats), rugby Stade Toulousain et UBB | V2 |
| 7. Trajets | Métro Tisséo (prochains passages, perturbations), carte du trafic et temps de trajet | V2 |
| 8. Quotidien | Travail (RTT, CP, JTT, Limoges, ponts, état des sites), vie administrative (abonnements, échéances, épargne, vacances scolaires), dates importantes, rapports, mails importants, sorties du week-end | V2 |

Sur chaque page, dans le dock : l'engrenage (Réglages) et le bouton Wi-Fi. En mode Erki, aucun QR code n'est affiché en permanence : le bouton Wi-Fi ouvre le QR code dans une fenêtre surgissante, fermée d'un toucher à côté.

Écrans dédiés : Bonne nuit, Invité, Mode cuisine, Énergie, Réglages, et en V2 Courses, Cheminée et Réveils de demain. Le QR code du Wi-Fi n'est pas un écran : c'est une fenêtre surgissante posée par-dessus la page (décision 021).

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

- Volume : `MPVolumeView` intégré dans un composant au style de Totem, un curseur à la manière d'Apple sans boutons + et - (décision 003, révision du 9 décembre 2026). Le curseur dessiné passe par le slider interne de `MPVolumeView` ; isoler ce contournement dans un seul fichier commenté.
- Sortie : `AVRoutePickerView` habillé au style de Totem. L'app ne choisit pas la sortie elle-même (iOS l'interdit).
- Pastille « Geneva prête » : navigation Bonjour sur `_airplay._tcp` et `_raop._tcp`, recherche du nom du Mac réglé dans les Réglages. Verte si visible, grise sinon.
- Lecture : `MPMusicPlayerController.systemMusicPlayer` pour lecture, pause, suivante, précédente, titre et artiste en cours, pochette si fournie (souvent absente en streaming : prévoir un visuel de repli).
- Playlists en affiches : `MPMediaQuery.playlists()`, l'utilisateur choisit ses favorites dans les Réglages, un toucher lance la playlist.
- Mode cinéma : active la scène Hue choisie pour le salon et met en avant le bouton AirPlay ; « Fin du film » restaure l'état précédent des lampes concernées.
- Autorisation Musique : `NSAppleMusicUsageDescription`.

### 5.3 Accueil et météo

- Open-Meteo, appelé directement, sans clé :
  - prévisions : `https://api.open-meteo.com/v1/forecast` avec `current`, `hourly`, `daily`, `minutely_15` (précipitations), `timezone=Europe/Paris`.
- Mention « Données météo : Open-Meteo.com (licence CC BY 4.0) », avec un lien vers https://open-meteo.com/, visible sur les deux onglets de la page Météo.
- Rafraîchissement : 15 min pour les prévisions, 5 min pour la pluie dans l'heure, cache local pour afficher la dernière valeur hors ligne avec son heure.
- Coordonnées de l'appartement saisies dans les Réglages (quartier Hippodrome, Toulouse, par défaut).
- Pluie dans l'heure : icône de pluie et heure de début sur l'accueil, seulement quand `minutely_15` annonce de la pluie dans l'heure. Pas de phrase.
- Lever et coucher du soleil : depuis `daily` d'Open-Meteo, affichés en petit schéma (arc du soleil, voir section 8), aussi utilisés par les automatisations.
- Bac à sortir : règle fixe réglable, par défaut mardi bac vert, jeudi bac jaune ; rappel affiché la veille à partir de 18 h dans la pastille de contexte de l'en-tête, qu'un toucher marque « fait » ; jours de ramassage en points de couleur dans l'agenda de la semaine (décision 029).

### 5.4 Agenda, contacts et statut du jour

- EventKit, accès complet au calendrier (`NSCalendarsFullAccessUsageDescription`, iOS 17). L'iPad doit être connecté au compte iCloud.
- Accueil, au choix dans les Réglages (décision 029) : « Journée », événements du jour et du lendemain matin, statut et anniversaire du jour ; « Semaine » (par défaut), bande des sept prochains jours avec météo, statut (télétravail, RTT, congé, férié, pont), rendez-vous, anniversaires et bacs. L'accueil repasse seul à la journée quand la semaine ne tient pas. Le calendrier partagé de sa copine s'affiche dans une couleur à part (calendrier choisi dans les Réglages).
- Statut du jour : bouton qui pose un statut RTT, CP, JTT ou Limoges pour un jour ou une période, aujourd'hui ou à l'avance. Totem crée un événement « toute la journée » dans un calendrier dédié « Totem » (créé s'il n'existe pas), titre exact `RTT`, `CP`, `JTT` ou `Limoges`. Retirer un statut supprime l'événement créé par Totem et lui seul.
- Jours fériés : `https://calendrier.api.gouv.fr/jours-feries/metropole.json`, mis en cache pour l'année.
- Anniversaires : framework Contacts (`NSContactsUsageDescription`), les 3 prochains sur l'accueil, rappel la veille et le jour même.
- Critère : un statut posé depuis Totem apparaît dans l'app Calendrier de l'iPhone.

### 5.5 Automatisations horaires

Moteur unique, piloté par une horloge injectable (testable), qui évalue les règles à chaque minute tant que l'app est au premier plan :

- Lumière du matin : jours au bureau seulement (pas de statut RTT, CP, JTT ou Limoges, pas de jour férié, du lundi au vendredi), la chambre s'allume à 8 h 40 et s'éteint à 9 h 10. Heures et pièce réglables.
- Luminosité de l'écran selon l'heure : pleine le jour, basse la nuit (courbe calée sur lever et coucher du soleil, réglable). Coupée par défaut depuis le 9 décembre (Erki n'aime pas que l'écran baisse) : elle s'allume dans Réglages, Écran et style (décision 027).
- Écran éteint en absence : luminosité minimale et écran noir quand l'état de présence est « absent », rallumé à l'arrivée ou au toucher.
- Batterie de l'iPad : avec une prise Hue sur le chargeur, coupure à 80 % et remise sous tension à 30 % (`UIDevice.batteryLevel`, surveillance activée). Prise choisie dans les Réglages. Si la prise est injoignable, alerte.
- Écran toujours allumé : `isIdleTimerDisabled = true` tant que l'app est affichée.
- Critère : chaque règle a des tests unitaires qui couvrent jours fériés, statuts, week-end, changement d'heure.

### 5.6 Présence

- L'iPhone signale arrivée et départ par des automatisations Raccourcis qui insèrent une ligne dans la table `presence_events` de Supabase (`kind` = `arrive` ou `leave`, `source` = `wifi`, `location` ou `carplay`). Le déclencheur exact reste à choisir : l'app accepte les trois sources.
- Totem écoute la table en temps réel et tient un état `present` ou `absent`. Une arrivée alors qu'il est déjà `present` est ignorée.
- À l'arrivée : salon et entrée allumés si le soleil est couché, dernière ambiance restaurée, écran rallumé, résumé (messages arrivés, rappels).
- Au départ : tout s'éteint, musique en pause, écran éteint ; si des lampes restent allumées malgré tout, notification « Lampes oubliées » avec une action « Éteindre » (PWA, voir 5.10).
- Pense-bête au départ le matin : notification avec ce qu'il ne faut pas oublier (parapluie si pluie prévue, éléments notés pour le jour).
- Livrer dans `docs/raccourcis.md` la recette pas à pas des raccourcis iPhone à créer.
- Installation des raccourcis depuis Totem : section « Raccourcis iPhone » dans les Réglages, qui liste chaque raccourci (arrivée, départ, Éteindre, mot, courses, réveils) avec son QR code, et un bouton « Envoyer la liste à l'iPhone » : la notification « Raccourcis Totem » dépose la liste dans la PWA, qui affiche un bouton « Ajouter le raccourci » par lien (décision 025). Les liens sont des liens de partage iCloud des raccourcis, saisis une fois dans les Réglages. Piste à tester pour s'en passer : générer les fichiers `.shortcut` depuis le dépôt et les signer sur le Mac avec `shortcuts sign --mode anyone`, puis les servir par un lien. Les valeurs propres à Erki (URL et clé Supabase, jeton de raccourci) passent par les questions d'import du raccourci, jamais en dur dans le dépôt.

### 5.7 Énergie (Linky)

- Conso API (conso.boris.sh), jeton personnel et numéro PRM saisis dans les Réglages. Vérifier les routes exactes dans la documentation de Conso API avant de coder (courbe de charge à la demi-heure et consommation journalière, en-tête `Authorization: Bearer`, `User-Agent` obligatoire).
- Vue jour façon Engie sur la veille : courbe par demi-heure, total en kWh, coût estimé (prix du kWh réglable), puissance maximale, comparaison avec le même jour de la semaine précédente.
- Données disponibles au mieux le lendemain : l'afficher clairement.
- Résumé sur l'accueil (kWh de la veille et écart), écran détaillé en plein écran.

### 5.8 Recettes et cuisine

- Supabase, table `recipes`, écoutée en temps réel : une recette écrite par Claude apparaît aussitôt.
- Mode cuisine : une étape à la fois en très gros caractères, toucher n'importe où pour passer à l'étape suivante, minuteur lancé depuis l'étape.
- Minuteurs par aliment : plusieurs minuteurs nommés en parallèle (riz, pâtes, poulet), durées prédéfinies modifiables. À la fin : son, lampe de la cuisine qui clignote (effet ou alerte Hue), notification locale et notification vers l'iPhone par la PWA.
- Liste de courses (`shopping_items`) : générée depuis une recette, cochable, envoyée vers l'iPhone par une notification de la PWA.

### 5.9 Claude pilote la maison

- Claude, depuis une conversation, insère une ligne dans `commands` grâce à son connecteur Supabase.
- Totem écoute `commands` en temps réel, n'exécute que les actions d'une liste blanche, et met à jour `status` (`done`, `rejected`, `failed`) et `result`.
- Liste blanche V1 : `scene.activate` (scène, pièce), `room.set` (pièce, allumé, luminosité), `all.off`, `music.play`, `music.pause`, `music.next`, `mode.activate` (cinéma, bonne nuit, invité). Toute autre action est refusée et journalisée.
- Une commande plus vieille que 10 minutes est refusée (`expired`).
- Livrer dans `docs/commandes-claude.md` la description des actions pour que Claude sache quoi écrire.

### 5.10 Notifications vers l'iPhone

- Canal : la PWA Totem, ajoutée à l'écran d'accueil de l'iPhone, reçoit des notifications Web Push que l'iPad chiffre et envoie lui-même (décision 008, `docs/notifications-iphone.md`). iOS n'affiche pas de bouton dans ces notifications : les toucher ouvre la PWA sur le message et ses actions. ntfy reste dans le code en secours, à retirer après validation de la PWA.
- Usages V1 : fin de minuteur, lampes oubliées (action « Éteindre » qui ouvre le raccourci iPhone ou appelle la RPC `request_all_off`), pense-bête, trajet Waze.
- Trajet Waze : boutons de destination réglables (Limoges, bureau, etc.) qui envoient une notification dont le lien ouvre `https://waze.com/ul?ll=<lat>,<lon>&navigate=yes`.
- Notifications locales de l'iPad pour les minuteurs quand l'écran affiche autre chose.

### 5.11 Écrans dédiés

- Pas d'écran de veille : l'accueil reste affiché en permanence et sert de vue de repos, heure en haut à gauche (mise en page Pont · Accueil). Après N minutes sans interaction (réglable), l'app revient seule sur l'accueil ; seule la luminosité change (en absence, et selon l'heure si Erki l'a allumée).
- Bonne nuit : routine en étapes (fondu des lumières, chevet, musique en pause, écran sombre) et résumé du lendemain (agenda, météo, bac).
- Mode invité : deux profils, Erki et Invité. Le mode invité s'active depuis les Réglages du profil Erki et se désactive depuis les Réglages du profil Invité, avec un code à 4 chiffres (choisi par Erki, gardé dans le trousseau). Sans code réglé, l'activation renvoie vers sa saisie (décision 024). En mode invité : QR code du Wi-Fi visible à l'écran, 2 scènes, lecteur simplifié, infos pratiques ; agenda, messages, énergie, statut du jour, santé et épargne masqués ; Réglages réduits à la sortie du mode invité. Le mode invité survit à un redémarrage de l'app.
- QR code du Wi-Fi : en mode Erki, bouton Wi-Fi qui ouvre le QR code dans une fenêtre surgissante (fermée d'un toucher à côté). Format `WIFI:T:WPA;S:<ssid>;P:<mot de passe>;;`, généré par Core Image, mot de passe dans le trousseau.

### 5.12 Réglages et styles

- Engrenage dans la barre de navigation, sur chaque page. Les Réglages ressemblent à ceux d'iPadOS (décision 027) : une barre latérale courte, visible sans défiler, chaque entrée avec son icône blanche dans un carré de couleur, et un bouton « OK » toujours visible en haut de la barre latérale pour sortir tout de suite (le retour automatique à l'accueil reste en plus). Inaccessibles en mode Invité.
- Entrées, dans l'ordre :
  - État : services et signature, avec le nombre de choses à vérifier ;
  - maison : Lumières (pont Hue, pièces et scènes, ambiances, accessoires de l'app Maison), Musique et télé, Automatisations (dont Bonne nuit et la présence), Énergie ;
  - quotidien : Agenda et travail (calendriers, puis congés et sites), Vie pratique (poubelles, minuteurs, vie administrative, partage et dates), Météo, Trajets (dont les destinations Waze), Sport ;
  - écran et appareils : Écran et style (verre, luminosité, retour à l'accueil, écran noir en absence), iPhone (notifications, raccourcis, réveils), Invités (mode invité et Wi-Fi des invités, une seule page) ;
  - Avancé : données de démonstration (un interrupteur général, le détail par service replié), essais en démo, journaux, Supabase, signature et version, régénération des clés de notification.
- Pages au style uniforme : sections titrées, pied de section d'une phrase, un seul type de contrôle par usage (interrupteur, sélecteur, ligne qui mène plus loin), lignes de 60 pt, aplat sans verre.
- Style : un seul style pour l'instant, « Verre noir », le « liquid glass noir » de la section 8, avec un rendu du verre au choix : Automatique, Dépoli ou Aplat (décision 019), changement immédiat, choix gardé sur l'iPad. Le système de thèmes porte couleurs, typographie et mise en page, pour que chaque style futur ait sa propre disposition.

## 6. V1 bis : le chat

- Distributeur Xiaoyo Feeder Wi-Fi, app Elspet, qui est une app Tuya en marque blanche.
- Réappairer le distributeur dans Smart Life, le lier à un projet cloud Tuya, déclencher une portion par l'API cloud Tuya (requêtes signées HMAC-SHA256).
- Bouton « Nourrir » sur l'accueil, heure du dernier repas et du prochain repas programmé, alerte si le distributeur est hors ligne.
- Ne pas commencer avant que la V1 soit livrée.

## 7. Hors périmètre V1

- V2 : n'est plus hors périmètre. Elle est construite sur la branche `v2` (plan et suivi dans `docs/V2.md`) : réveils de demain, accueil qui change selon le moment, page Sport, métro Tisséo, carte du trafic, radar de pluie, météo de destination, pas et calories, calories des recettes, idées repas, recettes favorites, courses partagées, mot depuis son téléphone, dates importantes, compteur RTT et CP, ponts à poser, état des sites, Totem sur la télé, ambiance cheminée, socle HomeKit, abonnements, échéances, épargne, vacances scolaires, rapports, mails importants, ciel du soir, sorties du week-end. Les vélos VélôToulouse ont été écartés par Erki le 8 décembre.

Ne pas construire, mais ne rien fermer qui les empêcherait :

- Backlog : Mercedes, absence prolongée, écran réveillé par la caméra, mini-Totem, Shazam, fond qui vit, cadre photo, lumière accordée à la musique, lampe de départ, signal de déploiement, température intérieure, annonces Jinka, encart Batteries.
- Abandonnés : réveil lumineux, concentration, résumé du matin, mode visio, suivi de colis.

## 8. Design

- Base V1 : « liquid glass noir ». Mise en page et textures de l'accueil « Pont » (maquette Pont · Accueil, page « V1 · Base » de la planche https://claude.ai/artifact/TEg2fSCNeKbSq5Gtam7U6T) : barre de navigation verticale en verre, grandes cartes arrondies en verre dépoli, reflet clair en haut des cartes, ombres douces, halos lumineux. Les couleurs de Pont (rose, violet) ne sont PAS reprises : palette noire et neutre pour ce thème de base.
- Textures : panneaux en verre dépoli sombre et neutre (flou d'arrière-plan fort, légère saturation, bordure blanche à environ 14 % d'opacité, liseré clair en haut, ombre portée large et douce), boutons secondaires en verre plus clair, bouton principal blanc plein. Fond noir avec une texture sombre discrète derrière le verre, pour que le flou ait quelque chose à flouter.
- Couleur : le seul vrai relief coloré vient des données (couleur réelle des lampes Hue en pastilles lumineuses, pochette de l'album). Pas d'accent de marque.
- Verre dépoli sur l'A10 : matériaux SwiftUI (`.ultraThinMaterial` et voisins) sur fond statique, jamais animés ni empilés en couches ; prévoir un repli en aplat translucide si le rendu rame.
- Écrans dédiés : reprendre la mise en page des maquettes Bonne nuit, Invité, Énergie, Courses et Placer les lampes (page « V1 · Base »), restylées en liquid glass noir.
- Jetons : ceux du thème « Verre noir », fixés par la décision 019 et sa révision, qui applique la spécification « liquid glass noir » (palette, verre, fond, typographie, espacements). Fond `#000000`, textes `#FFFFFF`, `#ADADB3` et `#8E8E94`, surfaces en blancs translucides, aplat de repli `#1C1C1F` à 86 %, positif et alerte aux couleurs système sombres, danger `#FF6961`. Les anciens jetons `maison-sombre` de la référence web ne s'appliquent plus.
- Typographie système (SF Pro), cinq tailles fixes (décision 019), chiffres tabulaires pour l'heure et les mesures.
- Lisible à 2 m : heure et valeurs clés en très grand, cibles tactiles d'au moins 60 pt. Contraste AA minimum, y compris sur le verre.

### Peu de texte, des pictos

Règle valable pour tous les styles : l'écran se lit d'un coup d'oeil, sans phrases. Une icône et un chiffre plutôt qu'une ligne de texte.

- Météo : température actuelle, maximum et minimum du jour. Pas de vent, pas d'humidité, pas de description en toutes lettres.
- Lever et coucher du soleil : un petit schéma (arc du soleil avec sa position actuelle et les deux heures aux extrémités), pas deux lignes de texte.
- Pluie : une icône et l'heure (par exemple goutte et « 14 h 20 »), seulement quand il va pleuvoir.
- Même logique ailleurs : bac à sortir en pictogramme coloré, statut du jour en pastille, état des lampes par la couleur des tuiles.

### Styles suivants

- Styles retenus pour plus tard (page « Styles retenus » de la planche) : 01 Maison claire, 06 Suisse, 08 Blueprint noir et blanc, 10 Ma, 12 Instrument, 14 Neumorphe, 21 Riso, 23 Topo (son style visuel seulement), 28 Suisse nuit, 29 Papier calque, 30 Instrument clair, 32 Céramique.
- Chaque style aura sa propre palette et sa propre mise en page, définies un par un après la V1. La palette noire et neutre ne vaut que pour le thème de base. Le système de thèmes doit donc porter couleurs, typographie ET mise en page : chaque page passe par un point d'entrée par thème (par exemple une vue de mise en page choisie selon le thème actif) qui reçoit les mêmes données. Les services et modèles ne savent rien du thème.
- En V1, un seul thème est implémenté ; l'architecture doit seulement rendre l'ajout des suivants possible sans toucher aux services.

## 9. Données

### Supabase

Projet sur le compte d'Erki (section 13). Tables V1 (`0001_init.sql`) : `recipes`, `shopping_items`, `messages`, `commands`, `presence_events`, `daily_log`, plus `members` et `device_tokens`. Tables V2 : `meal_ideas` et `food_preferences` (0002), `mail_digests` (0005), `wake_alarm_choices` (0006) ; 0003 ajoute l'auteur des articles de courses et le nom affiché des jetons de partage.

- RLS activée partout, lecture et écriture réservées au compte d'Erki (fonction `is_member()`).
- Migrations écrites dans `supabase/migrations/`, rejouables, à appliquer dans l'ordre donné par `supabase/migrations/README.md` (0004 réservée, non écrite). Realtime sur `recipes`, `shopping_items`, `messages`, `commands`, `presence_events`, et en V2 `meal_ideas`, `food_preferences`, `mail_digests`.
- Raccourcis iPhone et PWA : fonctions RPC `security definer` appelées avec la clé publishable et un jeton dédié par pouvoir (`presence`, `all_off`, `share`, `wake`) ; seule l'empreinte du jeton est en base (`docs/raccourcis.md`).
- L'app se connecte avec la clé publishable et une session utilisateur (connexion par e-mail et mot de passe dans les Réglages, session dans le trousseau).
- Tant que Supabase n'est pas configuré dans les Réglages, le service tourne en démo : l'app reste entièrement utilisable sans lui.

### Sur l'iPad (fichiers JSON, décision 001)

Fichiers JSON `Codable` dans Application Support, derrière le protocole `LocalStore`, pas de SwiftData : réglages, positions des lampes sur le plan, cache météo, état des automatisations, historique local des minuteurs ; en V2, caches des sources (sport, vacances scolaires...), vie administrative et dates importantes. Les secrets restent dans le trousseau.

## 10. Qualité

- Tests unitaires (Swift Testing ou XCTest) pour toutes les règles pures : automatisations, jours fériés, statuts, poubelles, mapping Hue, couleurs, cadence, parsing du flux d'événements, liste blanche des commandes, calcul énergie.
- Build et tests en ligne de commande : `xcodegen generate` puis `xcodebuild test` sur un simulateur iPad sous iOS 17 si le runtime est installé, sinon le plus ancien disponible, en le signalant.
- Aucun avertissement de compilation, concurrence stricte activée.
- Journalisation par `os.Logger`, sobre : niveau, contexte, valeur utile. Pas d'emoji.
- Commentaires seulement pour les points non évidents (contournement `MPVolumeView`, épinglage du certificat Hue, limites de cadence).
- Accessibilité : pas de Dynamic Type, volontairement (décision 019 : écran mural lu à distance, échelle fixe, accueil sans défilement) ; libellés VoiceOver sur les commandes, contraste AA, cibles tactiles de 60 pt.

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
7. Notifications iPhone, écrans Bonne nuit, Invité, QR code.
8. Énergie Linky.
9. Signature (date d'expiration), GitHub Actions, source SideStore.

Les lots 3, 4 et 8 sont parallélisables une fois le socle posé. La V2 suit son propre plan : `docs/V2.md`.

## 13. Ce qu'Erki doit fournir

- Adresse IP du pont Hue (ou laisser Bonjour la trouver) et appui sur son bouton au moment de l'appairage.
- Nom du Mac tel qu'il apparaît en AirPlay.
- Projet Supabase sur le bon compte (URL, clé publishable, compte utilisateur).
- Jeton Conso API et numéro PRM Linky, après accord dans l'espace Enedis et activation de la courbe de charge.
- PWA Totem ajoutée à l'écran d'accueil de l'iPhone et appairée.
- SSID et mot de passe du Wi-Fi invités.
- Coordonnées des destinations Waze.
- Équipe de signature Xcode (Apple ID).
- Prise Hue pour le chargeur de l'iPad.
- Pour la V2 : clé API-Sports, clé Tisséo, liste des sites à surveiller, jetons des raccourcis (`share` pour sa copine, `wake` pour les réveils), alarmes « Totem » créées dans l'app Horloge de l'iPhone (`docs/raccourcis.md`, paragraphe 12).
