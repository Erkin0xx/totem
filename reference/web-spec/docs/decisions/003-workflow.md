# 003 Workflow Git et deploiement

Date : 2026-12-06. Statut : acceptee.

Regles du skill socle-site-next : `dev` est la branche de travail et la branche par defaut, `main` ne recoit que
des fast-forward depuis `dev` a la demande. Conventional Commits. Hook `pre-push` qui refuse un push direct vers main.
Deploiement Vercel a mettre en place quand Supabase sera branche (voir 004).
