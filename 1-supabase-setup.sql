-- =====================================================================
--  CABINET : comptes joueurs + sauvegarde en ligne (Supabase / Postgres)
--  A coller UNE SEULE FOIS dans Supabase > SQL Editor > Run.
--  Peut etre relance sans danger (ne supprime jamais les donnees).
-- =====================================================================

create extension if not exists pgcrypto with schema extensions;

-- ---------- Tables (inaccessibles directement depuis le jeu) ----------
create table if not exists public.players (
  id           uuid primary key default gen_random_uuid(),
  name         text        not null,
  name_key     text        not null unique,
  email        text,
  email_key    text unique,
  pass_hash    text        not null,
  save         jsonb       not null,
  rev          integer     not null default 1,
  fails        integer     not null default 0,
  locked_until timestamptz,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

create table if not exists public.sessions (
  token_hash text primary key,
  player_id  uuid        not null references public.players(id) on delete cascade,
  created_at timestamptz not null default now(),
  last_used  timestamptz not null default now()
);
create index if not exists sessions_player_idx on public.sessions(player_id);

alter table public.players  enable row level security;
alter table public.sessions enable row level security;
revoke all on public.players  from anon, authenticated;
revoke all on public.sessions from anon, authenticated;

-- ---------- Fonctions internes (non appelables depuis le jeu) ----------
create or replace function public._new_session(p_player uuid)
returns text
language plpgsql security definer set search_path = public, extensions
as $$
declare t text;
begin
  t := replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');
  insert into public.sessions(token_hash, player_id)
  values (encode(sha256(convert_to(t, 'UTF8')), 'hex'), p_player);
  return t;
end
$$;

create or replace function public._pid(p_token text)
returns uuid
language plpgsql security definer set search_path = public, extensions
as $$
declare pid uuid; h text;
begin
  h := encode(sha256(convert_to(coalesce(p_token, ''), 'UTF8')), 'hex');
  select player_id into pid
    from public.sessions
   where token_hash = h and last_used > now() - interval '90 days';
  if pid is null then
    return null;
  end if;
  update public.sessions set last_used = now()
   where token_hash = h and last_used < now() - interval '1 day';
  return pid;
end
$$;

revoke all on function public._new_session(uuid) from public, anon, authenticated;
revoke all on function public._pid(text)         from public, anon, authenticated;

-- ---------- Creer un compte ----------
create or replace function public.signup(p_name text, p_email text, p_pass text, p_save jsonb)
returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare
  n text; nk text; e text; ek text; pid uuid; tok text;
begin
  n := regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g');
  if char_length(n) < 3 or char_length(n) > 24 or position('@' in n) > 0 or n ~ '[<>]' then
    return jsonb_build_object('ok', false, 'error', 'bad_name');
  end if;
  nk := lower(n);

  e := btrim(coalesce(p_email, ''));
  if e = '' then
    e := null; ek := null;
  else
    ek := lower(e);
    if char_length(ek) > 120 or ek !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
      return jsonb_build_object('ok', false, 'error', 'bad_email');
    end if;
    e := ek;
  end if;

  if p_pass is null or char_length(p_pass) < 6 or char_length(p_pass) > 100 then
    return jsonb_build_object('ok', false, 'error', 'bad_pass');
  end if;

  if p_save is null or jsonb_typeof(p_save) <> 'object' or octet_length(p_save::text) > 800000 then
    return jsonb_build_object('ok', false, 'error', 'bad_save');
  end if;

  begin
    insert into public.players(name, name_key, email, email_key, pass_hash, save)
    values (n, nk, e, ek, crypt(p_pass, gen_salt('bf', 10)), p_save)
    returning id into pid;
  exception when unique_violation then
    if exists (select 1 from public.players where name_key = nk) then
      return jsonb_build_object('ok', false, 'error', 'name_taken');
    end if;
    return jsonb_build_object('ok', false, 'error', 'email_taken');
  end;

  tok := public._new_session(pid);
  return jsonb_build_object('ok', true, 'token', tok, 'rev', 1, 'name', n);
end
$$;

-- ---------- Se connecter (nom OU e-mail + mot de passe) ----------
create or replace function public.login(p_id text, p_pass text)
returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare
  k text; r public.players%rowtype; tok text; left_tries int;
begin
  k := lower(regexp_replace(btrim(coalesce(p_id, '')), '\s+', ' ', 'g'));
  if k = '' then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;

  if position('@' in k) > 0 then
    select * into r from public.players where email_key = k;
  else
    select * into r from public.players where name_key = k;
  end if;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;

  if r.locked_until is not null and r.locked_until > now() then
    return jsonb_build_object('ok', false, 'error', 'locked',
             'minutes', ceil(extract(epoch from (r.locked_until - now())) / 60)::int);
  end if;

  if r.pass_hash <> crypt(coalesce(p_pass, ''), r.pass_hash) then
    update public.players
       set locked_until = case when fails + 1 >= 5 then now() + interval '10 minutes' else null end,
           fails        = case when fails + 1 >= 5 then 0 else fails + 1 end
     where id = r.id;
    left_tries := greatest(0, 4 - r.fails);
    return jsonb_build_object('ok', false, 'error', 'wrong_password', 'left', left_tries);
  end if;

  update public.players set fails = 0, locked_until = null where id = r.id;
  tok := public._new_session(r.id);
  return jsonb_build_object('ok', true, 'token', tok, 'rev', r.rev, 'name', r.name, 'save', r.save);
end
$$;

-- ---------- Charger la sauvegarde ----------
create or replace function public.load_game(p_token text)
returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare pid uuid; r public.players%rowtype;
begin
  pid := public._pid(p_token);
  if pid is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_token');
  end if;
  select * into r from public.players where id = pid;
  return jsonb_build_object('ok', true, 'rev', r.rev, 'name', r.name, 'save', r.save);
end
$$;

-- ---------- Enregistrer la sauvegarde ----------
create or replace function public.save_game(p_token text, p_save jsonb, p_base_rev integer)
returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare pid uuid; newrev integer;
begin
  pid := public._pid(p_token);
  if pid is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_token');
  end if;
  if p_save is null or jsonb_typeof(p_save) <> 'object' or octet_length(p_save::text) > 800000 then
    return jsonb_build_object('ok', false, 'error', 'bad_save');
  end if;

  update public.players
     set save = p_save, rev = rev + 1, updated_at = now()
   where id = pid and rev = p_base_rev
  returning rev into newrev;

  if not found then
    select rev into newrev from public.players where id = pid;
    return jsonb_build_object('ok', false, 'error', 'conflict', 'rev', newrev);
  end if;
  return jsonb_build_object('ok', true, 'rev', newrev);
end
$$;

-- ---------- Changer le mot de passe ----------
create or replace function public.change_password(p_token text, p_old text, p_new text)
returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare pid uuid; r public.players%rowtype;
begin
  pid := public._pid(p_token);
  if pid is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_token');
  end if;
  if p_new is null or char_length(p_new) < 6 or char_length(p_new) > 100 then
    return jsonb_build_object('ok', false, 'error', 'bad_pass');
  end if;
  select * into r from public.players where id = pid;
  if r.locked_until is not null and r.locked_until > now() then
    return jsonb_build_object('ok', false, 'error', 'locked',
             'minutes', ceil(extract(epoch from (r.locked_until - now())) / 60)::int);
  end if;
  if r.pass_hash <> crypt(coalesce(p_old, ''), r.pass_hash) then
    update public.players
       set locked_until = case when fails + 1 >= 5 then now() + interval '10 minutes' else null end,
           fails        = case when fails + 1 >= 5 then 0 else fails + 1 end
     where id = pid;
    return jsonb_build_object('ok', false, 'error', 'wrong_password');
  end if;
  update public.players set pass_hash = crypt(p_new, gen_salt('bf', 10)), fails = 0, locked_until = null where id = pid;
  return jsonb_build_object('ok', true);
end
$$;

-- ---------- Se deconnecter ----------
create or replace function public.logout(p_token text)
returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
begin
  delete from public.sessions
   where token_hash = encode(sha256(convert_to(coalesce(p_token, ''), 'UTF8')), 'hex');
  return jsonb_build_object('ok', true);
end
$$;

-- ---------- Droits : seules ces 6 fonctions sont utilisables par le jeu ----------
grant execute on function public.signup(text, text, text, jsonb)          to anon, authenticated;
grant execute on function public.login(text, text)                         to anon, authenticated;
grant execute on function public.load_game(text)                           to anon, authenticated;
grant execute on function public.save_game(text, jsonb, integer)           to anon, authenticated;
grant execute on function public.change_password(text, text, text)         to anon, authenticated;
grant execute on function public.logout(text)                              to anon, authenticated;

notify pgrst, 'reload schema';
