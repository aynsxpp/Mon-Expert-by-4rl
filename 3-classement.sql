-- =====================================================================
--  CABINET : classement du patrimoine + recherche d'amis
--  A coller UNE SEULE FOIS dans Supabase > SQL Editor > Run
--  (apres les fichiers 1 et 2). Peut etre relance sans danger.
-- =====================================================================

alter table public.players add column if not exists wealth     bigint      not null default 0;
alter table public.players add column if not exists info       jsonb       not null default '{}'::jsonb;
alter table public.players add column if not exists visible    boolean     not null default true;
alter table public.players add column if not exists profile_at timestamptz;
create index if not exists players_wealth_idx on public.players(wealth desc);

-- ---------- Mettre a jour son profil public (patrimoine, grade...) ----------
create or replace function public.update_profile(p_token text, p_wealth bigint, p_info jsonb)
returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare pid uuid; inf jsonb;
begin
  pid := public._pid(p_token);
  if pid is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_token');
  end if;
  if p_info is null or jsonb_typeof(p_info) <> 'object' then
    p_info := '{}'::jsonb;
  end if;
  inf := jsonb_build_object(
    'g', left(coalesce(p_info->>'g', ''), 40),
    'c', case when coalesce(p_info->>'c', '') ~ '^[0-9]{1,3}$' then (p_info->>'c')::int else 0 end,
    'w', case when coalesce(p_info->>'w', '') ~ '^[0-9]{1,6}$' then (p_info->>'w')::int else 0 end,
    'o', case when (p_info->>'o') = '1' then 1 else 0 end,
    'e', case when (p_info->>'e') = '1' then 1 else 0 end
  );
  update public.players
     set wealth = greatest(-10000000000000, least(10000000000000, coalesce(p_wealth, 0))),
         info = inf, profile_at = now()
   where id = pid;
  return jsonb_build_object('ok', true);
end
$$;

-- ---------- Classement : les 50 premiers + mon rang ----------
create or replace function public.leaderboard(p_token text)
returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare pid uuid; me public.players%rowtype; rws jsonb; myrank bigint;
begin
  pid := public._pid(p_token);
  if pid is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_token');
  end if;
  select * into me from public.players where id = pid;

  select coalesce(jsonb_agg(jsonb_build_object('r', t.rn, 'n', t.name, 'w', t.wealth, 'i', t.info) order by t.rn), '[]'::jsonb)
    into rws
    from (select name, wealth, info,
                 row_number() over (order by wealth desc, created_at asc) as rn
            from public.players
           where visible
           order by wealth desc, created_at asc
           limit 50) t;

  myrank := null;
  if me.visible then
    select count(*) + 1 into myrank from public.players p
     where p.visible and (p.wealth > me.wealth or (p.wealth = me.wealth and p.created_at < me.created_at));
  end if;

  return jsonb_build_object('ok', true, 'rows', rws,
           'me', jsonb_build_object('r', myrank, 'w', me.wealth, 'v', me.visible));
end
$$;

-- ---------- Rechercher un joueur par son nom ----------
create or replace function public.search_players(p_token text, p_q text)
returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare pid uuid; q text; rws jsonb;
begin
  pid := public._pid(p_token);
  if pid is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_token');
  end if;
  q := lower(regexp_replace(btrim(coalesce(p_q, '')), '\s+', ' ', 'g'));
  if char_length(q) < 2 or char_length(q) > 30 then
    return jsonb_build_object('ok', true, 'rows', '[]'::jsonb);
  end if;

  select coalesce(jsonb_agg(jsonb_build_object('r', t.rk, 'n', t.name, 'w', t.wealth, 'i', t.info) order by t.name_key), '[]'::jsonb)
    into rws
    from (select p.name, p.name_key, p.wealth, p.info,
                 (select count(*) + 1 from public.players p2 where p2.visible and p2.wealth > p.wealth) as rk
            from public.players p
           where p.visible and position(q in p.name_key) > 0
           order by p.name_key
           limit 15) t;

  return jsonb_build_object('ok', true, 'rows', rws);
end
$$;

-- ---------- Apparaitre ou non dans le classement / la recherche ----------
create or replace function public.set_visibility(p_token text, p_visible boolean)
returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare pid uuid;
begin
  pid := public._pid(p_token);
  if pid is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_token');
  end if;
  update public.players set visible = coalesce(p_visible, true) where id = pid;
  return jsonb_build_object('ok', true);
end
$$;

revoke all on function public.update_profile(text, bigint, jsonb) from public, anon, authenticated;
revoke all on function public.leaderboard(text)                    from public, anon, authenticated;
revoke all on function public.search_players(text, text)           from public, anon, authenticated;
revoke all on function public.set_visibility(text, boolean)        from public, anon, authenticated;
grant execute on function public.update_profile(text, bigint, jsonb) to anon, authenticated;
grant execute on function public.leaderboard(text)                    to anon, authenticated;
grant execute on function public.search_players(text, text)           to anon, authenticated;
grant execute on function public.set_visibility(text, boolean)        to anon, authenticated;

notify pgrst, 'reload schema';
