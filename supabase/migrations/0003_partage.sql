-- Totem : partage (lot V2-6). Mot et article de courses envoyés depuis l'iPhone de sa copine.
--
-- Suppose 0001_init.sql appliquée. Rejouable comme elle : if not exists, create or replace,
-- blocs do qui lisent le catalogue. Le seul drop remplace la contrainte des scopes de
-- device_tokens quand elle ne connaît pas encore 'share' ; 0006 fait de même pour 'wake', avec la
-- même liste complète : l'ordre de rejeu est indifférent.
--
-- Après l'application, à faire à la main dans l'éditeur SQL (détail dans docs/raccourcis.md §10) :
--
--   openssl rand -hex 32                      -> jeton, à coller dans ses deux raccourcis
--   printf %s '<jeton>' | shasum -a 256       -> empreinte hexadécimale
--
--   insert into public.device_tokens (name, scope, token_hash, display_name)
--   values ('iphone-partage', 'share', decode('<empreinte hexadécimale>', 'hex'), '<son prénom>');
--
-- display_name est l'auteur affiché sur Totem : l'appelant ne le choisit jamais.
--
-- Codes d'erreur : 42501 (jeton) donne 401, 22023 (texte) 400 ; PT429 et PT409 sont des codes
-- PostgREST qui fixent le statut HTTP (429 trop d'envois, 409 liste pleine).
--
-- Appels : POST <url du projet>/rest/v1/rpc/post_message, en-tête apikey: <clé publishable>,
-- corps {"p_token": "...", "p_text": "..."} ; rpc/add_shopping_item avec
-- {"p_token": "...", "p_name": "...", "p_quantity": "..."} (p_quantity facultatif).

-- ---------------------------------------------------------------------------------------------
-- Jetons : nouveau scope 'share', nom affiché porté par le jeton
-- ---------------------------------------------------------------------------------------------

alter table public.device_tokens
  add column if not exists display_name text
    check (char_length(display_name) between 1 and 60 and btrim(display_name) <> '');

-- Contrainte des scopes partagée avec les autres migrations : réécrite seulement si elle ne connaît pas
-- encore 'share', toujours avec la liste complète. Rejouer 0003 et 0006 dans n'importe quel ordre ne
-- retire donc jamais un scope.
do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.device_tokens'::regclass and conname = 'device_tokens_scope_check'
      and pg_get_constraintdef(oid) like '%''share''%'
  ) then
    alter table public.device_tokens drop constraint if exists device_tokens_scope_check;
    alter table public.device_tokens
      add constraint device_tokens_scope_check check (scope in ('presence', 'all_off', 'share', 'wake'));
  end if;
end $$;

-- Un jeton de partage sans nom donnerait des mots anonymes : refusé dès l'insertion.
do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.device_tokens'::regclass and conname = 'device_tokens_share_named'
  ) then
    alter table public.device_tokens
      add constraint device_tokens_share_named check (scope <> 'share' or display_name is not null);
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------
-- Auteur des articles de courses (null : ajouté sur Totem ou par une recette)
-- ---------------------------------------------------------------------------------------------

alter table public.shopping_items
  add column if not exists author text
    check (char_length(author) between 1 and 60);

create index if not exists shopping_items_author_created_idx
  on public.shopping_items (author, created_at) where author is not null;
create index if not exists messages_author_created_idx
  on public.messages (author, created_at) where author is not null;

-- ---------------------------------------------------------------------------------------------
-- Fonctions privées
-- ---------------------------------------------------------------------------------------------

