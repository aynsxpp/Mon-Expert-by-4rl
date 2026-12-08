-- =====================================================================
--  CABINET : mot de passe oublie (code a 6 chiffres envoye par e-mail)
--  A coller UNE SEULE FOIS dans Supabase > SQL Editor > Run,
--  APRES le fichier 1-supabase-setup.sql. Peut etre relance sans danger.
-- =====================================================================

create extension if not exists pg_net with schema extensions;

-- ---------- Reglages prives (cle Brevo, adresse expediteur) ----------
create table if not exists public.app_config (
  key   text primary key,
  value text not null
);
alter table public.app_config enable row level security;
revoke all on public.app_config from anon, authenticated;

-- ---------- Codes de reinitialisation ----------
create table if not exists public.reset_codes (
  player_id  uuid primary key references public.players(id) on delete cascade,
  code_hash  text        not null,
  expires_at timestamptz not null,
  attempts   integer     not null default 0,
  sent_at    timestamptz not null default now(),
  day_start  timestamptz not null default now(),
  day_count  integer     not null default 1
);
alter table public.reset_codes enable row level security;
revoke all on public.reset_codes from anon, authenticated;

-- ---------- Demander un code (envoye par e-mail) ----------
create or replace function public.request_reset(p_email text)
returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare
  k text; r public.players%rowtype; rc public.reset_codes%rowtype;
  bkey text; frm text; b bytea; code text; dstart timestamptz; dcount integer;
begin
  k := lower(btrim(coalesce(p_email, '')));
  if k = '' or char_length(k) > 120 or k !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    return jsonb_build_object('ok', false, 'error', 'bad_email');
  end if;

  select value into bkey from public.app_config where key = 'brevo_key';
  select value into frm  from public.app_config where key = 'mail_from';
  if bkey is null or frm is null then
    return jsonb_build_object('ok', false, 'error', 'mail_not_configured');
  end if;

  select * into r from public.players where email_key = k;
  if not found then
    return jsonb_build_object('ok', true);   -- meme reponse : on ne revele rien
  end if;

  dstart := now(); dcount := 1;
  select * into rc from public.reset_codes where player_id = r.id;
  if found then
    if rc.sent_at > now() - interval '60 seconds' then
      return jsonb_build_object('ok', true);
    end if;
    if rc.day_start > now() - interval '1 day' then
      if rc.day_count >= 8 then
        return jsonb_build_object('ok', true);
      end if;
      dstart := rc.day_start; dcount := rc.day_count + 1;
    end if;
  end if;

  b := gen_random_bytes(4);
  code := lpad((((get_byte(b,0)::bigint * 16777216) + (get_byte(b,1) * 65536) + (get_byte(b,2) * 256) + get_byte(b,3)) % 1000000)::text, 6, '0');

  insert into public.reset_codes(player_id, code_hash, expires_at, attempts, sent_at, day_start, day_count)
  values (r.id, encode(sha256(convert_to(code || ':' || r.id::text, 'UTF8')), 'hex'),
          now() + interval '15 minutes', 0, now(), dstart, dcount)
  on conflict (player_id) do update
     set code_hash = excluded.code_hash, expires_at = excluded.expires_at, attempts = 0,
         sent_at = excluded.sent_at, day_start = excluded.day_start, day_count = excluded.day_count;

  perform net.http_post(
    url     := 'https://api.brevo.com/v3/smtp/email',
    headers := jsonb_build_object('api-key', bkey, 'content-type', 'application/json', 'accept', 'application/json'),
    body    := jsonb_build_object(
      'sender',  jsonb_build_object('name', 'Cabinet', 'email', frm),
      'to',      jsonb_build_array(jsonb_build_object('email', r.email)),
      'subject', 'Votre code de réinitialisation : ' || code,
      'htmlContent', '<p>Bonjour,</p><p>Votre code pour réinitialiser votre mot de passe est :</p><p style="font-size:28px;letter-spacing:4px"><b>' || code || '</b></p><p>Il est valable 15 minutes. Si vous n’êtes pas à l’origine de cette demande, ignorez ce message.</p>',
      'textContent', 'Votre code de réinitialisation : ' || code || ' (valable 15 minutes). Si vous n''avez rien demandé, ignorez ce message.'
    )
  );
  return jsonb_build_object('ok', true);
