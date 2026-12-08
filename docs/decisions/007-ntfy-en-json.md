# 007 ntfy publié en JSON, aucun secret par construction

Date : 7 décembre 2026. Statut : remplacée par la décision 008 (ntfy gardé en secours dans le code jusqu'à la validation de la PWA).

## Contexte

Le CDC (§5.10) décrit ntfy par en-têtes HTTP (`Title`, `Priority`, `Tags`, `Click`, `Actions`). Les en-têtes HTTP n'acceptent pas les accents sans encodage RFC 2047, et `Actions` a sa propre syntaxe de guillemets et de séparateurs. Tout ce qui passe par ntfy.sh est lisible par quiconque connaît le sujet.

## Décisions

1. Totem publie en JSON sur `https://ntfy.sh/` (`topic`, `title`, `message`, `priority`, `tags`, `click`, `actions`), selon « Publish as JSON » de la documentation ntfy. Le sujet voyage dans le corps, jamais dans l'URL ni les journaux.
2. Les actions ntfy de Totem sont uniquement de type `view` (ouvrir un lien). Pas d'action `http` : aucune URL, aucun en-tête ni corps ne peut porter un jeton.
3. Le bouton « Éteindre » des lampes oubliées ouvre le raccourci iPhone « Totem Éteindre », qui appelle la RPC `request_all_off` avec son jeton et demande confirmation. Toucher la notification pour la lire n'éteint rien.

## Conséquences

- Un nouveau message ntfy se construit dans `NotificationMessages`, testé.
- Le sujet doit rester long et aléatoire (bouton « Générer » des Réglages).
