-- Totem : rapports et mails importants (lot V2-9). À appliquer après 0001_init.sql.
--
-- Mails importants résumés par Claude, que Totem affiche et marque faits ou ignorés.
-- Les rapports de la semaine et du mois n'ont pas de table propre : Totem les dépose dans
-- public.daily_log (0001), kind report.week ou report.month.
-- Même règles que 0001 : idempotente (if not exists, create or replace, blocs do qui lisent le
-- catalogue), aucun drop, droits réservés aux membres par la RLS, fonctions en search_path vide.
-- Ne touche pas aux jetons des raccourcis. Contrat d'écriture pour Claude : docs/commandes-claude.md.

-- ---------------------------------------------------------------------------------------------
-- Mails importants
-- ---------------------------------------------------------------------------------------------

-- Un mail qui demande une action.
--   sender      : expéditeur tel qu'affiché, « Nom <adresse> » accepté.
--   subject     : objet du mail.
--   summary     : résumé en une ou deux phrases.
--   action      : ce qu'il faut faire, facultatif (« Payer la facture »).
--   due_on      : échéance, jour civil, facultative.
--   status      : todo à l'insertion (imposé par la base), puis done ou ignored par Totem.
--   message_id  : identifiant du mail chez Gmail, facultatif ; unique pour éviter les doublons.
--   received_at : réception du mail, facultative.
create table if not exists public.mail_digests (
  id uuid primary key default gen_random_uuid(),
  sender text not null
    check (char_length(sender) between 1 and 200 and btrim(sender) <> ''),
  subject text not null
    check (char_length(subject) between 1 and 300 and btrim(subject) <> ''),
  summary text not null default ''
    check (char_length(summary) <= 1000),
  action text
    check (char_length(action) <= 300),
  due_on date,
  status text not null default 'todo'
    check (status in ('todo', 'done', 'ignored')),
  message_id text
    check (char_length(message_id) between 1 and 300),
  received_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint mail_digests_message_id_key unique (message_id)
);

create index if not exists mail_digests_todo_idx on public.mail_digests (created_at desc) where status = 'todo';

-- Un mail naît toujours à traiter, à l'heure du serveur.
create or replace function private.mail_digests_before_insert()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.status = 'todo';
  new.created_at = now();
  new.updated_at = now();
  return new;
end;
$$;

revoke execute on function private.mail_digests_before_insert() from public, anon, authenticated;

create or replace trigger mail_digests_before_insert
  before insert on public.mail_digests
  for each row execute function private.mail_digests_before_insert();

create or replace trigger mail_digests_updated_at
  before update on public.mail_digests
  for each row execute function private.set_updated_at();

-- ---------------------------------------------------------------------------------------------
-- RLS et droits
-- ---------------------------------------------------------------------------------------------

alter table public.mail_digests enable row level security;

do $$
begin
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'mail_digests' and policyname = 'mail_digests_members_all'
  ) then
    create policy mail_digests_members_all on public.mail_digests
      for all to authenticated
      using ((select private.is_member())) with check ((select private.is_member()));
  end if;
end $$;

revoke all on public.mail_digests from anon, authenticated;
grant select, insert, update, delete on public.mail_digests to authenticated;

-- ---------------------------------------------------------------------------------------------
-- Realtime : canal totem-rapports côté Totem
-- ---------------------------------------------------------------------------------------------

do $$
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    create publication supabase_realtime;
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'mail_digests'
  ) then
    alter publication supabase_realtime add table public.mail_digests;
  end if;
end $$;
