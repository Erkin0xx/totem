# 005 Énergie : Conso API et budget d'appels

Date : 7 décembre 2026. Statut : adoptée.

## Contexte

Totem lit la consommation Linky par Conso API (conso.boris.sh), qui relaie Enedis. Enedis a coupé l'ancienne API le 26 novembre 2026 : les routes `daily_consumption` et `consumption_load_curve` répondent 404. La documentation demande une requête par jour et par compteur (2 ou 3 au plus, reprises comprises), hors heure ronde, et bloque l'IP sans recours, pendant des mois, en cas d'abus. Elle cite comme causes les essais répétés avant publication des données et les synchronisations répétées après un redémarrage. Totem tourne en permanence sur l'IP de la maison.

## Décisions

1. **Routes** : `GET https://conso.boris.sh/api/courbe_de_charge_consommation` et `.../consommation_quotidienne`, paramètres `pointId`, `dateDebut` (inclus), `dateFin` (exclu), en-têtes `Authorization: Bearer`, `User-Agent: Totem-iPad/<version> (tableau de bord domestique)`, `Accept: application/json`. Les chemins sont isolés dans `ConsoAPIClient`.
2. **Budget** : 3 appels au plus par jour civil à Paris, bouton « Tester » compris. Compteur persistant, relu et enregistré avant chaque appel ; s'il ne peut pas être enregistré, aucun appel. Il ne repart à zéro que quand le jour avance (une horloge qui recule ne le rend pas).
3. **Horaires** : première tentative à 8 h plus un décalage aléatoire de 7 à 52 min ; seconde à 13 h plus le même décalage si la veille manque ou est incomplète ; jamais d'essai immédiat après une erreur. Régime normal : 1 appel par jour, 2 si la veille n'est pas encore publiée le matin.
4. **Sans données** (nouveau consentement, courbe non activée) : repli sur le total journalier une fois par jour au plus ; sans aucune donnée, une seule sonde par matin jusqu'aux premières données.
5. **Erreurs** : 400, 401 et refus d'Enedis arrêtent les appels jusqu'au lendemain ; un 403 du pare-feu (IP bloquée) les arrête 7 jours. Un changement de jeton ou de PRM lève l'arrêt, pas le budget. Les erreurs ne gardent que le code HTTP : le détail du serveur peut contenir le PRM.
6. **Cache** : les jours reçus sont gardés sur l'iPad ; la dernière valeur reste affichée hors ligne. Le service se réveille au plus toutes les 30 min pour réévaluer, sans appeler. `start()` rend la main tout de suite ; `rebuild` arrête l'ancienne instance.

## Conséquences

- Ne jamais ajouter d'appel à Conso API hors du planificateur (`EnergyFetchPlanner`).
- Le simulateur en mode Réel partage l'IP et le budget n'est compté que par appareil : éviter les essais en double.
- À vérifier avec un vrai jeton : forme de la courbe les jours de changement d'heure, réponse quand la courbe n'est pas activée.
