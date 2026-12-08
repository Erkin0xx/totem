# Migrations Supabase de Totem

Fichiers SQL à appliquer à la main : Supabase, SQL Editor, nouvelle requête, coller le fichier entier, exécuter. Rien n'est appliqué automatiquement.

Toutes sont rejouables : `if not exists`, `create or replace`, blocs `do` qui lisent le catalogue. Rejouer une migration déjà appliquée ne casse rien et ne perd aucune donnée.

## Ordre d'application

0001, 0002, 0003, 0005, 0006.

| Fichier | Ce qu'elle apporte | Lot |
| --- | --- | --- |
| `0001_init.sql` | Schéma de base : membres et `is_member()`, recettes, courses, messages, commandes de Claude, présence, journal quotidien, jetons des raccourcis (`presence`, `all_off`), RPC `record_presence` et `request_all_off`, temps réel. | lot 6 |
| `0002_sante_repas.sql` | Calories et favorites des recettes, idées repas (`meal_ideas`) et préférences alimentaires (`food_preferences`), en temps réel. | V2-5, décision 016 |
| `0003_partage.sql` | Scope `share` et nom affiché des jetons, auteur des articles de courses, RPC `post_message` et `add_shopping_item` pour les raccourcis de sa copine. | V2-6, décision 015 |
| `0004` | Réservée à la vie administrative, non écrite : ces données restent sur l'iPad (décision 014). Rien à appliquer. | V2-8 |
| `0005_rapports.sql` | Mails importants résumés par Claude (`mail_digests`), en temps réel. Les rapports de la semaine et du mois vont dans `daily_log` (0001). | V2-9, décision 017 |
| `0006_reveils.sql` | Choix des réveils de demain (`wake_alarm_choices`), scope `wake`, RPC `get_wake_alarms`. | D8, décision 026 |

0001 passe toujours en premier : toutes les autres la supposent. Les suivantes ne dépendent que d'elle ; l'ordre des numéros reste le plus simple à suivre.

0003 et 0006 peuvent être rejouées dans n'importe quel ordre. Elles touchent toutes deux la contrainte des scopes de `device_tokens`, mais chacune ne la réécrit que si son scope y manque, toujours avec la liste complète (`presence`, `all_off`, `share`, `wake`) : aucune ne retire le scope de l'autre.

Une migration future qui ajoute un scope suit le même modèle et complète la liste dans toutes celles qui la réécrivent.

## À faire à la main après coup

Les jetons en clair ne passent jamais par le dépôt ni par l'iPad : on les génère sur le Mac, seule leur empreinte entre en base. Recette complète dans `docs/raccourcis.md`.

| Après | Geste | Détail |
| --- | --- | --- |
| 0001 | Auth : fournisseur e-mail activé, inscriptions désactivées. Créer l'utilisateur d'Erki (Auth, Users, Add user), puis l'ajouter à `public.members`. | en-tête de `0001_init.sql` |
| 0001 | Dans Totem, Réglages, Supabase : URL du projet, clé publishable, connexion. | |
| 0001 | Jetons `presence` (raccourcis d'arrivée et de départ) et `all_off` (« Éteindre »). | `docs/raccourcis.md`, paragraphe 2 |
| 0001 | Facultatif : jeton `all_off` dédié à la PWA (`iphone-pwa`). | `docs/notifications-iphone.md`, paragraphe 5 |
| 0002, 0005 | Rien sur la base. Claude écrit les idées repas et les mails selon son contrat. | `docs/commandes-claude.md` |
| 0003 | Jeton `share` de sa copine, avec son prénom dans `display_name`. | `docs/raccourcis.md`, paragraphe 10 |
| 0006 | Jeton `wake` du raccourci « Réveils de demain », alarmes « Totem » dans l'app Horloge, Réglages, Réveils dans Totem. | `docs/raccourcis.md`, paragraphe 12 |

Révoquer un jeton : `docs/raccourcis.md`, paragraphe 7.
