-- Totem : réveils de demain (lot D8). À appliquer après 0001_init.sql, avant ou après 0003_partage.sql.
--
-- Totem choisit sur l'iPad les alarmes de l'iPhone à activer pour le prochain réveil ; un raccourci
-- de l'iPhone lit ce choix par la RPC get_wake_alarms, avec un jeton dédié, puis active les alarmes
-- cochées et désactive les autres (docs/raccourcis.md §12, décision 026).
-- Même règles que 0001 : idempotente (if not exists, create or replace, blocs do qui lisent le
-- catalogue), droits réservés aux membres par la RLS, fonctions en search_path vide. Le seul drop
-- remplace la contrainte des scopes de device_tokens quand elle ne connaît pas encore 'wake' ; 0003
-- fait de même pour 'share', avec la même liste complète : l'ordre de rejeu est indifférent.
--
-- Après l'application, à faire à la main dans l'éditeur SQL (détail dans docs/raccourcis.md §12) :
--
--   openssl rand -hex 32                      -> jeton, à donner au raccourci « Réveils de demain »
--   printf %s '<jeton>' | shasum -a 256       -> empreinte hexadécimale
--
--   insert into public.device_tokens (name, scope, token_hash)
--   values ('iphone-reveils', 'wake', decode('<empreinte hexadécimale>', 'hex'));
--
-- Appel : POST <url du projet>/rest/v1/rpc/get_wake_alarms, en-tête apikey: <clé publishable>,
-- corps {"p_token": "..."}.

-- ---------------------------------------------------------------------------------------------
-- Jetons : nouveau scope 'wake', lecture seule du choix des réveils
-- ---------------------------------------------------------------------------------------------

-- Contrainte des scopes partagée avec les autres migrations : réécrite seulement si elle ne connaît pas
-- encore 'wake', toujours avec la liste complète. Rejouer 0003 et 0006 dans n'importe quel ordre ne
-- retire donc jamais un scope.
do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.device_tokens'::regclass and conname = 'device_tokens_scope_check'
      and pg_get_constraintdef(oid) like '%''wake''%'
  ) then
    alter table public.device_tokens drop constraint if exists device_tokens_scope_check;
    alter table public.device_tokens
      add constraint device_tokens_scope_check check (scope in ('presence', 'all_off', 'share', 'wake'));
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------
-- Choix des réveils, une ligne par matin
-- ---------------------------------------------------------------------------------------------

-- Libellés des alarmes de l'iPhone : « Totem 7:15 », heure sans zéro devant, minutes sur deux
-- chiffres, douze au plus. Même règle que WakeAlarmRules.label côté Totem.
create or replace function private.wake_labels_valid(p_labels text[])
returns boolean
language sql
immutable
set search_path = ''
as $$
  select case
    when p_labels is null then false
    when cardinality(p_labels) > 12 then false
    else not exists (
      select 1
      from unnest(p_labels) as l(label)
      where label is null or label !~ '^Totem ([1-9]|1[0-9]|2[0-3]|0):[0-5][0-9]$'
    )
  end;
$$;

revoke execute on function private.wake_labels_valid(text[]) from public, anon, authenticated;
grant execute on function private.wake_labels_valid(text[]) to authenticated, service_role;

--   day        : jour civil à Paris du réveil concerné.
--   labels     : toutes les alarmes déclarées dans Totem ce jour-là.
--   enabled    : celles à activer, prises dans labels ; vide : aucun réveil.
--   is_default : vrai quand Totem a posé le choix par défaut (statut du jour, férié, réveil
--                habituel) ; faux dès qu'Erki a choisi. Totem ne réécrit jamais un choix d'Erki.
--   reason     : raison d'un défaut sans réveil (« RTT », « Jour de Noël »), facultative.
create table if not exists public.wake_alarm_choices (
  day date primary key,
  labels text[] not null default '{}'
    check (private.wake_labels_valid(labels)),
  enabled text[] not null default '{}'
    check (private.wake_labels_valid(enabled) and enabled <@ labels),
  is_default boolean not null default true,
  reason text
    check (char_length(reason) between 1 and 80),
  updated_at timestamptz not null default now()
);

