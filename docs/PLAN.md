# Totem, plan de construction

Version du 7 décembre 2026. État : **validé le 7 décembre 2026 ; V1 fusionnée dans `dev`, V2 en finition sur `v2`** (section 6).

Décisions prises le 7 décembre 2026 :
- Runtime iOS 17.5 installé ; simulateur de référence « Totem iPad 6 (17.5) » (iPad 6e génération, 1024x768 pt) créé.
- Commits en français, Conventional Commits, sans ligne d'attribution.
- Raccourcis iPhone et bouton « Éteindre » des notifications : RPC `security definer` avec jeton dédié (`device_tokens`), aucun secret dans la notification.
- Stockage local en fichiers JSON `Codable` (`docs/decisions/001-stockage-local.md`), pas de SwiftData.

Sources : `docs/CDC.md` (fait foi), `docs/cadrage.md`, résumés de la référence web dans `docs/spec/` (hue, contrats-regles, meteo-agenda, supabase, design). Les sous-agents lisent le CDC, `CLAUDE.md`, ce plan et le résumé `docs/spec/` de leur domaine. Ils ne lisent `reference/web-spec/` que pour lever un doute.

## 0. Environnement constaté

| Élément | État |
| --- | --- |
| Xcode | 26.6 (17F113), Swift 6.3.3, SDK iOS 26.5 |
| xcodegen | 2.49.0, installé par Homebrew pendant l'étape 1 |
| Runtimes simulateur | iOS 17.5 (installé le 7 décembre), 18.2, 26.5 |
| Simulateur de référence | `Totem iPad 6 (17.5)`, format exact de l'iPad mural. `Totem iPad 7 (18.2)` en secours |
| Disque | 19 Go libres après le runtime |
| git | dépôt créé le 7 décembre, branche `dev`, poussée sur GitHub (Erkin0xx/totem, public depuis le 8 décembre) |

Commande de référence :

```bash
xcodegen generate
xcodebuild -scheme Totem -destination 'platform=iOS Simulator,name=Totem iPad 6 (17.5)' test
```


## 1. Choix techniques

