# Totem

App iPad SwiftUI qui transforme un vieil iPad mural en tableau de bord de la maison (Hue, son, météo, agenda, recettes de Claude, présence, énergie).

## À lire avant toute tâche

1. `docs/CDC.md` : cahier des charges, source de vérité fonctionnelle.
2. `docs/cadrage.md` : cadrage complet, comparatifs et sources.
3. `docs/PLAN.md` : plan de construction validé (créé au premier lancement).
4. `reference/web-spec/` : ancienne version Next.js, à lire comme spécification de comportement (contrats, règles, mapping Hue, tests). Ne pas la modifier, ne pas la compiler, ne pas la porter mot à mot.

## Cible

- iPad 6e génération (A10, 2 Go), iPadOS 17.7.11 bloqué. Deployment target 17.0, iPad seul, paysage.
- Aucun serveur. Signature avec un compte gratuit (SideStore) : pas d'APNs, pas de MusicKit, pas de WeatherKit.
- Seule dépendance externe autorisée sans discussion : `supabase-swift`.

## Commandes

```bash
xcodegen generate
xcodebuild -scheme Totem -destination 'platform=iOS Simulator,name=<iPad sous iOS 17>' build
xcodebuild -scheme Totem -destination 'platform=iOS Simulator,name=<iPad sous iOS 17>' test
```

Lister les simulateurs disponibles avec `xcrun simctl list devices available`. Si aucun runtime iOS 17 n'est installé, utiliser le plus ancien disponible et le signaler.

## Conventions de code

- Swift Concurrency, `@Observable`, concurrence stricte, zéro avertissement.
- Un service par source externe, derrière un protocole, avec une implémentation démo.
- Règles métier pures dans `Core/` ou `Automations/`, testées sans réseau, horloge injectable.
- Commentaires uniquement pour ce qui n'est pas évident (contournements, contraintes matérielles, limites d'API). Pas de commentaires qui répètent le code.
- Pas d'emoji dans le code, les logs, les messages d'erreur ou les chaînes.
- Logs via `os.Logger`, sobres : niveau, contexte, valeur utile.
- Secrets uniquement dans le trousseau, saisis dans les Réglages. Rien de secret dans le dépôt.
- Textes de l'interface en français.

## Git

- Travail sur la branche `dev`. `main` ne reçoit qu'un fast-forward depuis `dev`, et seulement quand Erki le demande explicitement.
- Conventional Commits en français : `feat(hue): ...`, `fix(musique): ...`, `test`, `docs`, `chore`, `refactor`.
- Jamais de force push, jamais de push sur `main` sans demande.
- `.xcodeproj` généré, donc ignoré ; `project.yml` versionné.

## Façon de travailler

- Réponses en français, directes et concises. Pas de tiret cadratin.
- Signaler une mauvaise idée ou une prémisse fausse plutôt que l'exécuter.
- Lancer les tests et le build avant de déclarer un lot terminé.
- Tenir `docs/PLAN.md` à jour : lots faits, en cours, bloqués.
- Toute décision d'architecture notable va dans `docs/decisions/NNN-titre.md`.
- Pour tout travail qui touche plusieurs domaines, déléguer à des sous-agents (un par lot, chacun dans son worktree), puis faire relire chaque lot par un sous-agent de revue distinct avant de fusionner dans `dev`.
- Décisions du 8 décembre à intégrer : lire `docs/A-INTEGRER-2026-12-08.md` en début de session tant qu'il existe.
