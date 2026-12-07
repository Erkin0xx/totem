Tu construis Totem, une app iPad en SwiftUI, dans ce dossier. Tu travailles en chef d'orchestre : tu découpes, tu délègues à des sous-agents, tu intègres et tu vérifies.

Commence par lire `CLAUDE.md`, `docs/CDC.md` et `docs/cadrage.md`. Pour `reference/web-spec/` (l'ancienne version web, qui décrit le comportement attendu et ne se porte pas ligne à ligne), lance en parallèle des sous-agents d'exploration, un par domaine : Hue (`src/lib/hue`), contrats et règles (`src/lib/contracts`, `src/lib/data/rules.ts`), météo et agenda (`src/lib/weather`, `src/lib/calendar`), données (`supabase/migrations/0001_init.sql`), design (`docs/maquettes/01-maison-claire.png`, `src/app/globals.css`). Chacun te rend un résumé des comportements, cas limites et tests à reproduire en Swift.

Étape 1, le plan, avant toute ligne de code :
- Vérifie l'environnement : version de Xcode, `xcodegen` (installe-le avec Homebrew s'il manque), simulateurs disponibles (`xcrun simctl list devices available`), présence d'un runtime iOS 17. Si un outil manque et que tu ne peux pas l'installer, dis-le.
- Écris `docs/PLAN.md` : architecture des dossiers et des modules, protocoles des services, modèles, découpage en lots avec critère de fin pour chacun, et pour chaque lot le sous-agent qui s'en charge, son périmètre de fichiers et ses dépendances. Ajoute les risques et les points du CDC que tu juges faux ou contradictoires.
- Pose-moi en une seule fois toutes les questions bloquantes, puis attends ma validation du plan.

Étape 2, une fois le plan validé :
- Initialise git (branche `dev`, `.gitignore` Xcode et Swift, `.xcodeproj` ignoré) si ce n'est pas déjà fait.
- Construis toi-même le socle (lot 1 du CDC, section 12) : XcodeGen, structure, protocoles de tous les services, thème, navigation, Réglages, mode démo. C'est lui qui fixe les interfaces que les sous-agents respecteront.
- Ensuite, crée un sous-agent par lot (Hue, Son, Météo et agenda, Automatisations, Supabase et cuisine, Notifications et écrans dédiés, Énergie, Signature et CI). Lance en parallèle tous ceux dont les dépendances sont prêtes, chacun dans son propre worktree git pour éviter les conflits, avec un périmètre de fichiers strict : il implémente son service et ses écrans derrière les protocoles du socle, écrit ses tests, fait passer le build et les tests sur simulateur iPad, et commite sur sa branche en Conventional Commits.
- Quand un sous-agent a fini, lance un sous-agent de revue distinct, qui n'a pas écrit le code : il relit le lot au regard du CDC et de `CLAUDE.md`, relance build et tests, et liste les écarts. Fais corriger, puis fusionne la branche dans `dev` toi-même et vérifie que l'ensemble compile et que tous les tests passent.
- Tout doit marcher en mode démo dans le simulateur, sans pont Hue, sans Supabase et sans app Musique.
- Livre aussi `docs/raccourcis.md` (raccourcis iPhone pour la présence) et `docs/commandes-claude.md` (actions acceptées dans la table `commands`).
- Tiens `docs/PLAN.md` à jour : lot, sous-agent, état, branche fusionnée ou non.
- Ne fais pas la V1 bis ni la V2. Ne pousse rien sur `main`. Ne crée aucun projet Supabase : écris seulement la migration.

À la fin de chaque vague de sous-agents, donne-moi un résumé court : ce qui marche, ce qui reste en démo, ce que je dois fournir ou tester sur le vrai iPad.
