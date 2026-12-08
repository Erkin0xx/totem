-- Totem : santé et repas (lot V2-5). À appliquer après 0001_init.sql.
--
-- Calories et favoris des recettes, idées repas proposées par Claude, préférences alimentaires.
-- Même règles que 0001 : idempotente (if not exists, create or replace, blocs do qui lisent le
-- catalogue), aucun drop, droits réservés aux membres par la RLS, fonctions en search_path vide.
-- Contrat d'écriture pour Claude : docs/commandes-claude.md.

-- ---------------------------------------------------------------------------------------------
-- Recettes : calories et favoris
-- ---------------------------------------------------------------------------------------------

-- Les deux champs de calories sont facultatifs et indépendants : Totem déduit l'un de l'autre
-- avec le nombre de portions quand un seul est fourni.
alter table public.recipes
  add column if not exists kcal_per_serving integer
    check (kcal_per_serving between 1 and 5000);

alter table public.recipes
  add column if not exists kcal_total integer
    check (kcal_total between 1 and 50000);

alter table public.recipes
  add column if not exists is_favorite boolean not null default false;

-- Totem lit les 100 recettes les plus récentes, puis toutes les favorites.
create index if not exists recipes_favorite_idx on public.recipes (created_at desc) where is_favorite;

-- Une favorite n'est jamais purgée : un delete qui l'atteint l'ignore (les autres lignes du même
-- delete partent) et le signale par une notice. Pour la supprimer vraiment, la retirer d'abord
-- des favorites.
create or replace function private.recipes_keep_favorites()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if old.is_favorite then
    raise notice 'Recette favorite % conservée : retirer is_favorite avant de la supprimer', old.id;
    return null;
  end if;
  return old;
end;
$$;

revoke execute on function private.recipes_keep_favorites() from public, anon, authenticated;

create or replace trigger recipes_keep_favorites
  before delete on public.recipes
  for each row execute function private.recipes_keep_favorites();

-- ---------------------------------------------------------------------------------------------
-- Idées repas
-- ---------------------------------------------------------------------------------------------

-- Proposition de Claude, acceptée ou refusée sur Totem.
--   ingredients : même forme que recipes.ingredients.
--   steps       : même forme que recipes.steps, ou [] si Claude ne donne pas encore la recette
--                 (Totem ne peut alors pas la créer à l'acceptation).
--   status      : proposed à l'insertion (imposé par la base), puis accepted ou rejected par Totem.
--   recipe_id   : recette créée par Totem à l'acceptation, s'il y en a une.
create table if not exists public.meal_ideas (
  id uuid primary key default gen_random_uuid(),
  title text not null
    check (char_length(title) between 1 and 160 and btrim(title) <> ''),
  description text
    check (char_length(description) <= 1000),
  servings integer not null default 2
    check (servings between 1 and 50),
  ingredients jsonb not null default '[]'::jsonb
    check (private.recipe_ingredients_valid(ingredients)),
  steps jsonb not null default '[]'::jsonb
    check (steps = '[]'::jsonb or private.recipe_steps_valid(steps)),
  kcal_per_serving integer
    check (kcal_per_serving between 1 and 5000),
  status text not null default 'proposed'
    check (status in ('proposed', 'accepted', 'rejected')),
  rejection_reason text
    check (char_length(rejection_reason) <= 300),
  recipe_id uuid references public.recipes (id) on delete set null,
  responded_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint meal_ideas_reason_only_when_rejected check (status = 'rejected' or rejection_reason is null)
);

create index if not exists meal_ideas_created_idx on public.meal_ideas (created_at desc);
create index if not exists meal_ideas_proposed_idx on public.meal_ideas (created_at desc) where status = 'proposed';
create index if not exists meal_ideas_recipe_idx on public.meal_ideas (recipe_id);

-- Une idée naît toujours proposée, sans réponse, à l'heure du serveur.
create or replace function private.meal_ideas_before_insert()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.status = 'proposed';
  new.rejection_reason = null;
  new.recipe_id = null;
  new.responded_at = null;
  new.created_at = now();
  new.updated_at = now();
  return new;
end;
$$;

-- Date de la réponse posée par la base quand le statut change.
create or replace function private.meal_ideas_before_update()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.status is distinct from old.status then
    new.responded_at = case when new.status = 'proposed' then null else now() end;
  end if;
  new.created_at = old.created_at;
  new.updated_at = now();
  return new;
end;
$$;

revoke execute on function private.meal_ideas_before_insert(), private.meal_ideas_before_update()
  from public, anon, authenticated;

create or replace trigger meal_ideas_before_insert
  before insert on public.meal_ideas
  for each row execute function private.meal_ideas_before_insert();

create or replace trigger meal_ideas_before_update
  before update on public.meal_ideas
  for each row execute function private.meal_ideas_before_update();

-- ---------------------------------------------------------------------------------------------
-- Préférences alimentaires
-- ---------------------------------------------------------------------------------------------

-- Une ligne par préférence, lue par Claude avant de proposer :
--   like    : aimé (plat, ingrédient, cuisine)
--   dislike : pas aimé, à éviter
--   diet    : régime ou contrainte (« moins de viande rouge en semaine »)
--   note    : remarque libre (« plats rapides en semaine »)
-- Totem en ajoute à partir des raisons de refus (source totem, meal_idea_id renseigné).
create table if not exists public.food_preferences (
  id uuid primary key default gen_random_uuid(),
  kind text not null
    check (kind in ('like', 'dislike', 'diet', 'note')),
  value text not null
    check (char_length(value) between 1 and 200 and btrim(value) <> ''),
  source text not null default 'claude'
    check (source in ('claude', 'totem')),
  meal_idea_id uuid references public.meal_ideas (id) on delete set null,
  created_at timestamptz not null default now(),
  -- Pas deux fois la même préférence (casse et espaces ignorés). Une colonne plutôt qu'un index
  -- sur expression : PostgREST n'accepte en on_conflict que des colonnes. Insérer avec
  -- on conflict (kind, value_key) do nothing.
  value_key text generated always as (lower(btrim(value))) stored,
  constraint food_preferences_kind_value_key unique (kind, value_key)
);
create index if not exists food_preferences_meal_idea_idx on public.food_preferences (meal_idea_id);

-- ---------------------------------------------------------------------------------------------
-- RLS et droits : membres seulement, comme les tables de 0001
-- ---------------------------------------------------------------------------------------------

alter table public.meal_ideas enable row level security;
alter table public.food_preferences enable row level security;

do $$
declare
  t text;
begin
  foreach t in array array['meal_ideas', 'food_preferences'] loop
    if not exists (
      select 1 from pg_policies
      where schemaname = 'public' and tablename = t and policyname = t || '_members_all'
    ) then
      execute format(
        'create policy %I on public.%I for all to authenticated '
        'using ((select private.is_member())) with check ((select private.is_member()))',
        t || '_members_all', t
      );
    end if;
  end loop;
end $$;

revoke all on public.meal_ideas, public.food_preferences from anon, authenticated;
grant select, insert, update, delete on public.meal_ideas, public.food_preferences to authenticated;

-- ---------------------------------------------------------------------------------------------
-- Realtime
-- ---------------------------------------------------------------------------------------------

do $$
declare
  t text;
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    create publication supabase_realtime;
  end if;
  foreach t in array array['meal_ideas', 'food_preferences'] loop
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t
    ) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;
