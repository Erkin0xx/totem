# 004 Demarrer sans Supabase

Date : 2026-12-06. Statut : provisoire.

Le bon compte Supabase n'est pas disponible. Pour ne pas bloquer :

- chaque acces aux donnees passe par une interface de depot (`src/lib/data`) avec deux implementations :
  fichiers JSON locaux dans `.data/` (active) et Supabase (ecrite, inactive tant que les variables sont vides) ;
- le jeton Hue suit la meme regle ;
- l'authentification est un code d'acces et un cookie signe, a remplacer par Supabase Auth ;
- le son passe par un transport de demonstration cote serveur, a remplacer par Supabase Realtime.

Consequence : tant que cette decision tient, Totem ne peut tourner que sur le Mac (disque inscriptible), pas sur Vercel.
A lever des que le projet Supabase existe : appliquer `0001_init.sql`, renseigner les variables, basculer les depots.
