# 001 Stockage local en fichiers JSON

Date : 7 décembre 2026. État : adoptée.

## Contexte

Le CDC (section 9) prévoit SwiftData pour les données propres à l'iPad : positions des lampes, réglages des modes, cache météo, état des automatisations, historique des minuteurs. Il s'agit de quelques dizaines d'enregistrements, lus au démarrage et réécrits rarement.

## Décision

Fichiers JSON `Codable` dans Application Support, un fichier par type, derrière un protocole `LocalStore` (`load`, `save`) injecté dans les services. Écriture atomique. Les réglages non secrets passent par le même mécanisme (`settings.json`). Les secrets restent dans le trousseau.

## Raisons

- Volume minuscule : aucune requête, aucun index, aucune relation à gérer.
- SwiftData sur iOS 17.0 a des défauts connus (migrations, relations, `@Query` hors vue), corrigés au fil des versions 17.x et 18.
- `ModelContext` n'est pas `Sendable` : il frotte avec le mode Swift 6 et oblige à tout garder sur le main actor.
- Un fichier JSON se lit, se teste et se répare à la main ; un `InMemoryLocalStore` suffit dans les tests.

## Conséquences

- Pas de migration de schéma automatique : chaque modèle stocké tolère les clés absentes (valeurs par défaut au décodage).
- Si le volume grossit (journal local, historique long), revoir la décision.