end
$$;

-- ---------- Choisir un nouveau mot de passe avec le code ----------
create or replace function public.reset_password(p_email text, p_code text, p_new text)
returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare
  k text; r public.players%rowtype; rc public.reset_codes%rowtype;
begin
  if p_new is null or char_length(p_new) < 6 or char_length(p_new) > 100 then
    return jsonb_build_object('ok', false, 'error', 'bad_pass');
  end if;
  k := lower(btrim(coalesce(p_email, '')));
  select * into r from public.players where email_key = k;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'bad_code');
  end if;
  select * into rc from public.reset_codes where player_id = r.id;
  if not found or rc.expires_at < now() or rc.attempts >= 5 then
    return jsonb_build_object('ok', false, 'error', 'bad_code');
  end if;
  if rc.code_hash <> encode(sha256(convert_to(btrim(coalesce(p_code, '')) || ':' || r.id::text, 'UTF8')), 'hex') then
    update public.reset_codes set attempts = attempts + 1 where player_id = r.id;
    return jsonb_build_object('ok', false, 'error', 'bad_code');
  end if;

  update public.players
     set pass_hash = crypt(p_new, gen_salt('bf', 10)), fails = 0, locked_until = null
   where id = r.id;
  delete from public.sessions    where player_id = r.id;
  delete from public.reset_codes where player_id = r.id;
  return jsonb_build_object('ok', true);
end
$$;

-- ---------- Ajouter / changer son e-mail de recuperation ----------
create or replace function public.set_email(p_token text, p_pass text, p_email text)
returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare pid uuid; r public.players%rowtype; e text; ek text;
begin
  pid := public._pid(p_token);
  if pid is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_token');
  end if;
  select * into r from public.players where id = pid;
  if r.locked_until is not null and r.locked_until > now() then
    return jsonb_build_object('ok', false, 'error', 'locked',
             'minutes', ceil(extract(epoch from (r.locked_until - now())) / 60)::int);
  end if;
  if r.pass_hash <> crypt(coalesce(p_pass, ''), r.pass_hash) then
    update public.players
       set locked_until = case when fails + 1 >= 5 then now() + interval '10 minutes' else null end,
           fails        = case when fails + 1 >= 5 then 0 else fails + 1 end
     where id = pid;
    return jsonb_build_object('ok', false, 'error', 'wrong_password');
  end if;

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

  begin
    update public.players set email = e, email_key = ek where id = pid;
  exception when unique_violation then
    return jsonb_build_object('ok', false, 'error', 'email_taken');
  end;
  return jsonb_build_object('ok', true);
end
$$;

-- ---------- Outil pour VOUS (administrateur) : changer le mot de passe d'un joueur ----------
-- A lancer dans le SQL Editor :  select public.admin_set_password('Nom du joueur', 'nouveauMotDePasse');
create or replace function public.admin_set_password(p_name text, p_new text)
returns text
language plpgsql security definer set search_path = public, extensions
as $$
declare pid uuid;
begin
  select id into pid from public.players
   where name_key = lower(regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g'))
      or email_key = lower(btrim(coalesce(p_name, '')));
  if pid is null then
    return 'Joueur introuvable';
  end if;
  if p_new is null or char_length(p_new) < 6 then
    return 'Mot de passe trop court (6 caracteres minimum)';
  end if;
  update public.players
     set pass_hash = crypt(p_new, gen_salt('bf', 10)), fails = 0, locked_until = null
   where id = pid;
  delete from public.sessions where player_id = pid;
  return 'OK : mot de passe change';
end
$$;

revoke all on function public.request_reset(text)                 from public, anon, authenticated;
revoke all on function public.reset_password(text, text, text)    from public, anon, authenticated;
revoke all on function public.set_email(text, text, text)         from public, anon, authenticated;
revoke all on function public.admin_set_password(text, text)      from public, anon, authenticated;

grant execute on function public.request_reset(text)              to anon, authenticated;
grant execute on function public.reset_password(text, text, text) to anon, authenticated;
grant execute on function public.set_email(text, text, text)      to anon, authenticated;

notify pgrst, 'reload schema';
