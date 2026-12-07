-- Totem : schéma initial.
--
-- Idempotente autant que possible (if not exists, create or replace, blocs do qui vérifient
-- le catalogue) et sans aucun drop : on peut la rejouer sur un projet neuf ou déjà initialisé.
--
-- Après l'application, à faire à la main dans l'éditeur SQL, sans rien committer :
--
-- 1. Auth : fournisseur e-mail activé, inscriptions désactivées. Créer l'utilisateur dans
--    Auth > Users > Add user, puis l'ajouter aux membres :
--
--      insert into public.members (user_id)
--      select id from auth.users where email = '<adresse e-mail>';
--
-- 2. Jetons des raccourcis iPhone (présence) et du bouton « Éteindre » (all_off). Le jeton en
--    clair ne quitte jamais l'iPhone : on le génère sur le Mac, on calcule son empreinte sur
--    le Mac, et seule l'empreinte arrive en base.
--
--      openssl rand -hex 32                      -> jeton, à coller dans le raccourci
--      printf %s '<jeton>' | shasum -a 256       -> empreinte hexadécimale
--
--      insert into public.device_tokens (name, scope, token_hash)
--      values ('iphone-presence', 'presence', decode('<empreinte hexadécimale>', 'hex'));
--
--    Révocation : delete from public.device_tokens where name = '<nom>';
--
-- 3. Appels des raccourcis : POST <url du projet>/rest/v1/rpc/record_presence avec l'en-tête
--    apikey: <clé publishable> et le corps {"p_token": "...", "p_kind": "arrive", "p_source": "wifi"}.
--    Même chose pour rpc/request_all_off avec {"p_token": "..."}.

-- ---------------------------------------------------------------------------------------------
-- Membres et fonction d'appartenance
-- ---------------------------------------------------------------------------------------------

create table if not exists public.members (
  user_id uuid primary key references auth.users (id) on delete cascade,
  created_at timestamptz not null default now()
);

-- Schéma non exposé par l'API : is_member() reste utilisable dans les policies sans devenir
-- une RPC publique.
create schema if not exists private;
revoke all on schema private from public;
grant usage on schema private to authenticated, service_role;

create or replace function private.is_member()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.members where user_id = (select auth.uid()));
$$;

revoke execute on function private.is_member() from public, anon, authenticated;
grant execute on function private.is_member() to authenticated;

create or replace function private.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

revoke execute on function private.set_updated_at() from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- Recettes, courses, messages
-- ---------------------------------------------------------------------------------------------

-- ingredients : [{"name": "Pommes de terre", "quantity": "1 kg"}], quantity facultative.
-- steps : [{"text": "Cuire au four.", "durationSec": 3600}], durationSec facultative.
-- Les clés du JSON sont en camelCase, les colonnes en snake_case.
--
-- La forme du JSON est vérifiée par deux fonctions : jsonpath ne sait pas mesurer une chaîne,
-- et les regex Postgres plafonnent la répétition à 255. Les case garantissent l'ordre des tests
-- (jsonb_array_length et le cast numeric échoueraient sur un autre type).
create or replace function private.recipe_ingredients_valid(p_ingredients jsonb)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select case
    when jsonb_typeof(p_ingredients) is distinct from 'array' then false
    when jsonb_array_length(p_ingredients) > 100 then false
    else not exists (
      select 1
      from jsonb_array_elements(p_ingredients) as i(item)
      where case
        when jsonb_typeof(i.item) <> 'object' then true
        when jsonb_typeof(i.item -> 'name') is distinct from 'string' then true
        else char_length(i.item ->> 'name') not between 1 and 160
      end
    )
  end;
$$;

create or replace function private.recipe_steps_valid(p_steps jsonb)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select case
    when jsonb_typeof(p_steps) is distinct from 'array' then false
    when jsonb_array_length(p_steps) not between 1 and 60 then false
    else not exists (
      select 1
      from jsonb_array_elements(p_steps) as s(step)
      where case
        when jsonb_typeof(s.step) <> 'object' then true
        when jsonb_typeof(s.step -> 'text') is distinct from 'string' then true
        when char_length(s.step ->> 'text') not between 1 and 2000 then true
        when coalesce(jsonb_typeof(s.step -> 'durationSec'), 'null') = 'null' then false
        when jsonb_typeof(s.step -> 'durationSec') <> 'number' then true
        else (s.step -> 'durationSec')::numeric not between 1 and 86400
      end
    )
  end;
$$;

-- Les checks s'évaluent avec les droits de l'auteur de l'écriture.
revoke execute on function private.recipe_ingredients_valid(jsonb), private.recipe_steps_valid(jsonb)
  from public, anon, authenticated;
grant execute on function private.recipe_ingredients_valid(jsonb), private.recipe_steps_valid(jsonb)
  to authenticated, service_role;