create or replace trigger wake_alarm_choices_updated_at
  before insert or update on public.wake_alarm_choices
  for each row execute function private.set_updated_at();

-- Un choix d'Erki n'est jamais remplacé par un défaut : Totem pose le défaut en tâche de fond et
-- pourrait le faire juste après qu'Erki a choisi (lecture faite avant son choix). La mise à jour est
-- alors ignorée sans erreur (return null), y compris dans un upsert de PostgREST. Pour revenir au
-- défaut, Totem efface d'abord la ligne d'Erki.
create or replace function private.wake_alarm_choices_keep_manual()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if not old.is_default and new.is_default then
    return null;
  end if;
  return new;
end;
$$;

revoke execute on function private.wake_alarm_choices_keep_manual() from public, anon, authenticated;

create or replace trigger wake_alarm_choices_keep_manual
  before update on public.wake_alarm_choices
  for each row execute function private.wake_alarm_choices_keep_manual();

-- Une ligne par jour : chaque écriture retire celles de plus de 30 jours, la table ne grossit pas.
create or replace function private.wake_alarm_choices_purge()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  delete from public.wake_alarm_choices
   where day < (now() at time zone 'Europe/Paris')::date - 30;
  return null;
end;
$$;

revoke execute on function private.wake_alarm_choices_purge() from public, anon, authenticated;

create or replace trigger wake_alarm_choices_purge
  after insert on public.wake_alarm_choices
  for each statement execute function private.wake_alarm_choices_purge();

-- ---------------------------------------------------------------------------------------------
-- RLS et droits
-- ---------------------------------------------------------------------------------------------

alter table public.wake_alarm_choices enable row level security;

do $$
begin
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'wake_alarm_choices'
      and policyname = 'wake_alarm_choices_members_all'
  ) then
    create policy wake_alarm_choices_members_all on public.wake_alarm_choices
      for all to authenticated
      using ((select private.is_member())) with check ((select private.is_member()));
  end if;
end $$;

revoke all on public.wake_alarm_choices from anon, authenticated;
grant select, insert, update, delete on public.wake_alarm_choices to authenticated;

-- ---------------------------------------------------------------------------------------------
-- RPC du raccourci « Réveils de demain », appelable avec la clé publishable et le jeton 'wake'
-- ---------------------------------------------------------------------------------------------

-- Choix du prochain réveil. Le jour visé est demain, ou aujourd'hui avant 4 h du matin à Paris
-- (WakeAlarmRules.cutoffHour) : un raccourci lancé à 0 h 30 par la mise en charge règle encore
-- les alarmes du matin qui vient. Réponse :
--   {"statut": "ok", "jour": "2026-12-09", "alarmes": {"Totem 7:15": "oui", "Totem 8:00": "non"},
--    "actives": "Totem 7:15", "defaut": false, "raison": null}
-- ou {"statut": "aucun", ...} sans ligne pour ce jour : le raccourci ne touche alors à rien, pour ne
-- jamais couper un réveil faute de choix.
create or replace function public.get_wake_alarms(p_token text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_day date;
  v_row public.wake_alarm_choices;
  v_alarms jsonb;
begin
  if not private.device_token_valid(p_token, 'wake') then
    raise exception 'jeton invalide' using errcode = '42501';
  end if;
  v_day := ((now() at time zone 'Europe/Paris') - interval '4 hours')::date + 1;

  select * into v_row from public.wake_alarm_choices where day = v_day;
  if not found then
    return jsonb_build_object('statut', 'aucun', 'jour', v_day, 'alarmes', '{}'::jsonb,
                              'actives', '', 'defaut', null, 'raison', null);
  end if;

  select coalesce(jsonb_object_agg(l.label, case when l.label = any (v_row.enabled) then 'oui' else 'non' end),
                  '{}'::jsonb)
    into v_alarms
    from unnest(v_row.labels) as l(label);

  return jsonb_build_object('statut', 'ok', 'jour', v_day, 'alarmes', v_alarms,
                            'actives', array_to_string(v_row.enabled, ', '),
                            'defaut', v_row.is_default, 'raison', v_row.reason);
end;
$$;

revoke execute on function public.get_wake_alarms(text) from public, anon, authenticated;
grant execute on function public.get_wake_alarms(text) to anon;
