# 017 Rapports, mails importants et sorties du week-end

Date : 8 décembre 2026. Statut : adoptée.

## Contexte

Le lot V2-9 ajoute sur la page Quotidien un rapport de la semaine et du mois, les mails qui demandent une action (résumés par Claude) et une sélection de sorties pour le week-end, plus une carte d'accueil le vendredi et le samedi. Aucun serveur, aucun projet Supabase encore créé, et Supabase doit rester facultatif pour les rapports.

## Journal et rapports : sur l'iPad

- Un relevé par minute (`ReportsController`), sans réseau : présence (secondes présent et absent), lampes allumées maison vide (hors prise du chargeur, pont relié), recettes suivies au moins cinq minutes en mode cuisine, minuteurs arrivés au bout, passages en Bonne nuit et en Cheminée, sites passés à « tombé » et durée cumulée, consommation Linky de la veille et de J-7 (jours complets seulement).
- Le journal est agrégé par jour civil de Paris (`house-log`, une entrée par jour, 13 mois au plus). Les durées sont découpées aux minuits de Paris : les jours de changement d'heure durent 23 ou 25 heures. Un intervalle de plus de dix minutes entre deux relevés (app arrêtée) n'est attribué à personne. Les changements (modes, sites, recettes) s'enregistrent tout de suite, les durées par paquets de quinze minutes.
- Rapport : semaine du lundi 0 h au lundi suivant, ou mois civil, à Paris ; comparaison à la période précédente sur la consommation journalière moyenne (4 jours connus par semaine, 15 par mois, sinon pas de pourcentage). Deux ou trois faits marquants en phrases simples, classés par importance : site tombé, lampes oubliées, écart de consommation d'au moins 5 %, recettes, absence très différente, cheminée, Bonne nuit.
- Notification iPhone (`services.notifier`) le lundi et le 1er du mois à partir de 8 h, dans les 48 heures, une seule fois (`report-ledger`), jamais pendant Bonne nuit, jamais pour une période vide. Un échec d'envoi est retenté au relevé suivant.
- Dépôt pour Claude, facultatif : si Supabase est en Réel et connecté, le rapport part une fois dans `public.daily_log` (0001, `kind` `report.week` ou `report.month`), dans les sept jours. Pas de table de rapports : `daily_log` est déjà prévue pour ça. Claude commente par un mot dans `messages`. Sans Supabase, rien ne change sur l'iPad.

## Mails importants : `mail_digests` (migration 0005)

Claude dépose les mails (expéditeur, objet, résumé, action, échéance facultative, identifiant Gmail unique) ; la base pose `status = 'todo'` et les dates (trigger). Totem lit les `todo`, les passe à `done` ou `ignored`. Même modèle de sécurité que 0001 : RLS par `private.is_member()` pour `authenticated`, `revoke all` puis droits explicites, aucun droit pour `anon`, fonction de trigger en `search_path` vide sans `security definer` ni droit d'exécution public. La migration ne touche pas `device_tokens`. Temps réel sur un canal à part, `totem-rapports`, comme `totem-repas` pour 0002 : tant que 0005 n'est pas appliquée, seul ce canal échoue. Lecture tolérante : une ligne sans objet ni résumé, ou au statut inconnu, est ignorée ; une échéance illisible est oubliée. Rien n'est affiché en mode Invité.

## Sorties : OpenAgenda plutôt que le jeu de Toulouse Métropole

Vérifié par de vrais appels le 8 décembre 2026 :

- `data.toulouse-metropole.fr`, API Explore v2.1, jeu `agenda-des-manifestations-culturelles-so-toulouse` : 214 événements, `data_processed` au 31 décembre 2025, dernier début d'événement le 27 août 2026. La description promet une mise à jour quotidienne, mais le jeu est figé : pour le week-end du 11 décembre 2026, un seul événement (une exposition commencée en 2025). Inutilisable aujourd'hui. Aucun autre agenda sur ce portail.
- `public.opendatasoft.com`, même API Explore v2.1, jeu `evenements-publics-openagenda` (agendas OpenAgenda publics, Licence Ouverte) : 122 événements à Toulouse pour ce week-end (musées, bibliothèques, Conservatoire, salles de concert, monuments). Sans clé. Retenu.

Requête : `location_city = "Toulouse"`, événements qui touchent la fenêtre, triés par début décroissant (les séances uniques passent avant les longues expositions), 100 lignes au plus (plafond de l'API), champs utiles seulement. La réponse réelle est gardée en fixture (`TotemTests/Outings/openagenda-toulouse-weekend.json`, 60 lignes).

- Fenêtre : le vendredi 18 h au lundi 0 h de la semaine en cours, donc le week-end qui vient du lundi au vendredi, celui qu'on vit le samedi et le dimanche.
- Lecture seulement quand la page qui porte la carte est regardée (Quotidien, ou l'accueil pour la carte du vendredi et du samedi), jamais en Bonne nuit, absence ou écran dédié ; une lecture réussie par jour au plus, trois heures entre deux tentatives. Cache `outings-cache` réduit aux séances du week-end.
- Sélection pure (`OutingRules.picks`) : annulés, reportés, complets et en ligne écartés, services de bibliothèque écartés (permanences, clubs, aide numérique, master-classes), séances déjà passées retirées, doublons de titre fusionnés, catégorie déduite des mots-clés et du titre (le champ `category` est vide), gratuité déduite des conditions (« prix libre » n'est pas gratuit), note qui favorise concerts et spectacles, séances uniques, gratuité et soirées, deux par catégorie au plus. Filtres : Tout, Gratuit, Concerts, Scène et ciné, Expos et visites, En famille.
- Source citée sur la carte (« OpenAgenda, Licence Ouverte »).

## Conséquences

- Domaine `outings` (Réel et Démo) dans les Réglages ; `ReportsSupabaseService` rejoint `SupabaseServices`.
- Si Toulouse Métropole relance son jeu, il suffira d'un second décodeur derrière le même protocole.
- Limite connue : le relevé ne tourne que si l'app est au premier plan (cas normal de l'iPad mural). Les recettes ne sont comptées que suivies en mode cuisine.
