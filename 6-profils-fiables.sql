-- =====================================================================
--  CABINET : profils fiables (photo, poste, entreprise, pays, certifications)
--  calcules directement depuis la sauvegarde de chaque joueur : plus besoin
--  que le joueur ait mis le jeu a jour pour que son profil soit complet.
--  A coller UNE SEULE FOIS dans Supabase > SQL Editor > Run
--  (apres les fichiers 1 a 5). Peut etre relance sans danger.
-- =====================================================================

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
               else '[]'::jsonb end
  )
$$;

revoke all on function public._prof(jsonb) from public, anon, authenticated;

-- ---------- Classement (50 premiers + mon rang) ----------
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

  select coalesce(jsonb_agg(jsonb_build_object('r', t.rn, 'n', t.name, 'w', t.wealth, 'i', t.info, 'd', public._prof(t.save)) order by t.rn), '[]'::jsonb)
    into rws
    from (select name, wealth, info, save,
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

-- ---------- Recherche de joueurs ----------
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

  select coalesce(jsonb_agg(jsonb_build_object('r', t.rk, 'n', t.name, 'w', t.wealth, 'i', t.info, 'd', public._prof(t.save)) order by t.name_key), '[]'::jsonb)
    into rws
    from (select p.name, p.name_key, p.wealth, p.info, p.save,
                 (select count(*) + 1 from public.players p2 where p2.visible and p2.wealth > p.wealth) as rk
            from public.players p
           where p.visible and position(q in p.name_key) > 0
           order by p.name_key
           limit 15) t;

  return jsonb_build_object('ok', true, 'rows', rws);
end
$$;

revoke all on function public.leaderboard(text)          from public, anon, authenticated;
revoke all on function public.search_players(text, text) from public, anon, authenticated;
grant execute on function public.leaderboard(text)          to anon, authenticated;
grant execute on function public.search_players(text, text) to anon, authenticated;

notify pgrst, 'reload schema';
