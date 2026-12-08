# 018 Maison connectée et télé : HomeKit en démo, Totem sur l'écran externe

Date : 8 décembre 2026. Statut : adoptée (lot V2-10).

## Contexte

Le cadrage prévoit un socle HomeKit (lire en fond tout accessoire de l'app Maison, Hue restant piloté en direct) et Totem sur la télé : une vue propre sur l'Apple TV quand l'iPad la recopie en AirPlay. Totem est signé par SideStore avec un compte gratuit et installé seulement par SideStore (décision 006).

## HomeKit : vérification

Sources lues le 8 décembre 2026 :

1. **Apple, « Supported capabilities (iOS) »** (developer.apple.com/help/account/reference/supported-capabilities-ios) : HomeKit est coché dans les trois colonnes, dont « Apple Developer », le compte gratuit. Une app signée par Xcode avec une équipe personnelle peut donc lire la maison.
2. **SideSign** (`SideStore/SideSign`, branche principale, dernier commit 752d1ef du 13 octobre 2026) :
   - `Sources/Models/Feature.swift` : `freeFeatures` ne contient que `appGroups` et `interAppAudio`, et `Feature(entitlement:)` n'a aucune entrée pour HomeKit.
   - `Sources/Models/Entitlement.swift` : `homeKit` (`com.apple.developer.homekit`) n'est que dans `paidEntitlements` ; `freeEntitlements` se limite à App Groups, Inter-App Audio, `get-task-allow`, les limites mémoire, l'équipe, le trousseau et l'identifiant d'app. `Team.allowedEntitlements` renvoie `freeEntitlements` pour une équipe gratuite.
3. **SideStore** (branche `develop`, commit 6133825 du 6 décembre 2026), `SideStore/Core/Operations/PipelineOperations/FetchProvisioningProfilesOperation.swift`, `updateFeatures` : seules les capacités qui ont un `ALTFeature` et que l'équipe autorise sont activées sur l'identifiant d'app ; les autres sont journalisées comme « Dropped non-applicable features ».
4. **AltSign** : `rileytestut/AltSign`, `AltSign/Capabilities/ALTCapabilities.m`, ne connaît que App Groups, Inter-App Audio et Game Center. Le portage de SideStore (`SideStore/AltSign`, `Sources/ALTCapabilities.swift`, branche `develop`) a la même table, et `ALTFreeDeveloperCanUseEntitlement` refuse tout ce qui n'est pas App Groups, Inter-App Audio, `get-task-allow`, limite mémoire, équipe, trousseau, identifiant d'app.
5. **Notre CI** (décision 006) archive sans signature (`CODE_SIGNING_ALLOWED=NO`) : aucun entitlement n'est embarqué dans l'`.ipa`.

Aucun retour public d'une app installée par SideStore qui lirait HomeKit n'a été trouvé, dans un sens ou dans l'autre. Conclusion tirée du code, pas d'un essai sur l'iPad : le profil fabriqué par SideStore ne contient pas HomeKit, et sans l'entitlement `HMHomeManager` ne rend rien. Même cas que HealthKit (décision 016).

## Décisions

1. **Maison connectée en démo** : domaine `homeKit` (« Maison connectée »), `HomeKitServiceFactory.isLiveAvailable = false`. Aucun entitlement dans `project.yml`. Seule `NSHomeKitUsageDescription` est ajoutée : elle n'est lue qu'au premier accès à HomeKit, sans effet tant que rien ne l'appelle.
2. **Lecture prête, jamais appelée** : `LiveHomeKitService` crée `HMHomeManager` à la première lecture, prend la première maison, relit les caractéristiques suivies (température, consigne, humidité, CO₂, qualité de l'air, marche, contact, mouvement, pile) et refait la liste une fois les réponses reçues. Aucune écriture, aucune scène, aucune action automatique. Les rappels HomeKit arrivent hors de la file principale : fermetures `@Sendable` qui repassent par le `MainActor`. Compilé, non vérifié sur appareil.
3. **Règles pures** (`HomeKitRules`) : valeurs brutes lues avec tolérance (nombre, booléen, texte) et bornées par grandeur, une grandeur par nature, nature principale d'un accessoire (thermostat, prise, lampe, capteur), pièces triées avec « Sans pièce » à la fin, résumé en français, accessoire à regarder (injoignable, pile faible).
4. **Réglages** : section « Maison connectée », liste par pièce, lue à l'ouverture de la section seulement.

## Télé

1. **Scène d'écran externe** : la première version passait par `configurationForConnecting` et un délégué de scène. La relecture a montré dans le simulateur (écran externe 1080p) que le délégué interne de SwiftUI ne relaie pas cet appel : la scène `windowExternalDisplayNonInteractive` arrivait sans délégué ni fenêtre. Désormais `ExternalDisplayHost`, créé par `TotemAppDelegate` au lancement, écoute `UIScene.willConnectNotification` et `didDisconnectNotification`, parcourt une fois `connectedScenes`, et pose lui-même `UIWindow(windowScene:)` avec `ExternalDisplayView` sur la scène de ce rôle (iOS 16 et plus). La scène de l'iPad reste entièrement celle de SwiftUI : `WindowGroup`, paysage seul et `UIApplicationSupportsMultipleScenes: false` sont inchangés. Les services passent de `TotemApp` au délégué d'app, qui les donne à l'hôte de la télé.
2. **Contenu** (`TVRules.content`, pur) : réglage coupé, rien ; Bonne nuit, écran noir ; voile noir d'absence baissé, écran noir, sauf en mode Invité (le voile est sous l'écran Invité). La seule présence « absent » ne suffit pas : quelqu'un peut être là et avoir levé le voile d'un toucher. Ensuite : cheminée, feu de bois en plein écran (même `FireAnimation` que l'iPad, 15 images par seconde, foyer à la même échelle que sur l'iPad) ; mode cuisine, l'étape affichée sur l'iPad en grand et les minuteurs (jamais en mode Invité) ; match suivi en direct, le score (deux au plus) ; sinon horloge, météo en pictos (température, maximum, minimum), lueur fixe du moment de la journée, heure du coucher le soir et minuteurs en cours.
3. **Mode Invité** : aucune donnée personnelle sur la télé. « Bienvenue » remplace la date ; ni recette, ni minuteurs (leurs noms viennent des recettes), ni agenda, ni messages, ni photo.
4. **Sobriété** : une seule vue, non interactive, sans carte, vidéo, flou ni matériau animé ; `TimelineView` à la minute (à la seconde pour les minuteurs), feu à 15 images par seconde. Quand la télé montre le feu, l'écran Cheminée de l'iPad fige le sien (`ExternalDisplayController.isShowingFireplace`) : un seul `Canvas` animé à la fois. Dessinée pour 1920 x 1080 points et ramenée à la taille de l'écran relié. Couleurs du thème courant (`services.theme`), comme le reste de l'app.
5. **Réglage** « Afficher Totem sur la télé » (par défaut oui) : coupé, aucune fenêtre n'existe sur la scène de la télé ; elle est créée quand le réglage repasse à oui et libérée quand on le coupe, pour que iOS reprenne la recopie de l'iPad. Décodage tolérant comme les autres réglages.

## Écarts

- **Pas de photos** : aucune source de photos n'existe dans Totem et PhotoKit demanderait un accès de plus et de la mémoire ; la vue de repos montre l'ambiance du moment.
- **Score du match** : la télé lit le cache du domaine Sport, qui ne se rafraîchit que quand l'accueil ou la page Sport sont regardés sur l'iPad (règle d'économie du lot Sport). L'iPad reste en général sur l'accueil, mais un score peut prendre du retard si une autre page est ouverte.

## À vérifier

- Dans le simulateur, puis sur l'iPad en recopie AirPlay vers l'Apple TV : la fenêtre de l'hôte apparaît bien sur la scène externe, la télé montre la vue de Totem et non une copie, l'iPad reste en paysage. La correction n'a pas pu être capturée ici : la session du Mac était verrouillée, le simulateur n'ouvrait aucune fenêtre et l'écran externe n'avait pas de surface (`simctl io ... --display=external` : « Timeout waiting for screen surfaces »). Le rendu de la vue a été vérifié en 1920 x 1080 dans chaque état par `ImageRenderer`.
- Réglage coupé pendant la recopie : sans fenêtre, iOS rend-il bien la recopie de l'iPad ?

## Conséquences

- Pour activer HomeKit un jour : SideStore doit savoir activer HomeKit sur un compte gratuit, ou Totem doit être installé autrement. Alors : ajouter l'entitlement `com.apple.developer.homekit`, passer `isLiveAvailable` à `true`, vérifier sur l'iPad la demande d'accès et les valeurs.
- La température des HomePod reste hors de portée (cadrage) : HomeKit ne l'expose pas.
