# Piloter la maison depuis Claude

Pour Claude, via le connecteur Supabase. Totem (l'iPad au mur) écoute la table `public.commands` en temps réel, exécute la commande si elle est dans la liste blanche ci-dessous, puis écrit le résultat dans la même ligne.

## Écrire une commande

Insérer une ligne avec seulement `action` et `params` (et éventuellement `source`). Tout le reste est posé par la base : `id`, `status = 'pending'`, `created_at = now()` (un trigger écrase ce qu'on y mettrait).

| Colonne | Type | Rôle |
| --- | --- | --- |
| `action` | texte, `^[a-z]+\.[a-z]+$` | une action de la liste blanche |
| `params` | objet JSON, `{}` par défaut | paramètres de l'action, rien d'autre |
| `source` | `claude` (défaut), `ntfy` ou `totem` | laisser `claude` |
| `status` | posé par la base puis par Totem | voir plus bas |
| `result` | texte, écrit par Totem | phrase courte en français |

## Liste blanche V1

| `action` | `params` | Effet |
| --- | --- | --- |
| `scene.activate` | `{"scene": "Cinéma"}` ou `{"scene": "Cinéma", "room": "Salon"}` | active une scène Hue ; `room` lève l'ambiguïté si plusieurs pièces ont une scène de ce nom |
| `room.set` | `{"room": "Salon", "on": true}`, `{"room": "Salon", "on": false}`, `{"room": "Cuisine", "brightness": 40}`, `{"room": "Cuisine", "on": true, "brightness": 40}` | allume, éteint ou règle une pièce ; `brightness` entier de 1 à 100 (seul, il allume la pièce) |
| `all.off` | `{}` | éteint toutes les lampes (la prise du chargeur de l'iPad reste allumée) |
| `music.play` | `{}` | reprend la lecture |
| `music.pause` | `{}` | met la musique en pause |
| `music.next` | `{}` | piste suivante |
| `mode.activate` | `{"mode": "cinema"}`, `{"mode": "bonne-nuit"}` ou `{"mode": "invite"}` | lance le mode cinéma, Bonne nuit ou Invité |

Règles de lecture, strictes :

- Une clé inconnue, un type faux (`"40"` au lieu de `40`, `"true"` au lieu de `true`), une valeur hors bornes ou un paramètre manquant : commande refusée. Une clé à `null` vaut une clé absente.
- `room.set` demande `on` ou `brightness` ; `brightness` avec `"on": false` est refusé.
- Noms de pièces et de scènes : ceux de l'app Hue, comparés sans casse ni accents (`"entree"` trouve « Entrée »), 80 caractères au plus. Pièces actuelles en démo : Salon, Chambre, Cuisine, Entrée, Bureau. Scènes en démo : Soirée, Cinéma, Lecture, Détente (Salon), Nuit (Chambre). Les vrais noms sont ceux du pont Hue de la maison.
- Toute autre action (`music.previous`, `door.open`...) est refusée et journalisée.

## Exemples

```sql
insert into public.commands (action, params) values ('all.off', '{}');

insert into public.commands (action, params)
values ('scene.activate', '{"scene": "Cinéma", "room": "Salon"}');

insert into public.commands (action, params)
values ('room.set', '{"room": "Cuisine", "brightness": 40}');

insert into public.commands (action, params)
values ('mode.activate', '{"mode": "bonne-nuit"}')
returning id;
```

## Statuts

| `status` | Sens | `result` |
| --- | --- | --- |
| `pending` | en attente, pas encore vue par Totem | vide |
| `done` | exécutée | ex. « Scène Cinéma activée, pièce Salon. », « Pièce Cuisine allumée à 40 %. », « Tout est éteint. » |
| `rejected` | hors liste blanche ou paramètres invalides | la raison, ex. « Paramètre inconnu : color. » |
| `failed` | acceptée mais l'exécution a échoué | l'erreur, ex. « Pièce introuvable : Garage. », « Scène introuvable : Disco. » |
| `expired` | vue plus de 10 minutes après `created_at` | « Commande expirée... » |

Expiration : Totem refuse une commande vue plus de 10 minutes après sa création (heure du serveur, avec 60 s de tolérance pour l'horloge de l'iPad). Si l'iPad est éteint ou hors ligne, la commande attend en `pending`, puis expire à son retour : ne pas réécrire une commande en boucle, vérifier d'abord son statut.

Chaque commande n'est exécutée qu'une fois, dans l'ordre d'arrivée.

## Lire le résultat

Attendre quelques secondes, puis :

```sql
select status, result, updated_at from public.commands where id = '<id renvoyé par returning>';
```

Toujours `pending` après une minute : Totem est probablement hors ligne ou déconnecté de Supabase ; le dire à l'utilisateur plutôt que de réessayer.

Dernières commandes :

```sql
select action, params, status, result, created_at
from public.commands order by created_at desc limit 10;
```