- **Swift 6, mode de langage 6** (concurrence stricte complète), deployment target iOS 17.0, iPad seul, paysage seul. Le CDC dit « Swift 5.10 ou plus » : le mode 6 est plus strict, il couvre l'exigence « concurrence stricte, zéro avertissement ».
- **Observation** : chaque service est une classe `@MainActor @Observable` qui implémente un protocole `@MainActor`. Les vues lisent l'état publié, appellent des méthodes `async`. Le travail réseau et le parsing tournent hors du main actor (acteurs ou fonctions `nonisolated` pures).
- **Démo** : chaque service a une implémentation `Demo...` en mémoire, déterministe, avec horloge injectée. Un réglage par service (Live ou Démo). Le simulateur démarre tout en démo. Le conteneur de services reconstruit le service quand on bascule.
- **Horloge** : protocole `Clock` (`now`, `sleep(until:)`), `SystemClock`, `TestClock` manuelle. Fuseau `Europe/Paris` injecté, jamais `TimeZone.current` dans les règles.
- **Tests** : Swift Testing (`import Testing`), sans réseau. Les clients HTTP prennent un `HTTPTransport` injectable (protocole autour de `URLSession.data(for:)`), les tests fournissent des réponses enregistrées.
- **Stockage local** : fichiers JSON `Codable` dans Application Support derrière un protocole `LocalStore`, plutôt que SwiftData. Raison : quelques dizaines d'enregistrements, SwiftData sur iOS 17.0 a des défauts connus et son `ModelContext` non `Sendable` frotte avec la concurrence stricte. Décision à consigner dans `docs/decisions/001-stockage-local.md`.
- **Secrets** : `KeychainStore` (Security framework, `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`). Clés : clé d'application Hue, empreinte du certificat du pont, jeton Conso API, sujet ntfy, mot de passe Wi-Fi invités, code invité. La session Supabase est rangée dans le trousseau par `supabase-swift` lui-même.
- **Navigation** : `ScrollView(.horizontal)` + `LazyHStack` + `.scrollTargetBehavior(.paging)` + `scrollPosition(id:)` (iOS 17), plutôt que `TabView` en style page, pour garder la main sur le chargement des pages. Écrans dédiés en `fullScreenCover` pilotés par un `AppRouter`.
- **Aucune autre dépendance** que `supabase-swift` (épinglée en version exacte dans `project.yml`, ajoutée dès le socle pour qu'aucun lot ne touche `project.yml`).
- **Pas de `UIScreen.main`** (déprécié, donc avertissement) : luminosité via la `UIWindowScene` active.

## 2. Arborescence

```
project.yml                    XcodeGen, versionné
Config/                        Base.xcconfig, Signing.example.xcconfig (Signing.local.xcconfig ignoré)
Totem/
  App/                         TotemApp, ServiceContainer, AppRouter, cycle de vie, Info.plist, Assets
  Core/
    Clock/                     AppClock (nom choisi pour ne pas masquer Swift.Clock), SystemClock ; TestClock dans les tests
    Logging/                   Logger par catégorie
    Storage/                   KeychainStore, LocalStore (JSON), SettingsStore
    Format/                    formats FR (date, heure, durée, température, pourcentage), arrondi façon JS
    Time/                      ZonedTime (Europe/Paris, changements d'heure)
    Models/                    types transverses (ServiceDomain, ServiceMode, HouseMode, RGBColor, Broadcast)
    Networking/                HTTPTransport injectable
    Hue/ Music/ Weather/ Calendar/ Kitchen/ Commands/ Presence/ Supabase/ Energy/ Notifications/
                               modèles, réglages et règles pures de chaque domaine (docs/decisions/002)
  Services/
    Hue/  Music/  AirPlay/  Weather/  Calendar/  Contacts/  Holidays/
    Supabase/  Energy/  Notifications/  Device/  Signing/
    House/                     HouseActions (façade pour Claude et les automatisations)
  Automations/                 moteur, règles horaires, présence, modes
  Features/
    Shell/                     barre de navigation verticale et pager des 8 pages (décision 021), bandeaux
    Home/                      mise en page de l'accueil, assemble les cartes des domaines
    Lights/  Plan/  Music/  Recipes/  Kitchen/  Weather/  Agenda/  Energy/
    HomeReturn/  GoodNight/  Guest/  WifiQR/  Settings/  Sport/
  DesignSystem/                Theme, ThemeStore, jetons, composants partagés
TotemTests/                    un dossier par domaine
supabase/migrations/           0001 à 0006 (0004 réservée, non écrite) et README.md (ordre d'application)
docs/                          CDC, cadrage, PLAN, spec/, decisions/, raccourcis.md, commandes-claude.md
.github/workflows/             CI (lot 9)
```

XcodeGen inclut les dossiers par motif : un nouveau fichier dans un dossier existant ne demande aucune modification de `project.yml`.

## 3. Protocoles des services (fixés par le socle)

Tous `@MainActor`, implémentés par une classe `@Observable` Live et une Démo. Signatures indicatives, le socle les fige dans `Services/<Domaine>/<Domaine>Service.swift`.

| Protocole | État publié | Actions |
| --- | --- | --- |
| `HueService` | `connection` (nonConfigured, connecting, connected, unreachable(message)), `lights`, `rooms`, `zones`, `scenes`, `lastError` | `start()`, `stop()`, `setLight(id, LightPatch)`, `setRoom(id, LightPatch)`, `allOff()`, `activateScene(id)`, `playEffect(lightId, LightEffect)`, `blink(lightId)`, `snapshot(lightIds) -> LightSnapshot`, `restore(LightSnapshot)`, `discoverBridges()`, `pair(host)`, `unpair()` |
| `MusicService` | `authorization`, `nowPlaying` (titre, artiste, pochette?), `isPlaying`, `playlists` | `play()`, `pause()`, `next()`, `previous()`, `playPlaylist(id)` |
| `AirPlayMonitor` | `receiverVisible` (Geneva prête) | `start(receiverName)`, `stop()` |
| `WeatherService` | `snapshot` (actuel avec vent et UV, 24 h, 10 jours, lever et coucher), `nowcast` (pluie dans l'heure), `fetchedAt`, `status` | `refresh(force)` |
| `CalendarService` | `authorization`, `events` (aujourd'hui et demain matin), `calendars` | `events(in:)`, `dayStatuses(in:)`, `setStatus(DayStatus, DateInterval)`, `removeStatus(...)` |
| `ContactsService` | `upcomingBirthdays` | `refresh()` |
| `HolidayService` | | `isHoliday(Date)`, `holidays(year)` (API avec repli sur calcul local) |
| `SupabaseAuthService` | `session` (déconnecté, connecté(email)) | `signIn(email, password)`, `signOut()` |
| `RecipesService` | `recipes`, `shoppingItems` | `addShoppingItems`, `toggle`, `delete`, `generateShoppingList(recipe)` |
| `MessagesService` | `visibleMessages` | |
| `CommandsService` | flux `AsyncStream<RemoteCommand>` des commandes en attente | `complete(id, status, result)` |
| `PresenceService` | `state` (present, absent, inconnu), flux des événements | |
| `EnergyService` | `yesterday` (courbe demi-heure, kWh, coût, Pmax, comparaison J-7), `status` | `refresh()` |
| `NotifierService` (PWA, ntfy en secours) | | `send(PushMessage)` |
| `LocalNotificationService` | | `schedule(id, title, at)`, `cancel(id)` |
| `DeviceService` | `batteryLevel`, `isCharging` | `setBrightness(Double)`, `setIdleTimerDisabled(Bool)` |
| `SigningService` | `expirationDate` | |
| `HouseActions` | | `allOff()`, `activateScene(name, room)`, `setRoom(name, on, brightness)`, `music(MusicAction)`, `activateMode(HouseMode)` |

`HouseActions` est implémenté par `HouseController` (socle), qui compose `HueService`, `MusicService` et un `ModeController`. C'est la seule porte d'entrée des commandes de Claude et des automatisations : elles ne connaissent pas les services un par un.

## 4. Modèles principaux (`Core/Models`)

Rangés par domaine dans `Core/<Domaine>/` (décision 002). `Light`, `Room`, `Zone`, `HueScene`, `LightPatch`, `LightEffect`, `LightSnapshot`, `LampPosition` · `NowPlaying`, `Playlist` · `WeatherSnapshot`, `HourForecast`, `DayForecast`, `RainNowcast` · `CalendarEvent`, `DayStatus` (rtt, cp, jtt, limoges), `Birthday`, `BinReminder` · `Recipe`, `Ingredient`, `RecipeStep`, `ShoppingItem`, `Message`, `RemoteCommand`, `CommandStatus`, `PresenceEvent`, `PresenceState` · `EnergyDay`, `EnergyPoint` · `KitchenTimer` · `HouseMode` (cinema, bonneNuit, invite) · `TotemSettings` (une struct `Codable` par section des Réglages).

Champs, bornes et défauts : ceux des résumés `docs/spec/`, adaptés (accents rétablis, `Date` au lieu de chaînes ISO).

## 5. Lots

Règles de périmètre : `docs/decisions/002-socle-et-perimetres.md` (changements additifs, réglages tolérants, `isLiveAvailable`, cartes d'accueil et vues de Réglages dans le dossier du lot).

Chaque lot : branche `lot/<nom>` depuis `dev`, worktree `../totem-worktrees/<nom>`, simulateur cloné `Totem-<nom>` et `-derivedDataPath` propre, pour que les builds parallèles ne se gênent pas. Le sous-agent ne modifie que son périmètre. S'il lui faut changer un fichier du socle hors de son domaine (protocole d'un autre domaine, `ServiceContainer`, `project.yml`), il s'arrête et me le signale : je fais la modification sur `dev`, il rebase.

Critère de fin commun à tous les lots : build sans avertissement, tests verts sur simulateur iPad, écrans utilisables en démo, commits Conventional Commits sur sa branche, revue par un sous-agent distinct, corrections faites, fusion dans `dev` par moi, build et tests de `dev` verts.

| # | Lot | Exécutant | Vague | Dépend de | Périmètre de fichiers | Critère de fin spécifique |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | Socle | moi | 0 | | tout ce qui n'est pas listé ailleurs, plus les squelettes (protocole, Démo, Live vide, carte d'accueil provisoire, section de Réglages provisoire) de chaque domaine | app lancée en démo sur le simulateur, 6 pages balayables, Réglages complets en squelette, thème Maison, trousseau, horloge, formats FR et ZonedTime testés |
| 2 | Hue | sous-agent Hue | 1 | 1 | `Services/Hue/`, `Core/Hue/`, `Features/Lights/`, `Features/Plan/`, `TotemTests/Hue/` | découverte Bonjour et IP manuelle, appairage, épinglage du certificat, CLIP v2, flux d'événements (parseur SSE testé, reconnexion avec backoff), files 100 ms et 1 s avec fusion, mapping et couleurs testés avec les valeurs de `docs/spec/hue.md`, accueil (pièces, scènes, tout éteindre), page Plan et mode « Placer les lampes » |
| 3 | Son | sous-agent Son | 1 | 1 | `Services/Music/`, `Services/AirPlay/`, `Core/Music/`, `Features/Music/` (dont `CinemaModeHandler`), `TotemTests/Music/` | volume `MPVolumeView` (contournement isolé dans un fichier), `AVRoutePickerView` habillé, pastille Geneva par Bonjour, lecture, playlists en affiches, mode cinéma (snapshot et restauration via `HueService`), visuel de repli, démo complète dans le simulateur |
| 4 | Météo et agenda | sous-agent Météo-Agenda | 1 | 1 | `Services/Weather/`, `Services/Calendar/`, `Services/Contacts/`, `Services/Holidays/`, `Core/Weather/`, `Core/Calendar/`, `Features/Weather/`, `Features/Agenda/`, `TotemTests/Weather/`, `TotemTests/Agenda/` | Open-Meteo (forecast, `minutely_15`, air-quality avec pollens), cache hors ligne avec heure, pluie dans l'heure, page Météo avec mention Open-Meteo, EventKit (agenda du jour, calendrier de sa copine en couleur, statut du jour dans le calendrier « Totem »), jours fériés, anniversaires, poubelles, tests des règles (fenêtres, fériés, changement d'heure) |
| 6 | Supabase et cuisine | sous-agent Supabase-Cuisine | 1 | 1 | `Services/Supabase/` (dont `CommandRunner`), `Core/{Commands,Kitchen,Presence,Supabase}/`, `Features/{Recipes,Kitchen,Supabase}/`, `TotemTests/Supabase/`, `TotemTests/Kitchen/`, `supabase/migrations/`, `docs/commandes-claude.md` | migration écrite (sans projet créé), connexion e-mail et mot de passe, Realtime sur les 5 tables, recettes, mode cuisine, minuteurs parallèles (son, clignotement, notification locale, notification iPhone via protocole : ntfy à l'époque, PWA depuis le lot 10, ntfy seulement en secours), courses, commandes de Claude (liste blanche, expiration 10 min, statut et résultat) exécutées via `HouseActions`, présence tenue à jour |
| 8 | Énergie | sous-agent Énergie | 2 | 1 | `Services/Energy/`, `Core/Energy/`, `Features/Energy/`, `TotemTests/Energy/` | routes Conso API vérifiées dans sa documentation, courbe demi-heure, kWh, coût, Pmax, comparaison J-7, mention « données de la veille », carte d'accueil et écran plein écran |
| 9 | Signature et CI | sous-agent Signature-CI | 2 | 1 | `Services/Signing/`, `Core/Signing/`, `Features/Signing/`, `.github/workflows/`, `scripts/`, `sidestore/` | lecture de `embedded.mobileprovision` testée, date dans les Réglages, bandeau à J-2, workflow GitHub Actions (`.ipa` non signé sur push `main`) et source SideStore JSON, rien de poussé |
| 5 | Automatisations | sous-agent Automatisations | 2 | 2, 4, 6 fusionnés | `Automations/`, `Services/Device/`, `Features/Automations/`, `TotemTests/Automations/` | moteur à la minute sur horloge injectée, lumière du matin, luminosité selon le soleil, écran noir en absence, batterie et prise Hue (alerte si injoignable), écran toujours allumé, réactions d'arrivée et de départ, lampes oubliées, pense-bête ; tests jours fériés, statuts, week-end, changement d'heure |
| 7 | Notifications et écrans dédiés | sous-agent Écrans | 2 | 3, 6 fusionnés | `Services/Notifications/`, `Core/Notifications/`, `Features/{HomeReturn,GoodNight,Guest,WifiQR,Waze,Notifications}/`, `TotemTests/Notifications/`, `docs/raccourcis.md` | ntfy (Title, Priority, Tags, Click, Actions), remplacé par la PWA au lot 10 (décision 008) et gardé seulement en secours ; notifications locales, retour à l'accueil après N min (Veille remplacée, décision 020), Bonne nuit en étapes, Invité avec sortie par code, QR du Wi-Fi par Core Image, boutons Waze, recette des raccourcis iPhone |

Vague 1 : 4 lots en parallèle (2, 3, 4, 6). Vague 2 : 8 et 9 tout de suite, 5 et 7 dès que leurs dépendances sont fusionnées. Je limite à 4 builds simultanés pour ne pas saturer le Mac. Après chaque lot : un sous-agent de revue distinct (lecture au regard du CDC et de `CLAUDE.md`, build et tests relancés, liste d'écarts), correction par le sous-agent du lot, fusion par moi.

Le mode Bonne nuit et le mode Invité (lot 7) et le mode cinéma (lot 3) s'enregistrent auprès du `ModeController` du socle, ce qui permet à `mode.activate` (lot 6) de les appeler sans les connaître.

## 6. Suivi

| Lot | Sous-agent | État | Branche | Fusionnée dans `dev` |
| --- | --- | --- | --- | --- |
| 1 Socle | moi | fait (build sans avertissement, 34 tests verts) | `dev` | sans objet |
| 2 Hue | Hue | fait, relu, fusionné (327 tests verts) | `lot/hue` | oui |
| 3 Son | Son | fait, relu, fusionné (65 tests verts) | `lot/son` | oui (8f44970) |
| 4 Météo et agenda | Météo-Agenda | fait, relu, fusionné (226 tests verts) | `lot/meteo-agenda` | oui |
| 5 Automatisations | Automatisations | fait, relu, fusionné (572 tests verts) | `lot/automatisations` | oui |
| 6 Supabase et cuisine | Supabase-Cuisine | fait, relu, fusionné (141 tests verts) | `lot/supabase-cuisine` | oui |
| 7 Notifications et écrans | Écrans | fait, relu, fusionné (476 tests verts) | `lot/ecrans` | oui |
| 8 Énergie | Énergie | fait, relu, fusionné (387 tests verts) | `lot/energie` | oui |
| 9 Signature et CI | Signature-CI | fait, relu, fusionné (412 tests verts) | `lot/signature` | oui |
| 10 Notifications par PWA (décision 008) | PWA | fait, relu, fusionné (618 tests verts, 13 tests node) | `lot/pwa` | oui |

### V2 (branche `v2`)

Plan et suivi des lots V2-1 à V2-10 : `docs/V2.md`. Viennent ensuite les décisions du 8 décembre (`docs/A-INTEGRER-2026-12-08.md`), traitées en lots D, puis la finition, en lots F. Même méthode que la V1 : un worktree par lot, partant de `v2`, relu par un sous-agent distinct, fusionné dans `v2`. `v2` ne rejoint `dev` que sur demande d'Erki.

| Lot | État | Branche |
| --- | --- | --- |
| Socle V2, V2-1 à V2-10 | faits, relus, fusionnés (détail dans `docs/V2.md`) | `v2`, `lot2/<lot>` |
| D0 Docs ntfy | fusionné | `lot2/docs-ntfy` |
| D1 Socle verre | fusionné (décision 019) | `lot2/verre` |
| D2 Veille retirée | fusionné (décision 020) | `lot2/veille` |
| D3 Navigation et accueil Pont | fusionné (décision 021) | `lot2/nav` |
| D4 Pictos | fusionné | `lot2/pictos` |
| D5 Profils | fusionné (décision 024) | `lot2/profils` |
| D6 Écrans plein écran | fusionné (décision 023) | `lot2/ecrans` |
| D7 Raccourcis iPhone | fusionné (décision 025) | `lot2/raccourcis` |
| D8 Réveils de demain | fusionné (1359 tests, 19 tests PWA ; décision 026) | `lot2/reveils` |
| F1 Finition des croisements | fusionné | `lot2/finition` |
| F2 Finition de l'accueil | fusionné (1379 tests) | `lot2/accueil` |
| F3 Docs à jour | fusionné | `lot2/docs-final` |
| R1 Réglages façon Apple | fait, en attente de revue (1438 tests ; décision 027) | `lot2/reglages` |
| N1 Dock en bas et transitions de page | fait, revu, corrigé, en attente de fusion (1454 tests après fusion de v2 avec P1 et R1 ; décision 028) | `lot2/dock` |
| Finition B, pages (Météo, Trajets, Sport, Recettes, Quotidien, Énergie) | fusionné (1460 tests ; textes sans jargon, échelle typographique, rien de touchable sous la poignée du dock, actions des Courses en haut, deux couleurs d'état par page ; nouveau style partagé `TileButtonStyle`) | `lot2/finition-b` |
| Finition A (Accueil, Plan, Musique, Bonne nuit, Invité, Cheminée, Réveils de demain) | fusionné (1470 tests) | `lot2/finition-a` |
| File Hue | fusionné (1492 tests ; le dernier geste sur une pièce gagne, révision de la décision 004) | `lot2/hue-file` |
| Accueil v3 | fusionné (décision 029) | `lot2/accueil-v3` |
| Agenda 5 jours + Musique | fusionné (1528 tests ; cinq jours glissants sur quatorze, retour sur aujourd'hui après une minute, musique à droite de la bande ; révision de la décision 029) | `lot2/agenda-musique` |
| Volume façon Apple et glissement du dock | fusionné (1541 tests ; curseur de volume à la manière d'Apple sans boutons, suivi relatif ; dock révélé par un glissement depuis le bas, gestes système du bord bas différés ; révisions des décisions 003 et 028) | `lot2/volume-dock` |
| Météo v2 | fusionné (1555 tests, corrections de revue appliquées ; page sans défilement à la manière de l'app Météo : maintenant avec ressenti, pluie toujours présente, 24 heures en bande qui défile sans changer de page, 10 jours à barres de plage neutres, vent, UV, lever et coucher ; air et pollen retirés de l'app ; décision 030) | `lot2/meteo-v2` |
| Plan v2 | fusionné (1591 tests après fusion de la Météo v2 ; vue Pièces : une grande carte par pièce avec interrupteur, curseur vertical, scènes et lampes en tuiles, liste et détail au-delà de trois pièces ; plan dessiné en seconde vue ; « Tout éteindre » dans l'en-tête ; axe du curseur décidé une fois par geste, lanceur de scènes commun avec l'accueil ; décision 031) | `lot2/plan` |
| Finitions Hue | en revue (1612 tests ; curseur d'une pièce partielle sans rallumer ses lampes éteintes, même scène relancée d'ailleurs comptée partie, scène qui ne retire que ce qu'elle règle, prise du chargeur rétablie après le rappel d'une scène, même en échec, sans défaire la règle de charge ; alerte « ne charge pas » après deux relevés ; révision de la décision 004) | `lot2/hue-finitions` |

Hors périmètre : V1 bis (chat), backlog, vélos VélôToulouse (écartés par Erki le 8 décembre). Aucun push sur `main`, aucun projet Supabase créé par les lots.

## 7. Risques

| Risque | Effet | Parade |
| --- | --- | --- |
| Simulateur en 17.5, iPad en 17.7.11 | écarts mineurs possibles | test tôt sur l'iPad |
| Xcode 26.6 et iPad sous 17.7.11 | installation par câble à vérifier | premier essai dès la fin du socle ; repli SideStore avec un `.ipa` |
| Simulateur sans Musique, sans volume réel, sans Bonjour réel vers le pont, sans batterie | ces fonctions ne sont prouvées qu'en démo | liste de tests à faire sur l'iPad à chaque vague |
| `MPVolumeView` piloté par code | astuce non documentée | isolée dans un fichier, repli : curseur système seul |
| Pochette absente en streaming | carte vide | visuel de repli |
| Épinglage du certificat Hue par confiance au premier usage | un pont remplacé est refusé | bouton « Réappairer » qui efface l'empreinte |
| Realtime Supabase coupé après une veille réseau | commandes ou recettes manquées | resynchronisation (lecture des lignes `pending` et récentes) à chaque reconnexion et retour au premier plan |
| Horloge de l'iPad décalée de celle du serveur | expiration des commandes à 10 min faussée | tolérance de 60 s, comparaison sur `created_at` serveur |
| Conso API : routes et conditions à confirmer | lot 8 bloqué | vérification de la documentation en premier ; démo en attendant le consentement Enedis |
| A10, 2 Go | saccades | verre sobre (décision 019) : un seul matériau par carte, jamais animé ni empilé, cartes en aplat dans les contenus qui défilent, repli automatique en aplat (Réduire la transparence, économie d'énergie, chauffe) ; pas de `repeatForever`, une `TimelineView` par minute pour l'heure, listes paresseuses, images redimensionnées |
| Compte gratuit | profil de 7 jours, 3 apps, 10 App ID par semaine | bundle id stable, bandeau J-2 |
| Batterie lue par pas de 5 % | seuils 80 et 30 % approximatifs | hystérésis, documentée |

## 8. Points du CDC jugés faux, contradictoires ou incomplets

1. **`daily_log` n'existe pas dans `0001_init.sql`** de la référence : il faut la créer, pas la « garder ». `meal_ideas` et `food_preferences` non plus, et le cadrage ne leur donne aucune colonne : je ne les crée pas (V2, migration ultérieure).
2. **Raccourcis iPhone et Supabase** : avec la RLS réservée au compte d'Erki, un raccourci ne peut pas insérer dans `presence_events` sans stocker une session (expire en 1 h) ou le mot de passe. Retenu : fonction RPC `record_presence(token, kind, source)` en `security definer`, appelée avec la clé publishable et un jeton dédié dont seule l'empreinte est en base.
3. **Bouton « Éteindre » des lampes oubliées** : ce qui transite par le canal de notification ne doit porter ni clé ni jeton Supabase. Proposition : le bouton ouvre un raccourci iPhone (`shortcuts://run-shortcut?name=...`) qui appelle une RPC `request_all_off(token)` ; aucun secret ne transite par la notification. Avec la PWA (décision 008), l'action s'affiche dans la PWA, qui peut aussi appeler la RPC elle-même.
4. **« Pense-bête : éléments notés pour le jour »** : le CDC ne dit pas où ils sont notés. Proposition : les `messages` visibles ce jour-là, plus « parapluie » si pluie prévue.
5. **Statuts du jour lus où ?** La lumière du matin doit-elle voir un « RTT » posé depuis l'iPhone dans un autre calendrier ? Proposition : titres exacts cherchés dans tous les calendriers de l'iPad sauf celui de sa copine.
6. **Priorité entre écrans** non définie : retenu, Bonne nuit > Invité > écrans ouverts à la main > pages (la Veille est remplacée par le retour à l'accueil, décision 020). L'écran noir d'absence ferme les écrans ouverts à la main ; il ne s'applique ni pendant Bonne nuit ni en mode Invité.
7. **Jours fériés** : l'API seule laisse la lumière du matin sans réponse hors ligne. Proposition : API comme source, calcul local (Pâques et dates fixes) en repli, testé.
8. **Ordre des pages** : le cadrage met Sport en 5 et Météo en 6, le CDC l'inverse. Le CDC fait foi. Idem pour l'énergie sur l'accueil (V1 au CDC, V2 au cadrage) et l'étape « réveil » de Bonne nuit (retirée au CDC).
9. **Swift 5.10** : je compile en mode Swift 6, plus strict, ce qui satisfait l'exigence de concurrence stricte.
10. **« Lampes oubliées »** : Totem éteint tout lui-même au départ, la notification ne sert donc que si l'extinction échoue ou si une lampe est rallumée ensuite. Vérification 2 min après le départ, sur l'état du flux d'événements.
11. **`UIScreen.main.brightness`** cité au CDC est déprécié depuis iOS 16 : il produirait un avertissement. Remplacé par l'écran de la `UIWindowScene`.
12. **Référence web incomplète** pour la pluie dans l'heure, les pollens, les icônes météo, le regroupement « aujourd'hui / demain matin » et la génération de la liste de courses (dédoublonnage, fusion des quantités) : ces règles sont à concevoir, pas à porter. Je les fixerai dans les briefs des lots 4 et 6.
13. **Commits** : conflit entre le `CLAUDE.md` du projet (français) et les consignes globales (anglais), tranché : français.

## 9. Ce qu'Erki devra tester sur l'iPad (cumulé au fil des vagues)

État au 8 décembre 2026 : la V1 (lots 1 à 10) est fusionnée dans `dev` ; la V2 (lots V2-1 à V2-10, D0 à D8) est fusionnée dans `v2`, 1359 tests Swift et 19 tests de la PWA verts au dernier lot fusionné (D8). Tout tourne en démo dans le simulateur. Rien n'a été exécuté contre un vrai service. Ce qui reste à vérifier pour la V2 est noté dans chaque décision (016, 018, 025, 026 notamment) et dans `docs/raccourcis.md`, paragraphes 11 et 12.

### À fournir ou décider

- Projet Supabase sur le bon compte, migrations appliquées dans l'ordre de `supabase/migrations/README.md` (0001, 0002, 0003, 0005, 0006), membre ajouté, jetons des raccourcis `presence`, `all_off`, `share` et `wake` (empreintes seules en base).
- Jeton Conso API, PRM, collecte horaire activée chez Enedis.
- PWA Totem ajoutée à l'écran d'accueil de l'iPhone et appairée (`docs/notifications-iphone.md`).
- Wi-Fi invités (SSID, mot de passe), code de sortie du mode Invité, scènes invitées, lampe de chevet, destinations Waze.
- Dans les Réglages : prise du chargeur, pièce du matin, pièces d'arrivée, calendrier de sa copine, nom du récepteur AirPlay.

### Installation

1. Xcode 26.6 vers l'iPad sous 17.7 par câble ; sinon `.ipa` par SideStore. Pour la borne, installer et renouveler par SideStore uniquement.
2. Réglages > Signature : date d'expiration lue dans le profil.
3. Accès guidé activé pour le mode Invité (docs/raccourcis.md §9).

### Hue (décision 004)

- Appairage par Bonjour et bouton du pont, invite « réseau local » d'iOS, connexion HTTPS sans erreur ATS.
- Pièce allumée en moins de 500 ms ; changement fait dans l'app Hue visible sans rien toucher.
- Pont débranché puis rebranché, retour de veille : reprise seule.
- « Tout éteindre » et extinction d'une pièce sans couper la prise du chargeur ; allumer sa pièce ne la rallume pas.
- « Tout allumer » et « Tout éteindre » : interrupteurs ou curseurs de pièce qui répondent aussitôt, lampes qui suivent sans commande perdue (une seconde par pièce, 150 ms entre deux pièces, lampe par lampe quand c'est plus court, lot Finition A) ; une pièce éteinte à son interrupteur ou curseur de pièce pendant « Tout allumer » reste éteinte.
- Le dernier geste gagne (lot File Hue) : interrupteur puis mode, mode puis interrupteur, pièce puis lampe du Plan en moins d'une seconde ; l'état final est celui du dernier geste, sans délai gênant.
- Effets, glisser des lampes sur le Plan sans tourner la page.
- Plan v2 (décision 031) : curseur vertical d'une pièce au doigt sans tourner la page, appui long sur une tuile sans basculer la lampe, VoiceOver sur les cartes.

### Son

- Lecture, volume par les crans, sortie AirPlay vers le récepteur, pochettes, mode cinéma.

### Météo, agenda, contacts

- Autorisations Calendriers et Contacts, refus compris.
- Calendrier « Totem » créé dans iCloud, statut posé visible sur l'iPhone puis retiré.
- Anniversaires sans année, 29 février.

### Supabase et cuisine

- Connexion, session gardée après relancement ; recette insérée à la main visible aussitôt.
- Commande `all.off` passée à `done`, commande de plus de 10 min à `expired`.
- Wi-Fi coupé puis rétabli : resynchronisation.
- Minuteur : son avec la musique en cours, clignotement de la cuisine, notification locale Totem en arrière-plan.

### Notifications et écrans

- « Envoyer un test » vers la PWA ; « Lampes oubliées » : la notification ouvre la PWA, dont l'action « Éteindre » ouvre le raccourci (avec confirmation).
- Raccourcis de présence (`record_presence`) par Wi-Fi, localisation ou CarPlay.
- Retour à l'accueil après N minutes sans toucher (décision 020), pas pendant une saisie ; Bonne nuit (fondu, chevet, luminosité 0, réveil bref, fin à 7:00) ; Invité (QR scanné par un iPhone et un Android, sortie par code).
- Lien Waze ouvert sur l'iPhone.

### Automatisations

- Chambre allumée à 8:40 un jour de bureau, éteinte à 9:10 ; rien un jour de RTT posé depuis l'iPhone.
- Luminosité qui suit le soleil, une fois allumée dans Réglages, Écran et style (coupée par défaut et coupée une fois à la mise à jour, décision 027) ; écran toujours allumé.
- Départ : tout éteint sauf la prise, écran noir ; arrivée après le coucher : salon et entrée allumés.
- Charge : coupure à 80 %, remise à 30 %, alerte si la prise ne répond pas.

### Énergie (décision 005)

- Saisir jeton et PRM, appuyer une seule fois sur « Tester » ; le lendemain après 8 h 10, carte à jour seule. Ne pas multiplier les essais (blocage d'IP).
