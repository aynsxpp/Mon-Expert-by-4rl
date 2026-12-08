-- =====================================================================
--  CABINET : amis + discussion, et biens visibles (voitures, placements)
--  A coller UNE SEULE FOIS dans Supabase > SQL Editor > Run
--  (apres les fichiers 1 a 6). Peut etre relance sans danger.
-- =====================================================================

-- ---------- Profil derive de la sauvegarde (version complete) ----------
create or replace function public._prof(sv jsonb)
returns jsonb
language sql immutable set search_path = public
as $$
  select jsonb_build_object(
    'a',  case when jsonb_typeof(sv->'ch') = 'object' then (sv->'ch') - 'nm' - 'ln' else null end,
    'j',  case when coalesce(sv->>'job', '') ~ '^-?[0-9]{1,3}$' then (sv->>'job')::int else -1 end,
    'on', case when jsonb_typeof(sv->'own') = 'object' then left(coalesce(sv->'own'->>'n', ''), 70) else null end,
    'gr', case when coalesce(sv->>'gr', '') ~ '^[0-9]$' then (sv->>'gr')::int else 0 end,
    'ec', case when coalesce(sv->>'ec', '') in ('1', 'true') then 1 else 0 end,
    'c',  case when coalesce(sv->>'c', '') ~ '^[0-9]+(\.[0-9]+)?$' then floor((sv->>'c')::numeric)::int else 0 end,
    'w',  case when coalesce(sv->>'day', '') ~ '^[0-9]{1,6}$' then (sv->>'day')::int else 0 end,
    'ci', case when jsonb_typeof(sv->'cv'->'ce') = 'array'
               then (select coalesce(jsonb_agg((t.x->>'i')::int), '[]'::jsonb)
                       from (select x from jsonb_array_elements(sv->'cv'->'ce') as e(x) limit 15) t
                      where coalesce(t.x->>'i', '') ~ '^[0-9]{1,3}$')
               else '[]'::jsonb end,
    'cars', case when jsonb_typeof(sv->'bi'->'cars') = 'array'
               then (select coalesce(jsonb_agg(jsonb_build_object(
                              'n', left(coalesce(t.x->>'n', ''), 50),
                              'v', case when coalesce(t.x->>'v', '') ~ '^[0-9]+(\.[0-9]+)?$' then floor((t.x->>'v')::numeric)::bigint else 0 end)), '[]'::jsonb)
                       from (select x from jsonb_array_elements(sv->'bi'->'cars') as e(x) limit 10) t)
               else '[]'::jsonb end,
    'iv', case when jsonb_typeof(sv->'bi'->'inv') = 'array'
               then (select coalesce(sum(case when coalesce(e.x->>'v', '') ~ '^[0-9]+(\.[0-9]+)?$' then floor((e.x->>'v')::numeric) else 0 end), 0)::bigint
                       from jsonb_array_elements(sv->'bi'->'inv') as e(x))
               else 0 end
  )
$$;
revoke all on function public._prof(jsonb) from public, anon, authenticated;

-- ---------- Tables amis et messages ----------
create table if not exists public.friendships (
  a          uuid        not null references public.players(id) on delete cascade,
  b          uuid        not null references public.players(id) on delete cascade,
  status     text        not null default 'pending',
  created_at timestamptz not null default now(),
  primary key (a, b),
  check (a <> b)
);
create table if not exists public.messages (
  id         bigint generated always as identity primary key,
  from_id    uuid        not null references public.players(id) on delete cascade,
  to_id      uuid        not null references public.players(id) on delete cascade,
  body       text        not null check (char_length(body) between 1 and 500),
  created_at timestamptz not null default now(),
  read       boolean     not null default false
);
create index if not exists messages_to_idx   on public.messages(to_id, from_id, id);
create index if not exists messages_from_idx on public.messages(from_id, to_id, id);
alter table public.friendships enable row level security;
alter table public.messages    enable row level security;
revoke all on public.friendships from anon, authenticated;
revoke all on public.messages    from anon, authenticated;

