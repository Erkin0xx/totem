# 010 Trajets : Tisséo en direct, rafraîchi seulement à l'écran, trafic par MapKit

Date : 8 décembre 2026. Statut : adoptée.

## Contexte

La page Trajets et sa carte d'accueil montrent les prochains passages à un ou deux arrêts Tisséo, les perturbations des lignes concernées, une carte du trafic et les temps de trajet vers les destinations Waze. Aucun serveur, compte développeur gratuit, iPad A10. La documentation développeur Tisséo v2 (mars 2022, relue le 8 décembre 2026 ; data.gouv.fr annonce la v2.1 avec les mêmes services) ne publie pas de quota mais dit surveiller l'usage par clé et pouvoir le rendre payant au-delà de certains seuils. Sans clé, l'API répond 401 « No key provided ».

## Décisions

1. **Appels** : `GET https://api.tisseo.fr/v2/<service>.json?...&key=<clé>`, isolés dans `TisseoClient`. Passages : `stops_schedules` avec `stopsList` (un élément `SA`, ou `SA|ligne|SA_terminus` par couple choisi), `timetableByArea=1`, `number=3` : un seul appel pour les deux arrêts, regroupé par couple ligne et direction. Recherche d'arrêt : `places` avec `displayOnlyStopAreas=1` (3 caractères au moins). Lignes et directions d'un arrêt : `stops_schedules` avec `stopAreaId` et `number=1`. Perturbations : `messages`, filtrées sur les lignes suivies, plus les messages globaux importants.
2. **Rafraîchissement piloté par l'écran** : le service n'a pas de minuterie. La page Trajets et la carte d'accueil lancent une boucle (`refreshesTransit(on:)`) tant qu'elles sont réellement affichées : page courante, app active, sans Veille, Bonne nuit, Invité, Réglages ni écran noir d'absence (`TransitPolicy.isVisible`). `refresh` décide seul : passages toutes les 30 à 60 s (45 par défaut) sur la page, toutes les 2 min pour la carte d'accueil, sans repasser avant `expirationDate` sauf au-delà de 2 min ; messages toutes les 5 min ; retrait de 1, 2, 4 puis 8 min après un échec. Actualiser touché pendant un appel relance un seul tour à la fin. Les Réglages n'appellent jamais Tisséo pour se mettre à jour : ils appellent `reconfigure()`, sans réseau, et la vue affichée fait l'appel suivant ; seuls Tester, la recherche d'arrêt et la liste des lignes d'un arrêt, gestes explicites, appellent l'API.
3. **Budget** : 1 500 appels par jour au plus, recherches et bouton Tester compris, compteur persistant relu et enregistré avant chaque appel (sans enregistrement, pas d'appel). Une clé refusée (401, 403) n'est plus utilisée tant qu'elle n'a pas changé.
4. **Temps réel** : `realTime` est lu tel quel (0/1, yes/no). D'après la documentation, le métro est cadencé à la fréquence et n'est jamais en temps réel : l'écran l'affiche « théorique », par couple et non par passage.
5. **Démo** : réseau factice (Arènes, Jean Jaurès...) aux identifiants `stop_area:demo-...`, jamais envoyés à Tisséo ; en Réel, seuls les identifiants Tisséo comptent.
6. **Trafic** : carte SwiftUI `Map` en style standard avec trafic, centrée sur les coordonnées météo, créée seulement quand la page est à l'écran (mémoire de l'A10). Temps de trajet par `MKDirections.calculateETA` (départ maintenant, trafic compris), un tour toutes les 10 min au plus, page affichée seulement, 6 destinations au plus. Une destination tentée en vain compte comme tentée ; après un tour en échec, reprise après 2, puis 5, puis 10 min. Le calcul s'annule avec la tâche de la page (`MKDirections.cancel()`). Toucher une destination réutilise l'envoi Waze vers l'iPhone.
7. **Domaine** : un domaine `trips` (Réel ou Démo) porte les deux services, `TransitService` et `TravelTimeService`. Clé Tisséo dans le trousseau (`trips.tisseoKey`).

## Conséquences

- Ne jamais appeler Tisséo hors de `LiveTransitService` (compteur et clé refusée).
- La carte d'accueil reste cachée tant que la clé ou l'arrêt manque.
- À vérifier avec une vraie clé : enveloppe exacte de `stopAreas` et de `placesList` (les deux formes plausibles sont lues), présence de `expirationDate` sur `stops_schedules`, comportement de `stopsList` avec un filtre ligne et terminus.
- À vérifier sur l'iPad : fluidité de la carte avec le trafic sur l'A10, limites de MapKit avec un compte gratuit.
