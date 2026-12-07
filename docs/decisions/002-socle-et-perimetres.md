# 002 Socle et périmètres des lots

Date : 7 décembre 2026. État : adoptée.

## Contexte

Huit lots sont construits en parallèle par des sous-agents, chacun dans son worktree. Sans règle, ils se marcheraient dessus dans les fichiers partagés : conteneur de services, accueil, Réglages, modèles.

## Décision

Le socle pose, pour chaque domaine, des fichiers qui appartiennent ensuite au lot du domaine :

- `Core/<Domaine>/` : modèles et réglages (`<Domaine>Settings`) du domaine.
- `Services/<Domaine>/<Domaine>Service.swift` : le protocole ; `Demo<Domaine>Service.swift` ; une fabrique `<Domaine>ServiceFactory` avec `isLiveAvailable` (faux tant que le réel n'est pas livré) et `make(mode:environment:settings:)`.
- `Features/<Domaine>/` : cartes d'accueil (`Home...`), page, écrans dédiés et vues de Réglages du domaine, en version provisoire.
- Gestionnaires de modes (`CinemaModeHandler`, `GoodNightModeHandler`, `GuestModeHandler`) dans le dossier du lot qui possède le mode.

Le socle garde : `App/` (conteneur `AppServices`, routeur, environnement), `Core/{Clock,Time,Format,Logging,Storage,Models,Networking}`, `DesignSystem/`, `Features/{Shell,Home,Settings}`, `Services/House/`, `project.yml`.

## Règles pour les lots

- Changements **additifs** seulement sur ce que le socle a défini : ajouter un champ (avec valeur par défaut), un type, une méthode de protocole (en l'implémentant dans la démo), oui ; renommer ou retirer, non sans passer par l'orchestrateur.
- Toute struct de réglages se décode de façon tolérante (`init(from:)` avec `c.value(_:default:)`), pour que les réglages enregistrés survivent à l'ajout d'un champ.
- Un secret nouveau s'ajoute par `extension SecretKey` dans le dossier du lot.
- Le lot qui livre le réel passe `isLiveAvailable` à vrai dans sa fabrique.
- Un fichier hors périmètre à changer (conteneur, accueil, protocole d'un autre domaine) : le lot s'arrête et le signale.

## Conséquences

- Les lots ne touchent ni `project.yml` (XcodeGen inclut les dossiers) ni le conteneur.
- L'accueil garde sa grille dans le socle ; chaque carte évolue dans son lot sans conflit.
- Coût : quelques fichiers provisoires écrits deux fois.
