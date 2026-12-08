# 009 Sport : F1 par Jolpica, rugby par API-Sports sous budget compté

Date : 8 décembre 2026. Statut : adoptée (lot V2-2).

## Contexte

La page Sport suit la F1 (calendrier, compte à rebours, classements, résultats) et le rugby du Stade toulousain et de l'UBB (calendrier, scores en direct, classement du Top 14), avec un encart sur l'accueil. Aucun serveur. Jolpica, successeur d'Ergast, sert la F1 sans clé (4 requêtes par seconde, 500 par heure). Pour le rugby, la seule source gratuite exploitable est API-Sports Rugby : clé gratuite, 100 requêtes par jour remises à zéro à minuit UTC, pas de route « en direct ». Leur documentation est derrière une protection anti-robots : les formats viennent de réponses réelles archivées par un SDK et d'une réponse réelle sans clé.

## Décisions

1. **Un service, deux clients** (`LiveSportService`, `JolpicaClient`, `ApiSportsClient`) derrière le protocole `SportService`, avec une démo. La clé API-Sports est dans le trousseau, saisie dans Réglages, Sport ; sans elle, la F1 marche seule.
2. **Rien n'est appelé sans regard** : `SportAttention` vaut `none` hors accueil et page Sport, et aussi en économiseur, noir, bonne nuit ou absence. L'accueil ne demande que ce que montre l'encart (calendriers, score en direct) ; la page Sport demande aussi classements et résultats.
3. **Planification pure** dans `Core/Sport/SportFetchPlanner` : le service réévalue chaque minute sans appel, le plan décide. Calendriers et classements une fois par jour (nouvel essai après 2 h en cas d'échec). Résultats et classements F1 cherchés 2 h 30 après la course (1 h 30 après les qualifications), puis toutes les 30 min pendant 48 h tant qu'ils ne sont pas publiés. Saison finie : la saison suivante est cherchée une fois par jour.
4. **Budget API-Sports compté avant l'appel** dans le stockage local (`ApiSportsLedger`) : un redémarrage ou deux instances ne dépassent pas le quota. Plafond à 85 (marge de 15) ; les appels de routine s'arrêtent à 45 pour garder le reste au direct. Le compteur suit le jour UTC, pas le jour de Paris, et une horloge qui recule ne rend pas le budget. La consommation annoncée par API-Sports (en-tête ou route `status`) l'emporte si elle est plus haute.
5. **Direct adaptatif** : un match suivi est relu toutes les 5 min pendant 2 h 30 après le coup d'envoi, intervalle allongé si le budget restant ne couvre pas la fin de tous les matchs en cours ; au-delà et jusqu'à 4 h, toutes les 30 min tant que l'API ne le dit pas terminé. Le classement du Top 14 est relu une fois, 2 h après un match suivi.
6. **Erreurs qui ne se règlent pas en réessayant** : clé refusée ou offre insuffisante arrêtent les appels API-Sports jusqu'à un changement de clé (le compte du jour reste) ou jusqu'au jour UTC suivant, qui fait une nouvelle tentative : une par jour au plus tant que l'erreur dure. Quota épuisé côté API-Sports : arrêt jusqu'à minuit UTC. L'offre insuffisante ne touche que le rugby : la F1 reste normale, le service passe en état dégradé (pas indisponible) et les Réglages disent que l'offre gratuite ne couvre pas la saison en cours. Le bouton « Tester » appelle `status`, compté comme les autres.
7. **Cache local** (`SportCache`) : la page s'affiche hors ligne et un redémarrage ne relance pas les appels faits. Un champ illisible est ignoré sans perdre le reste. Matchs gardés 60 jours.
8. **Repères fixes** : Stade toulousain 107, UBB 96, Top 14 16 (identifiants stables d'API-Sports). Saison API-Sports = année de début, coupure au 1er juillet. Noms français des équipes et des Grands Prix tenus dans l'app (la réponse `standings` tronque parfois les noms, « Lousa » pour Toulouse).

## Conséquences

- Hors match, quelques appels API-Sports par jour (deux équipes, le classement) ; un soir de match, une quarantaine au plus (30 pour le direct, le reste en prolongation et routine).
- Pas de chrono F1 en direct : Jolpica ne publie que calendriers et résultats ; l'accueil montre la séance en cours, pas les positions.
- À vérifier avec la vraie clé d'Erki : que l'offre gratuite couvre la saison en cours (sinon le message d'offre s'affiche dans Réglages et le rugby se met en pause, avec un essai par jour) et l'en-tête `x-ratelimit-requests-remaining`.
- Si Jolpica baisse ses limites sans jeton, rien à changer : on reste à quelques appels par jour, espacés de 300 ms.
