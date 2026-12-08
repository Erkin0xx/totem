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

## Demandes de Totem à Claude (`claude.*`)

Extension du contrat, sans rien changer à ce qui précède : Totem écrit lui aussi dans `public.commands`, avec `source = 'totem'` et une action qui commence par `claude.`, pour demander quelque chose à Claude. Totem n'exécute jamais une action `claude.*` (son exécuteur l'ignore) et ne l'expire pas au bout de 10 minutes : c'est à Claude de la terminer. Claude, de son côté, n'écrit jamais d'action `claude.*` : elles ne viennent que de Totem.

| `action` | `params` | Réponse attendue |
| --- | --- | --- |
| `claude.idea` | `{"kind": "important_date", "label": "Anniversaire de rencontre", "date": "2027-03-14", "person": "Léa", "years": 4, "prompt": "Propose une idée concrète..."}` ; `person` et `years` facultatifs | une idée concrète (cadeau, sortie ou attention), une ou deux phrases en français, 500 caractères au plus |

Totem crée la demande 7 jours avant une date importante (Réglages, Partage et dates), en même temps que le rappel envoyé à l'iPhone. `prompt` résume la demande en français ; les autres clés la détaillent.

Trouver les demandes en attente :

```sql
select id, action, params, created_at
from public.commands
where source = 'totem' and action like 'claude.%' and status = 'pending'
order by created_at;
```

Répondre (une fois par demande) :

```sql
update public.commands
set status = 'done', result = '<idée en une ou deux phrases>'
where id = '<id>' and status = 'pending';
```

Totem lit la réponse en temps réel (ou dans l'heure au plus tard), l'affiche sur l'accueil et la page Quotidien, et l'envoie une fois à l'iPhone entre 9 h et 21 h. Pour décliner, passer `status` à `rejected` avec la raison dans `result` : Totem n'affiche rien. Une demande restée `pending` après la date est passée à `expired` par Totem.

Une tâche planifiée de Claude, par exemple chaque matin, suffit : « regarde les demandes de Totem en attente dans Supabase et réponds-y ».

