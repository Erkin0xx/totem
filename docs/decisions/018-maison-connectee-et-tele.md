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

1. **Scène d'écran externe** : `TotemAppDelegate` (par `@UIApplicationDelegateAdaptor`) répond à `configurationForConnecting` ; pour le rôle `windowExternalDisplayNonInteractive` (iOS 16 et plus), il donne `ExternalDisplaySceneDelegate`, qui pose une fenêtre avec `ExternalDisplayView`. Pour la scène de l'iPad, la configuration est rendue sans délégué et SwiftUI garde la sienne : `WindowGroup`, paysage seul et `UIApplicationSupportsMultipleScenes: false` sont inchangés. Les services passent de `TotemApp` au délégué d'app, seul objet que la scène de la télé peut retrouver.
2. **Contenu** (`TVRules.content`, pur) : réglage coupé, rien ; Bonne nuit, écran noir ; maison vide ou écran noir d'absence, écran noir, sauf en mode Invité (des gens sont là) ; cheminée, feu de bois en plein écran (même `FireAnimation` que l'iPad, 15 images par seconde) ; mode cuisine, l'étape affichée sur l'iPad en grand et les minuteurs (jamais en mode Invité) ; match suivi en direct, le score (deux au plus) ; sinon fond noir, horloge, météo en pictos (température, maximum, minimum) et lueur fixe du moment de la journée, heure du coucher le soir.
3. **Mode Invité** : aucune donnée personnelle sur la télé. « Bienvenue » remplace la date ; pas de recette ; ni agenda, ni messages, ni photo nulle part sur la télé.
4. **Sobriété** : une seule vue, non interactive, sans carte, vidéo, flou ni matériau animé ; `TimelineView` à la minute, au plus 30 images par seconde (`TVRules.minimumFrameInterval`, vérifié par un test). Dessinée pour 1920 x 1080 points et ramenée à la taille de l'écran relié.
5. **Réglage** « Afficher Totem sur la télé » (par défaut oui) : coupé, la fenêtre de la télé est masquée et iOS doit rendre la recopie de l'iPad. Décodage tolérant comme les autres réglages.

## Écarts

- **Pas de photos** : aucune source de photos n'existe dans Totem et PhotoKit demanderait un accès de plus et de la mémoire ; la vue de repos montre l'ambiance du moment.
- **Score du match** : la télé lit le cache du domaine Sport, qui ne se rafraîchit que quand l'accueil ou la page Sport sont regardés sur l'iPad (règle d'économie du lot Sport). L'iPad reste en général sur l'accueil, mais un score peut prendre du retard si une autre page est ouverte.

## À vérifier sur l'iPad

- Recopie AirPlay vers l'Apple TV : la scène non interactive s'ouvre bien, la télé montre la vue de Totem et non une copie, l'iPad reste en paysage. Non testé dans le simulateur (le menu I/O > External Displays n'était pas pilotable ici) : seul le rendu de la vue l'a été, en 1920 x 1080.
- Réglage coupé pendant la recopie : la fenêtre masquée rend-elle bien la recopie de l'iPad ?
- Charge de l'A10 avec le feu dessiné deux fois (iPad et télé).

## Conséquences

- Pour activer HomeKit un jour : SideStore doit savoir activer HomeKit sur un compte gratuit, ou Totem doit être installé autrement. Alors : ajouter l'entitlement `com.apple.developer.homekit`, passer `isLiveAvailable` à `true`, vérifier sur l'iPad la demande d'accès et les valeurs.
- La température des HomePod reste hors de portée (cadrage) : HomeKit ne l'expose pas.
