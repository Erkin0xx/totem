# Spec Supabase (résumé de reference/web-spec)

Résumé de `supabase/migrations/0001_init.sql`, `src/lib/data/supabase*.ts`, `contracts/data.ts`, décision 004 et `docs/ops.md` de la référence.

## Constats

- `0001_init.sql` de la référence n'a **jamais été appliqué**. Totem écrit son propre `supabase/migrations/0001_init.sql` allégé, sans `drop`.
- **`daily_log` n'existe pas** dans la référence : à créer (journal quotidien, rapports semaine et mois). `meal_ideas` et `food_preferences` non plus, sans colonnes décrites : V2, migration ultérieure.
- Aucun type `enum` : `text` + `check`. Pas d'extension déclarée (`gen_random_uuid()` natif). Aucun `grant` explicite, aucune publication Realtime.
- La référence utilisait la clé secrète côté serveur : la RLS n'a jamais été éprouvée. L'app avec clé publishable et session sera la première à la traverser.

## Tables de la référence

| Table | Colonnes | Contraintes |
| --- | --- | --- |
| `members` | `user_id uuid pk references auth.users(id) on delete cascade`, `created_at timestamptz not null default now()` | RLS, policy `members_read_self` |
| `recipes` | `id uuid pk default gen_random_uuid()`, `title text not null`, `servings integer`, `ingredients jsonb default '[]'`, `steps jsonb default '[]'`, `created_at` | `check (servings > 0)` |
| `shopping_items` | `id`, `label text not null`, `quantity text`, `recipe_id uuid`, `checked boolean not null default false`, `created_at` | `references public.recipes(id) on delete set null`, index `shopping_items_recipe_idx (recipe_id)` |
| `messages` | `id`, `text text not null`, `author text`, `show_from timestamptz`, `expires_at timestamptz`, `created_at` | |
| à retirer | `lamps`, `mode_settings`, `parcels`, `hue_auth` et leurs triggers `*_updated_at`, policies et checks | |

Les longueurs (160, 500, 60…) n'étaient vérifiées que côté application : les ajouter en `check` SQL dans Totem.

## `is_member()` et RLS

```sql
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
```

Policy par table métier, créée en boucle `do $$` :

```sql
'create policy %I on public.%I for all to authenticated using ((select public.is_member())) with check ((select public.is_member()))'
```

`members` n'a qu'une policy de lecture : personne ne s'y ajoute par l'API. La migration n'insère aucun membre ; à faire à la main dans l'éditeur SQL, sans committer : `insert into public.members (user_id) select id from auth.users where email = '...';`

## DDL proposé pour Totem

```sql
create table if not exists public.commands (
  id uuid primary key default gen_random_uuid(),
  action text not null check (action ~ '^[a-z]+\.[a-z]+$' and char_length(action) <= 64),
  params jsonb not null default '{}'::jsonb check (jsonb_typeof(params) = 'object'),
  status text not null default 'pending'
    check (status in ('pending', 'done', 'rejected', 'failed', 'expired')),
  result text check (char_length(result) <= 2000),
  source text not null default 'claude' check (source in ('claude', 'ntfy', 'totem')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists commands_pending_idx on public.commands (created_at) where status = 'pending';
create trigger commands_updated_at before update on public.commands
  for each row execute function public.set_updated_at();

create table if not exists public.presence_events (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('arrive', 'leave')),
  source text not null check (source in ('wifi', 'location', 'carplay')),
  created_at timestamptz not null default now()
);
create index if not exists presence_events_created_idx on public.presence_events (created_at desc);
```

- `commands.source = 'ntfy'` : valeur héritée de l'ancien canal de notification, gardée dans la contrainte mais plus utilisée.
- Expiration à 10 min comparée à `created_at` (heure serveur) : tolérer un décalage avec l'horloge de l'iPad.
- La liste blanche reste dans l'app ; la regex bloque seulement les actions mal formées.
- Trigger `before insert` conseillé sur `commands` qui force `status = 'pending'` et `created_at = now()`.

Realtime, idempotent :

```sql
do $$
declare t text;
begin
  foreach t in array array['recipes', 'shopping_items', 'messages', 'commands', 'presence_events'] loop
    if not exists (select 1 from pg_publication_tables
                   where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;
```

`replica identity full` inutile : Totem a besoin des INSERT et UPDATE (ligne complète). Realtime applique la RLS par abonné : s'abonner après la connexion (le JWT de session est transmis par supabase-swift).

## Pièges

- **Grants** : écrire explicitement `grant select, insert, update, delete on <table> to authenticated;` et `revoke all on <table> from anon;`.
- **Fonctions `security definer`** : commencer par `revoke execute ... from public, anon, authenticated`, puis ne rendre le droit qu'au rôle visé ; `set search_path = ''` et noms qualifiés.
- **Inscriptions** à désactiver dans Auth.
- **Claude via le connecteur MCP** : exécute en rôle `postgres`, contourne la RLS ; seuls les `check` et triggers le contraignent.
- **Raccourcis iPhone** : jamais de clé secrète ; une session e-mail/mot de passe ne tient pas (JWT 1 h, jeton de rafraîchissement tournant, mot de passe en clair). Solution : RPC `security definer` appelée avec la clé publishable et un jeton dédié :

```sql
create table if not exists public.device_tokens (
  name text primary key,
  scope text not null check (scope in ('presence', 'all_off', 'share')), -- share : 0003_partage.sql
  token_hash bytea not null,
  created_at timestamptz not null default now()
);
alter table public.device_tokens enable row level security; -- aucune policy

create or replace function public.record_presence(p_token text, p_kind text, p_source text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.device_tokens
                 where scope = 'presence' and token_hash = sha256(convert_to(p_token, 'UTF8'))) then
    raise exception 'jeton invalide' using errcode = '42501';
  end if;
  insert into public.presence_events (kind, source) values (p_kind, p_source);
end $$;
revoke execute on function public.record_presence(text, text, text) from public, anon, authenticated;
grant execute on function public.record_presence(text, text, text) to anon;
```

Jeton généré par `openssl rand -hex 32`, seule l'empreinte insérée à la main, rien de committé. Appel : `POST /rest/v1/rpc/record_presence`, en-tête `apikey: <publishable>`, corps JSON. Limites : jeton au porteur stocké dans le raccourci (synchronisé iCloud) ; ajouter un anti-rebond (même `kind` il y a moins de 60 s : ignoré) ; révocation en supprimant la ligne ; un jeton volé ne permet que de simuler arrivées et départs.

- **Bouton « Éteindre » des lampes oubliées** : rien de ce qui passe par la notification ne porte de JWT ni de clé. Même mécanisme : RPC `request_all_off(p_token)` avec un jeton de scope `all_off`, appelée par le raccourci iPhone ouvert depuis la PWA, ou par la PWA elle-même avec un jeton gardé sur l'iPhone (décision 008).
