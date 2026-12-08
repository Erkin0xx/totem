# 016 Santé et repas : HealthKit en démo, idées repas, calories et favorites

Date : 8 décembre 2026. Statut : adoptée.

## Contexte

Le lot V2-5 ajoute les pas et calories du jour (Santé, où Yazio écrit les nutriments et où l'iPhone synchronise ses données par iCloud), les calories des recettes, les idées repas proposées par Claude et les recettes favorites. Totem est signé par SideStore avec un compte gratuit et installé seulement par SideStore (décision 006). Aucun projet Supabase n'existe encore.

## HealthKit : vérification

Sources lues le 8 décembre 2026 :

1. **Apple, « Supported capabilities (iOS) »** (developer.apple.com/help/account/reference/supported-capabilities-ios) : HealthKit est coché dans la colonne « Apple Developer », le compte gratuit. Une app signée par Xcode avec une équipe personnelle peut donc lire Santé.
2. **SideStore** : le signataire utilisé par SideStore (`SideStore/SideSign`, `Sources/Models/Feature.swift`, branche principale, dernier commit du 13 octobre 2026) ne connaît que `appGroups` et `interAppAudio` pour une équipe gratuite (`freeFeatures`), et `Feature(entitlement:)` n'a aucune entrée pour `com.apple.developer.healthkit`. `FetchProvisioningProfilesOperation.updateFeatures` (SideStore, branche `develop`) n'active sur l'identifiant d'app que ces capacités-là. Le profil de provisionnement fabriqué par SideStore ne contient donc pas HealthKit, et l'app ne reçoit pas l'entitlement.
3. **Notre CI** (décision 006) archive sans signature (`CODE_SIGNING_ALLOWED=NO`) : aucun entitlement n'est même embarqué dans l'`.ipa` ; SideStore ne pourrait de toute façon rien relire.

Lecture du code, pas essai sur l'iPad : aucun retour public d'une app SideStore qui lirait Santé n'a été trouvé, dans un sens ou dans l'autre. Sans l'entitlement, `requestAuthorization` échoue (« Missing com.apple.developer.healthkit entitlement »).

## Décisions

1. **Santé reste en démo** : domaine `health` (« Santé ») avec `HealthServiceFactory.isLiveAvailable = false`. Aucun entitlement ajouté à `project.yml` : il ne servirait à rien avec SideStore et pourrait gêner la signature. Seule la clé `NSHealthShareUsageDescription` est ajoutée à l'Info.plist, sans effet tant que l'entitlement manque.
2. **Lecture prête** : `HealthDataService` lit les sommes par jour de trois mesures (pas, `dietaryEnergyConsumed`, `activeEnergyBurned`) du lundi à aujourd'hui, en une requête de collection par mesure (trois lectures, pas une par jour), jours civils à Paris (23 ou 25 h aux changements d'heure). La source est un `HealthDataProvider` : `HealthKitProvider` (`HKStatisticsCollectionQueryDescriptor` en somme cumulée, qui fusionnent iPhone et montre sans double compte), `DemoHealthProvider` (valeurs par jour de semaine, journée qui se remplit avec l'heure), un faux dans les tests. `HealthKitProvider` compile mais n'est pas joignable ; non vérifié sur appareil.
3. **Économie** : lecture locale toutes les 10 minutes au plus, et au changement de jour, seulement quand la carte d'accueil ou une recette est regardée (premier plan, pas de Veille, Bonne nuit, écran noir, absence ni écran par-dessus). Après un échec, pas de nouvelle tentative avant 10 minutes.
4. **Mode Invité** : `HomeHealthCard` ne s'affiche pas et ne lit rien en mode Invité (`HealthPolicy`), et la recette n'affiche pas le total du jour. L'écran Invité recouvre déjà l'accueil ; la règle tient même s'il changeait.
5. **Calories des recettes** : `kcal_per_serving` et `kcal_total`, facultatifs, l'un complété par l'autre avec `servings` (`RecipeCalories`). Une valeur illisible ou hors bornes est ignorée, la recette reste. Affichées sur la recette, dans le mode cuisine, et à côté du total consommé du jour.
6. **Favorites** : colonne `recipes.is_favorite`, étoile sur la recette, filtre « Favorites » dans l'en-tête de la page Recettes. Aucune règle d'expiration n'existe ; pour qu'aucune ne puisse les toucher, un trigger `before delete` ignore la suppression d'une favorite (avec une notice qui le dit), et Totem lit toujours toutes les favorites en plus des 100 recettes récentes.
7. **Idées repas** : tables `meal_ideas` et `food_preferences`, RLS réservée aux membres comme 0001, temps réel. Une idée naît `proposed` (trigger), `responded_at` est posé par la base. Accepter : recette créée si Claude a donné les étapes et qu'on le veut (avec l'id de l'idée, pour qu'une acceptation interrompue puis relancée ne crée pas de doublon), puis courses avec la règle de dédoublonnage existante, puis statut (seulement si l'idée est encore `proposed`). Refuser : raison facultative en un toucher ; « Je n'aime pas ce plat » et « Un ingrédient ne me plaît pas » deviennent des `dislike`, « Trop long » et « Trop calorique » des `note`, les raisons passagères ne deviennent rien. Une préférence déjà connue (sans casse ni accents) n'est pas réécrite. Côté base, une colonne générée `value_key` (`lower(btrim(value))`) porte une contrainte unique avec `kind` : Totem écrit par `upsert` qui ignore un doublon (`on_conflict=kind,value_key`), et une erreur 23505 compte comme un succès.
8. **Lecture séparée** : favorites, idées et préférences sont lues après les recettes et les courses, dans une requête à part. Si la migration 0002 manque, les recettes s'affichent toujours, avec « Idées repas indisponibles ». Le temps réel ouvre un canal par migration (`SupabaseRealtime.channels` : `totem` pour 0001, `totem-repas` pour 0002), pour qu'une table absente ne coupe que son canal ; une migration future (0003, 0005) ajoute le sien sans toucher aux autres, et seul `totem` dit si le temps réel est connecté.

## Conséquences

- Pour activer Santé un jour : SideStore (ou SideSign) doit savoir activer HealthKit sur un compte gratuit, ou Totem doit être installé autrement (Xcode, équipe personnelle, ce qui contredit la décision 006). Alors : ajouter l'entitlement `com.apple.developer.healthkit`, passer `isLiveAvailable` à `true`, vérifier sur l'iPad la demande d'accès et les sommes.
- À vérifier sur l'iPad le jour où Santé est actif : que Yazio écrit bien `dietaryEnergyConsumed` dans Santé de l'iPhone et que la synchronisation iCloud la porte jusqu'à l'iPad.
- Le contrat d'écriture pour Claude est dans `docs/commandes-claude.md`.