-- ---------- Demander quelqu'un en ami (par son nom exact) ----------
create or replace function public.friend_request(p_token text, p_name text)
returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare me uuid; other uuid; k text; st text;
begin
  me := public._pid(p_token);
  if me is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_token');
  end if;
  k := lower(regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g'));
  select id into other from public.players where name_key = k;
  if other is null then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if other = me then
    return jsonb_build_object('ok', false, 'error', 'self');
  end if;

  select status into st from public.friendships
   where (a = me and b = other) or (a = other and b = me)
   limit 1;
  if found then
    if st = 'accepted' then
      return jsonb_build_object('ok', false, 'error', 'already');
    end if;
    if exists (select 1 from public.friendships where a = other and b = me) then
      update public.friendships set status = 'accepted' where a = other and b = me;
      return jsonb_build_object('ok', true, 'result', 'accepted');
    end if;
    return jsonb_build_object('ok', false, 'error', 'exists');
  end if;

  insert into public.friendships(a, b, status) values (me, other, 'pending');
  return jsonb_build_object('ok', true, 'result', 'sent');
end
$$;

-- ---------- Accepter, refuser, annuler ou retirer un ami ----------
create or replace function public.friend_respond(p_token text, p_name text, p_accept boolean)
returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare me uuid; other uuid; k text;
begin
  me := public._pid(p_token);
  if me is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_token');
  end if;
  k := lower(regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g'));
  select id into other from public.players where name_key = k;
  if other is null then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if coalesce(p_accept, false) then
    update public.friendships set status = 'accepted' where a = other and b = me and status = 'pending';
  else
    delete from public.friendships where (a = other and b = me) or (a = me and b = other);
  end if;
  return jsonb_build_object('ok', true);
end
$$;

-- ---------- Liste des amis, demandes recues et envoyees ----------
create or replace function public.friends_list(p_token text)
returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare me uuid; fr jsonb; inc jsonb; outg jsonb;
begin
  me := public._pid(p_token);
  if me is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_token');
  end if;

  select coalesce(jsonb_agg(jsonb_build_object('n', t.name,
           'u', (select count(*) from public.messages m where m.to_id = me and m.from_id = t.pid and not m.read)) order by t.name_key), '[]'::jsonb)
    into fr
    from (select p.id as pid, p.name, p.name_key
            from public.friendships f
            join public.players p on p.id = case when f.a = me then f.b else f.a end
           where f.status = 'accepted' and (f.a = me or f.b = me)) t;

  select coalesce(jsonb_agg(p.name order by p.name_key), '[]'::jsonb) into inc
    from public.friendships f join public.players p on p.id = f.a
   where f.b = me and f.status = 'pending';

  select coalesce(jsonb_agg(p.name order by p.name_key), '[]'::jsonb) into outg
    from public.friendships f join public.players p on p.id = f.b
   where f.a = me and f.status = 'pending';

  return jsonb_build_object('ok', true, 'friends', fr, 'inc', inc, 'out', outg);
end
$$;

-- ---------- Envoyer un message a un ami ----------
create or replace function public.chat_send(p_token text, p_to text, p_body text)
returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare me uuid; other uuid; k text; b text; mid bigint;
begin
  me := public._pid(p_token);
  if me is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_token');
  end if;
  k := lower(regexp_replace(btrim(coalesce(p_to, '')), '\s+', ' ', 'g'));
  select id into other from public.players where name_key = k;
  if other is null or not exists (
       select 1 from public.friendships
        where status = 'accepted' and ((a = me and b = other) or (a = other and b = me))) then
    return jsonb_build_object('ok', false, 'error', 'not_friends');
  end if;
  b := btrim(coalesce(p_body, ''));
  if char_length(b) < 1 or char_length(b) > 500 then
    return jsonb_build_object('ok', false, 'error', 'bad_message');
  end if;
  if (select count(*) from public.messages where from_id = me and created_at > now() - interval '1 minute') >= 20 then
    return jsonb_build_object('ok', false, 'error', 'rate');
  end if;
  insert into public.messages(from_id, to_id, body) values (me, other, b) returning id into mid;
  return jsonb_build_object('ok', true, 'id', mid);
end
$$;

-- ---------- Lire la discussion avec un ami (et marquer comme lu) ----------
create or replace function public.chat_fetch(p_token text, p_with text, p_after bigint)
returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare me uuid; other uuid; k text; rws jsonb;
begin
  me := public._pid(p_token);
  if me is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_token');
  end if;
  k := lower(regexp_replace(btrim(coalesce(p_with, '')), '\s+', ' ', 'g'));
  select id into other from public.players where name_key = k;
  if other is null or not exists (
       select 1 from public.friendships
        where status = 'accepted' and ((a = me and b = other) or (a = other and b = me))) then
    return jsonb_build_object('ok', false, 'error', 'not_friends');
  end if;

  update public.messages set read = true where to_id = me and from_id = other and not read;

  select coalesce(jsonb_agg(jsonb_build_object('i', t.id, 'f', case when t.from_id = me then 1 else 0 end,
                                               'b', t.body, 't', extract(epoch from t.created_at)::bigint) order by t.id), '[]'::jsonb)
    into rws
    from (select id, from_id, body, created_at
            from public.messages
           where ((from_id = me and to_id = other) or (from_id = other and to_id = me))
             and id > coalesce(p_after, 0)
           order by id desc
           limit 100) t;

  return jsonb_build_object('ok', true, 'rows', rws);
end
$$;

revoke all on function public.friend_request(text, text)          from public, anon, authenticated;
revoke all on function public.friend_respond(text, text, boolean) from public, anon, authenticated;
revoke all on function public.friends_list(text)                  from public, anon, authenticated;
revoke all on function public.chat_send(text, text, text)         from public, anon, authenticated;
revoke all on function public.chat_fetch(text, text, bigint)      from public, anon, authenticated;
grant execute on function public.friend_request(text, text)          to anon, authenticated;
grant execute on function public.friend_respond(text, text, boolean) to anon, authenticated;
grant execute on function public.friends_list(text)                  to anon, authenticated;
grant execute on function public.chat_send(text, text, text)         to anon, authenticated;
grant execute on function public.chat_fetch(text, text, bigint)      to anon, authenticated;

notify pgrst, 'reload schema';
