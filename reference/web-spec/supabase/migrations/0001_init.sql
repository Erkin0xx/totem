-- Schema initial de Totem. PAS ENCORE APPLIQUE : aucun projet Supabase n'est relie (voir docs/decisions/004).
-- Modele d'acces : un foyer, une poignee de comptes. Tout membre lit et ecrit tout ; hors membres, rien.

create table if not exists public.members (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
alter table public.members enable row level security;
drop policy if exists members_read_self on public.members;
create policy members_read_self on public.members
  for select to authenticated using (user_id = (select auth.uid()));

create or replace function public.is_member()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.members where user_id = (select auth.uid()));
$$;
revoke execute on function public.is_member() from public, anon;
grant execute on function public.is_member() to authenticated;

create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create table if not exists public.lamps (
  hue_id text primary key,
  name text not null,
  room text not null,
  x numeric(5, 2) not null check (x >= 0),
  y numeric(5, 2) not null check (y >= 0),
  updated_at timestamptz not null default now()
);

create table if not exists public.recipes (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  servings integer not null check (servings > 0),
  ingredients jsonb not null default '[]'::jsonb,
  steps jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now()
);

create table if not exists public.shopping_items (
  id uuid primary key default gen_random_uuid(),
  label text not null,
  quantity text,
  recipe_id uuid references public.recipes(id) on delete set null,
  checked boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists shopping_items_recipe_idx on public.shopping_items (recipe_id);

create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  text text not null,
  author text,
  show_from timestamptz,
  expires_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.mode_settings (
  name text primary key check (name in ('reveil', 'bonne-nuit', 'invite', 'concentration')),
  enabled boolean not null default false,
  settings jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

create table if not exists public.parcels (
  id uuid primary key default gen_random_uuid(),
  tracking_number text not null,
  carrier text,
  label text not null,
  last_status text,
  created_at timestamptz not null default now()
);

-- Jeton OAuth Hue : une seule ligne, aucune policy. Seule la cle secrete (route serveur) y accede.
create table if not exists public.hue_auth (
  id integer primary key default 1 check (id = 1),
  access_token text not null,
  refresh_token text not null,
  application_key text not null,
  expires_at timestamptz not null,
  updated_at timestamptz not null default now()
);
alter table public.hue_auth enable row level security;

do $$
declare
  t text;
begin
  foreach t in array array['lamps', 'recipes', 'shopping_items', 'messages', 'mode_settings', 'parcels'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists %I on public.%I', t || '_members', t);
    execute format(
      'create policy %I on public.%I for all to authenticated using ((select public.is_member())) with check ((select public.is_member()))',
      t || '_members', t
    );
  end loop;
end $$;

drop trigger if exists lamps_updated_at on public.lamps;
create trigger lamps_updated_at before update on public.lamps
  for each row execute function public.set_updated_at();
drop trigger if exists mode_settings_updated_at on public.mode_settings;
create trigger mode_settings_updated_at before update on public.mode_settings
  for each row execute function public.set_updated_at();
drop trigger if exists hue_auth_updated_at on public.hue_auth;
create trigger hue_auth_updated_at before update on public.hue_auth
  for each row execute function public.set_updated_at();
