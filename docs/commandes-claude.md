# Piloter la maison depuis Claude

Pour Claude, via le connecteur Supabase. Totem (l'iPad au mur) écoute la table `public.commands` en temps réel, exécute la commande si elle est dans la liste blanche ci-dessous, puis écrit le résultat dans la même ligne.

## Écrire une commande

Insérer une ligne avec seulement `action` et `params` (et éventuellement `source`). Tout le reste est posé par la base : `id`, `status = 'pending'`, `created_at = now()` (un trigger écrase ce qu'on y mettrait).

| Colonne | Type | Rôle |
| --- | --- | --- |
| `action` | texte, `^[a-z]+\.[a-z]+$` | une action de la liste blanche |
| `params` | objet JSON, `{}` par défaut | paramètres de l'action, rien d'autre |
| `source` | `claude` (défaut), `totem` ou `ntfy` (valeur héritée, plus utilisée) | laisser `claude` |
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

# Recettes, idées repas et préférences

Tables de `supabase/migrations/0002_sante_repas.sql`, en plus de `recipes` (0001). Mêmes règles d'écriture : Totem lit tout en temps réel et ignore une ligne mal formée plutôt que de vider la page.

## Recettes : calories et favorites

Deux colonnes facultatives à remplir quand Claude écrit une recette, avec une estimation honnête (arrondie à 10 kcal près) :

| Colonne | Type | Rôle |
| --- | --- | --- |
| `kcal_per_serving` | entier de 1 à 5000, ou absent | calories d'une portion |
| `kcal_total` | entier de 1 à 50000, ou absent | calories de toute la recette |

Une seule suffit : Totem calcule l'autre avec `servings`. Sans aucune, la recette s'affiche comme avant. Totem montre les calories sur la recette et dans le mode cuisine, à côté du total consommé du jour (Santé, saisi dans Yazio).

`is_favorite` (booléen, `false` par défaut) est posé par Totem avec l'étoile. Une favorite n'est jamais supprimée : un `delete` qui la vise l'ignore en silence (trigger). Pour en supprimer une, la retirer d'abord des favorites. Pour reproposer une recette aimée :

```sql
select title, servings, kcal_per_serving, created_at from public.recipes
where is_favorite order by created_at desc;
```

Exemple d'insertion avec calories :

```sql
insert into public.recipes (title, servings, ingredients, steps, kcal_per_serving)
values ('Gratin dauphinois', 4,
  '[{"name": "Pommes de terre", "quantity": "1 kg"}, {"name": "Crème entière", "quantity": "40 cl"}]',
  '[{"text": "Préchauffer le four à 180 degrés."}, {"text": "Cuire au four.", "durationSec": 3600}]',
  410);
```

## Idées repas : `public.meal_ideas`

Claude propose, Totem répond. Insérer seulement le contenu : `status` vaut toujours `proposed` à l'insertion, et `rejection_reason`, `recipe_id`, `responded_at`, `created_at` sont posés par la base (un trigger écrase ce qu'on y mettrait).

| Colonne | Type | Rôle |
| --- | --- | --- |
| `title` | texte, 1 à 160 caractères | nom du plat |
| `description` | texte, 1000 caractères au plus, facultatif | une ou deux phrases : pourquoi ce plat, temps de préparation |
| `servings` | entier de 1 à 50, 2 par défaut | portions |
| `ingredients` | même forme que `recipes.ingredients` | ajoutés à la liste de courses si l'idée est acceptée |
| `steps` | même forme que `recipes.steps`, ou `[]` | si présentes, Totem peut créer la recette à l'acceptation |
| `kcal_per_serving` | entier de 1 à 5000, facultatif | calories d'une portion |
| `status` | `proposed`, puis `accepted` ou `rejected` (posé par Totem) | réponse |
| `rejection_reason` | texte, posé par Totem, facultatif | raison du refus choisie sur Totem |
| `recipe_id` | posé par Totem | recette créée à l'acceptation |

Claude peut compléter une idée encore `proposed` par un `update` de `steps`, par exemple quand il ne les avait pas données : Totem pourra alors créer la recette à l'acceptation. Il ne touche jamais `status` (ni `rejection_reason` ou `recipe_id`), réservés à la réponse de Totem.

```sql
update public.meal_ideas
set steps = '[{"text": "Faire revenir l''oignon avec la pâte de curry.", "durationSec": 300}]'
where id = '<id de l''idée>' and status = 'proposed';
```

Sur Totem (page Recettes, filtre « Idées repas ») : accepter ajoute les ingrédients à la liste de courses, sans doublon avec ce qui reste à acheter, et crée la recette si les étapes sont là. Refuser demande une raison facultative : « Pas envie en ce moment », « Déjà mangé récemment », « Trop long à préparer », « Trop calorique », « Je n'aime pas ce plat », « Un ingrédient ne me plaît pas » (on choisit alors l'ingrédient, enregistré comme « Je n'aime pas un ingrédient (Coriandre) »).

```sql
insert into public.meal_ideas (title, description, servings, ingredients, steps, kcal_per_serving)
values ('Curry de pois chiches aux épinards', 'Végétarien, prêt en 30 minutes.', 4,
  '[{"name": "Pois chiches", "quantity": "2 boîtes"}, {"name": "Lait de coco", "quantity": "40 cl"}]',
  '[{"text": "Faire revenir l''oignon avec la pâte de curry.", "durationSec": 300}, {"text": "Ajouter pois chiches et lait de coco, laisser mijoter.", "durationSec": 900}]',
  540);
```

Avant de proposer, lire les réponses récentes et les préférences :

```sql
select title, status, rejection_reason, responded_at from public.meal_ideas
where status <> 'proposed' order by responded_at desc limit 20;
```

Trois ou quatre idées en attente suffisent : ne pas en ajouter tant que les précédentes n'ont pas de réponse. Ne pas reproposer un plat refusé avec « Je n'aime pas ce plat », ni un plat qui contient un ingrédient de `food_preferences` en `dislike`.

## Préférences alimentaires : `public.food_preferences`

| Colonne | Type | Rôle |
| --- | --- | --- |
| `kind` | `like`, `dislike`, `diet` ou `note` | aimé, pas aimé, régime ou contrainte, remarque |
| `value` | texte, 1 à 200 caractères | « Coriandre », « Moins de viande rouge en semaine » |
| `source` | `claude` (défaut) ou `totem` | Totem ajoute les préférences tirées des refus |
| `meal_idea_id` | posé par Totem | idée dont vient la préférence |
| `value_key` | posé par la base (`lower(btrim(value))`) | ne pas l'écrire |

Une préférence n'existe qu'une fois par `kind` (casse et espaces ignorés, contrainte unique sur `kind` et `value_key`) : insérer avec `on conflict (kind, value_key) do nothing`.

```sql
insert into public.food_preferences (kind, value) values ('dislike', 'Coriandre')
on conflict (kind, value_key) do nothing;

select kind, value, source from public.food_preferences order by kind, created_at;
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

