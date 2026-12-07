# CLAUDE.md : Totem

Totem est une PWA privee qui transforme un vieil iPad en tableau de bord de la maison (lumieres Hue, son, meteo,
agenda, recettes). Un seul foyer, aucune page publique.
Stack : Next.js 16 (App Router, Cache Components), TypeScript strict, Tailwind v4, zod, Supabase prevu, Vercel prevu.
Profil de rendu : A, Next complet (decisions/002). Socle : skill socle-site-next, sans ses parties SEO et legales.
Memoire projet : vault Obsidian `Projets/totem/` (a creer depuis `docs/decisions` et `docs/PLAN.md`).

Lire aussi AGENTS.md : cette version de Next a change, la doc de reference est dans `node_modules/next/dist/docs/`.

## Reference de verite
`docs/FONCTIONNALITES.md` recense tout ce qui existe, `docs/API.md` les routes, `docs/PLAN.md` le plan et les hypotheses.

## Regle permanente : documentation
Toute tache qui ajoute, modifie ou supprime une fonctionnalite, une route, une table ou un theme met a jour
`docs/FONCTIONNALITES.md` (et `docs/API.md` si une route change) dans le meme commit.

## Git
- Travail sur `dev` uniquement ; push par defaut : `git push origin dev`.
- `main` = production : aucun commit ni push direct. Promotion a ma demande seulement, apres confirmation.
- Jamais de force push. Conventional Commits.

## Conventions
- Le navigateur n'appelle que `/api`. Aucun secret ni appel a un service tiers depuis un composant client.
- Toute entree est validee par un schema zod de `src/lib/contracts/`. Les routes renvoient `apiError()` sans detail technique.
- Donnees : passer par les depots de `src/lib/data`, jamais par un fichier ou Supabase directement dans une route.
- Service non configure : renvoyer un jeu d'exemple avec `source: "demo"`, jamais une donnee inventee presentee comme reelle.
- Couleurs : uniquement les classes semantiques (`bg-surface`, `text-muted`...). Un nouveau style = un bloc `[data-theme]`.
- Cible : Safari 17 sur iPad 6, ecran 1024 x 768, au toucher. Cibles tactiles de 44 px minimum, pas de survol necessaire.
- Code : pas de commentaires evidents, pas d'emoji dans le code, les logs ou les messages. Logs : `log.info("contexte", valeur)`.