create table if not exists public.recipes (
  id uuid primary key default gen_random_uuid(),
  title text not null
    check (char_length(title) between 1 and 160 and btrim(title) <> ''),
  servings integer not null default 2
    check (servings between 1 and 50),
  ingredients jsonb not null default '[]'::jsonb
    check (private.recipe_ingredients_valid(ingredients)),
  steps jsonb not null default '[]'::jsonb
    check (private.recipe_steps_valid(steps)),
  created_at timestamptz not null default now()
);

create index if not exists recipes_created_idx on public.recipes (created_at desc);

create table if not exists public.shopping_items (
  id uuid primary key default gen_random_uuid(),
  label text not null
    check (char_length(label) between 1 and 160 and btrim(label) <> ''),
  quantity text
    check (char_length(quantity) <= 60),
  recipe_id uuid references public.recipes (id) on delete set null,
  checked boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists shopping_items_recipe_idx on public.shopping_items (recipe_id);
create index if not exists shopping_items_created_idx on public.shopping_items (created_at);

create or replace trigger shopping_items_updated_at
  before update on public.shopping_items
  for each row execute function private.set_updated_at();

create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  text text not null
    check (char_length(text) between 1 and 500 and btrim(text) <> ''),
  author text
    check (char_length(author) <= 60),
  show_from timestamptz,
  expires_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists messages_created_idx on public.messages (created_at desc);

-- ---------------------------------------------------------------------------------------------
-- Commandes de Claude (voir docs/commandes-claude.md)
-- ---------------------------------------------------------------------------------------------

-- La liste blanche vit dans l'app : la base ne refuse que les actions mal formées.
create table if not exists public.commands (
  id uuid primary key default gen_random_uuid(),
  action text not null
    check (action ~ '^[a-z]+\.[a-z]+$' and char_length(action) <= 64),
  params jsonb not null default '{}'::jsonb
    check (jsonb_typeof(params) = 'object' and pg_column_size(params) <= 4096),
  status text not null default 'pending'
    check (status in ('pending', 'done', 'rejected', 'failed', 'expired')),
  result text
    check (char_length(result) <= 2000),
  source text not null default 'claude'
    check (source in ('claude', 'ntfy', 'totem')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists commands_pending_idx on public.commands (created_at) where status = 'pending';
create index if not exists commands_created_idx on public.commands (created_at desc);

-- Une commande naît toujours en attente, à l'heure du serveur : l'expiration à 10 minutes
-- se calcule sur cette date, quel que soit ce que l'auteur a écrit.
create or replace function private.commands_before_insert()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.status = 'pending';
  new.result = null;
  new.created_at = now();
  new.updated_at = now();
  return new;
end;
$$;

revoke execute on function private.commands_before_insert() from public, anon, authenticated;

create or replace trigger commands_before_insert
  before insert on public.commands
  for each row execute function private.commands_before_insert();

create or replace trigger commands_updated_at
  before update on public.commands
  for each row execute function private.set_updated_at();

-- ---------------------------------------------------------------------------------------------
-- Présence
-- ---------------------------------------------------------------------------------------------

create table if not exists public.presence_events (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('arrive', 'leave')),
  source text not null check (source in ('wifi', 'location', 'carplay')),
  created_at timestamptz not null default now()
);

create index if not exists presence_events_created_idx on public.presence_events (created_at desc);

-- ---------------------------------------------------------------------------------------------
-- Journal quotidien
-- ---------------------------------------------------------------------------------------------

-- Une ligne par fait marquant d'une journée, matière première des rapports de semaine et de mois.
--   day        : jour civil à Paris auquel le fait se rattache (pas forcément celui de created_at :
--                la consommation Linky de la veille se range à la veille).
--   kind       : type du fait, en minuscules avec points, par exemple presence.arrive,
--                presence.leave, command.done, timer.finished, recipe.cooked, energy.day, note.
--   payload    : détails propres au type, objet JSON court (durée, kWh, nom du minuteur...).
--   source     : qui a écrit la ligne (totem, claude, ntfy).
--   created_at : instant d'écriture.
create table if not exists public.daily_log (
  id uuid primary key default gen_random_uuid(),
  day date not null default ((now() at time zone 'Europe/Paris')::date),
  kind text not null
    check (kind ~ '^[a-z]+(\.[a-z_]+)*$' and char_length(kind) <= 64),
  payload jsonb not null default '{}'::jsonb
    check (jsonb_typeof(payload) = 'object' and pg_column_size(payload) <= 8192),
  source text not null default 'totem'
    check (source in ('totem', 'claude', 'ntfy')),
  created_at timestamptz not null default now()
);

create index if not exists daily_log_day_kind_idx on public.daily_log (day, kind);

-- ---------------------------------------------------------------------------------------------
-- Jetons des raccourcis iPhone : aucune policy, seules les fonctions ci-dessous les lisent.
-- ---------------------------------------------------------------------------------------------

create table if not exists public.device_tokens (
  name text primary key check (char_length(name) between 1 and 60),
  scope text not null check (scope in ('presence', 'all_off')),
  token_hash bytea not null check (length(token_hash) = 32),
  created_at timestamptz not null default now(),
  last_used_at timestamptz
);

create unique index if not exists device_tokens_hash_idx on public.device_tokens (token_hash);

-- ---------------------------------------------------------------------------------------------
-- RLS et droits
-- ---------------------------------------------------------------------------------------------

alter table public.members enable row level security;
alter table public.recipes enable row level security;
alter table public.shopping_items enable row level security;
alter table public.messages enable row level security;
alter table public.commands enable row level security;
alter table public.presence_events enable row level security;
alter table public.daily_log enable row level security;
alter table public.device_tokens enable row level security;

-- Personne ne s'ajoute aux membres par l'API : lecture de sa propre ligne seulement.
do $$
begin
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'members' and policyname = 'members_read_self'
  ) then
    create policy members_read_self on public.members
      for select to authenticated
      using (user_id = (select auth.uid()));
  end if;
end $$;

do $$
declare
  t text;
begin
  foreach t in array array['recipes', 'shopping_items', 'messages', 'commands', 'presence_events', 'daily_log'] loop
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

revoke all on public.members, public.recipes, public.shopping_items, public.messages,
  public.commands, public.presence_events, public.daily_log, public.device_tokens
  from anon, authenticated;

grant select on public.members to authenticated;
grant select, insert, update, delete on public.recipes, public.shopping_items, public.messages,
  public.commands, public.presence_events, public.daily_log
  to authenticated;

-- ---------------------------------------------------------------------------------------------
-- RPC des raccourcis iPhone, appelables avec la clé publishable (rôle anon) et un jeton dédié
-- ---------------------------------------------------------------------------------------------

create or replace function private.device_token_valid(p_token text, p_scope text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_name text;
begin
  if p_token is null or char_length(p_token) < 32 then
    return false;
  end if;
  update public.device_tokens
     set last_used_at = now()
   where scope = p_scope
     and token_hash = pg_catalog.sha256(convert_to(p_token, 'UTF8'))
  returning name into v_name;
  return v_name is not null;
end;
$$;

revoke execute on function private.device_token_valid(text, text) from public, anon, authenticated;

-- Arrivée ou départ signalé par l'iPhone. Anti-rebond : un même kind reçu moins de 60 s après
-- le précédent est ignoré (deux déclencheurs, Wi-Fi et position, peuvent se suivre).
create or replace function public.record_presence(p_token text, p_kind text, p_source text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.device_token_valid(p_token, 'presence') then
    raise exception 'jeton invalide' using errcode = '42501';
  end if;
  if p_kind is null or p_kind not in ('arrive', 'leave') then
    raise exception 'kind attendu : arrive ou leave' using errcode = '22023';
  end if;
  if p_source is null or p_source not in ('wifi', 'location', 'carplay') then
    raise exception 'source attendue : wifi, location ou carplay' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext('totem.record_presence'));
  if exists (
    select 1 from public.presence_events
    where kind = p_kind and created_at > now() - interval '60 seconds'
  ) then
    return 'ignoré';
  end if;

  insert into public.presence_events (kind, source) values (p_kind, p_source);
  return 'enregistré';
end;
$$;

revoke execute on function public.record_presence(text, text, text) from public, anon, authenticated;
grant execute on function public.record_presence(text, text, text) to anon;

-- Bouton « Éteindre » de la notification « Lampes oubliées », via un raccourci iPhone :
-- aucun secret ne transite par ntfy. Renvoie l'id de la commande (la même si une demande
-- identique attend déjà depuis moins de 60 s).
create or replace function public.request_all_off(p_token text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  if not private.device_token_valid(p_token, 'all_off') then
    raise exception 'jeton invalide' using errcode = '42501';
  end if;

  perform pg_advisory_xact_lock(hashtext('totem.request_all_off'));
  select id into v_id
    from public.commands
   where action = 'all.off' and source = 'ntfy' and status = 'pending'
     and created_at > now() - interval '60 seconds'
   order by created_at desc
   limit 1;
  if v_id is not null then
    return v_id;
  end if;

  insert into public.commands (action, params, source)
  values ('all.off', '{}'::jsonb, 'ntfy')
  returning id into v_id;
  return v_id;
end;
$$;

revoke execute on function public.request_all_off(text) from public, anon, authenticated;
grant execute on function public.request_all_off(text) to anon;

-- ---------------------------------------------------------------------------------------------
-- Realtime : Totem écoute ces tables. La RLS s'applique à chaque abonné connecté.
-- ---------------------------------------------------------------------------------------------

do $$
declare
  t text;
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    create publication supabase_realtime;
  end if;
  foreach t in array array['recipes', 'shopping_items', 'messages', 'commands', 'presence_events'] loop
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t
    ) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;