-- Comme private.device_token_valid, mais renvoie le nom affiché du jeton (null si le jeton est
-- faux, révoqué ou d'un autre scope).
create or replace function private.device_token_author(p_token text, p_scope text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_author text;
begin
  if p_token is null or char_length(p_token) not between 32 and 256 then
    return null;
  end if;
  update public.device_tokens
     set last_used_at = now()
   where scope = p_scope
     and token_hash = pg_catalog.sha256(convert_to(p_token, 'UTF8'))
  returning coalesce(display_name, name) into v_author;
  return v_author;
end;
$$;

revoke execute on function private.device_token_author(text, text) from public, anon, authenticated;

-- Texte reçu d'un raccourci, mis en NFC : retours chariot unifiés, tabulations et espaces
-- insécables changés en espaces, caractères invisibles retirés (contrôles C0 et C1, trait d'union
-- conditionnel, marques et isolats de direction qui peuvent retourner l'affichage, séparateurs de
-- ligne et de paragraphe Unicode, espaces sans largeur), espaces répétés réduits, bords nettoyés.
-- p_multiline faux : les sauts de ligne deviennent des espaces.
create or replace function private.clean_shared_text(p_text text, p_multiline boolean)
returns text
language sql
immutable
set search_path = ''
as $$
  select nullif(
    btrim(
      regexp_replace(
        regexp_replace(
          regexp_replace(
            regexp_replace(
              regexp_replace(
                case when p_multiline
                  then regexp_replace(normalize(p_text, NFC), '\r\n?', E'\n', 'g')
                  else regexp_replace(normalize(p_text, NFC), '[\r\n]+', ' ', 'g')
                end,
                '[\t\u00a0\u202f]', ' ', 'g'),
              '[\x01-\x08\x0b-\x1f\x7f-\x9f\u00ad\u061c\u200b-\u200f\u2028-\u202e\u2060-\u2064\u2066-\u2069\ufeff]', '', 'g'),
            ' {2,}', ' ', 'g'),
          ' *\n *', E'\n', 'g'),
        '\n{3,}', E'\n\n', 'g'),
      E' \n'),
    '');
$$;

-- Clé de dédoublonnage des courses, alignée sur String.matchKey de Totem : NFC, sans casse, sans
-- accents, espaces internes réduits à un seul, sans espaces autour. Pas d'extension unaccent :
-- elle transformerait aussi « œ » en « oe », ce que Totem ne fait pas. Les majuscules accentuées
-- sont dans la table de translate parce que lower() ne les abaisse pas sous une collation C ; la
-- table reprend les lettres latines à décomposition canonique (Latin-1, Latin étendu A, ș et ț).
create or replace function private.shopping_match_key(p_label text)
returns text
language sql
immutable
set search_path = ''
as $$
  select translate(
    lower(btrim(regexp_replace(normalize(p_label, NFC), '[\s\u00a0\u202f]+', ' ', 'g'))),
    'ÀÁÂÃÄÅÇÈÉÊËÌÍÎÏÑÒÓÔÕÖÙÚÛÜÝàáâãäåçèéêëìíîïñòóôõöùúûüýÿĀāĂăĄąĆćĈĉĊċČčĎďĒēĔĕĖėĘęĚěĜĝĞğĠġĢģĤĥĨĩĪīĬĭĮįİĴĵĶķĹĺĻļĽľŃńŅņŇňŌōŎŏŐőŔŕŖŗŘřŚśŜŝŞşŠšŢţŤťŨũŪūŬŭŮůŰűŲųŴŵŶŷŸŹźŻżŽžȘșȚțŒÆ',
    'aaaaaaceeeeiiiinooooouuuuyaaaaaaceeeeiiiinooooouuuuyyaaaaaaccccccccddeeeeeeeeeegggggggghhiiiiiiiiijjkkllllllnnnnnnoooooorrrrrrssssssssttttuuuuuuuuuuuuwwyyyzzzzzzssttœæ');
$$;

revoke execute on function private.clean_shared_text(text, boolean) from public, anon, authenticated;
revoke execute on function private.shopping_match_key(text) from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- RPC du partage, appelables avec la clé publishable (rôle anon) et le jeton 'share'
-- ---------------------------------------------------------------------------------------------

-- Mot affiché sur l'accueil de Totem pendant 24 h. 280 caractères au plus après nettoyage.
-- Anti-rafale : le même texte reçu moins de 10 minutes après est ignoré ; au-delà de 5 mots en
-- 10 minutes, refus. Chaque mot reçu purge aussi les messages expirés depuis plus de 7 jours
-- (de toute source) : la table ne grossit pas sans fin.
create or replace function public.post_message(p_token text, p_text text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_author text;
  v_text text;
begin
  v_author := private.device_token_author(p_token, 'share');
  if v_author is null then
    raise exception 'jeton invalide' using errcode = '42501';
  end if;
  -- Borne avant nettoyage : les expressions régulières ne travaillent pas sur un texte énorme.
  if p_text is null or char_length(p_text) > 2000 then
    raise exception 'mot vide ou trop long (280 caractères au plus)' using errcode = '22023';
  end if;
  v_text := private.clean_shared_text(p_text, true);
  if v_text is null or char_length(v_text) > 280 then
    raise exception 'mot vide ou trop long (280 caractères au plus)' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext('totem.post_message'));
  if exists (
    select 1 from public.messages
    where author = v_author and text = v_text and created_at > now() - interval '10 minutes'
  ) then
    return 'déjà reçu';
  end if;
  if (
    select count(*) from public.messages
    where author = v_author and created_at > now() - interval '10 minutes'
  ) >= 5 then
    raise exception 'trop de mots d''un coup, réessayer dans quelques minutes' using errcode = 'PT429';
  end if;

  delete from public.messages where expires_at < now() - interval '7 days';
  insert into public.messages (text, author, expires_at)
  values (v_text, v_author, now() + interval '24 hours');
  return 'envoyé';
end;
$$;

revoke execute on function public.post_message(text, text) from public, anon, authenticated;
grant execute on function public.post_message(text, text) to anon;

-- Article ajouté à la liste de courses, avec son auteur. Même règle que Totem : un article non
-- coché de même libellé (sans casse ni accents) est déjà dans la liste, rien n'est ajouté ni
-- modifié ; un article coché compte comme acheté. Anti-rafale : 20 articles par 10 minutes
-- et par auteur, 300 articles non cochés au plus dans la liste.
create or replace function public.add_shopping_item(p_token text, p_name text, p_quantity text default null)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_author text;
  v_label text;
  v_quantity text;
begin
  v_author := private.device_token_author(p_token, 'share');
  if v_author is null then
    raise exception 'jeton invalide' using errcode = '42501';
  end if;
  if p_name is null or char_length(p_name) > 1000 or char_length(coalesce(p_quantity, '')) > 1000 then
    raise exception 'article vide ou trop long (160 caractères au plus)' using errcode = '22023';
  end if;
  v_label := private.clean_shared_text(p_name, false);
  if v_label is null or char_length(v_label) > 160 then
    raise exception 'article vide ou trop long (160 caractères au plus)' using errcode = '22023';
  end if;
  v_quantity := private.clean_shared_text(p_quantity, false);
  if char_length(v_quantity) > 60 then
    raise exception 'quantité trop longue (60 caractères au plus)' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext('totem.add_shopping_item'));
  if exists (
    select 1 from public.shopping_items
    where not checked and private.shopping_match_key(label) = private.shopping_match_key(v_label)
  ) then
    return 'déjà dans la liste';
  end if;
  if (
    select count(*) from public.shopping_items
    where author = v_author and created_at > now() - interval '10 minutes'
  ) >= 20 then
    raise exception 'trop d''articles d''un coup, réessayer dans quelques minutes' using errcode = 'PT429';
  end if;
  if (select count(*) from public.shopping_items where not checked) >= 300 then
    raise exception 'liste de courses pleine' using errcode = 'PT409';
  end if;

  insert into public.shopping_items (label, quantity, author)
  values (v_label, v_quantity, v_author);
  return 'ajouté';
end;
$$;

revoke execute on function public.add_shopping_item(text, text, text) from public, anon, authenticated;
grant execute on function public.add_shopping_item(text, text, text) to anon;
