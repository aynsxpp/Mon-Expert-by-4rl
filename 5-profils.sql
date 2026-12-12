-- =====================================================================
--  CABINET : profils joueurs (photo, entreprise, pays, certifications,
--            famille, parcours professionnel)
--  A coller UNE SEULE FOIS dans Supabase > SQL Editor > Run
--  (apres les fichiers 1 a 4). Peut etre relance sans danger.
-- =====================================================================

create or replace function public.update_profile(p_token text, p_wealth bigint, p_info jsonb)
returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare pid uuid; inf jsonb; av jsonb; ce jsonb; fam jsonb; hs jsonb;
begin
  pid := public._pid(p_token);
  if pid is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_token');
  end if;
  if p_info is null or jsonb_typeof(p_info) <> 'object' then
    p_info := '{}'::jsonb;
  end if;

  -- Avatar / photo : limite élargie pour accepter une photo compressée
  av := null;
  if jsonb_typeof(p_info->'a') = 'object' and char_length((p_info->'a')::text) < 120000 then
    av := p_info->'a';
  end if;

  ce := '[]'::jsonb;
  if jsonb_typeof(p_info->'ce') = 'array' then
    select coalesce(jsonb_agg(left(x, 70)), '[]'::jsonb) into ce
      from (select jsonb_array_elements_text(p_info->'ce') as x limit 12) t;
  end if;

  -- Famille
  fam := null;
  if jsonb_typeof(p_info->'fam') = 'object' then
    fam := jsonb_build_object(
      'partner', left(coalesce(p_info->'fam'->>'partner', ''), 40),
      'kids', coalesce(
        (select jsonb_agg(jsonb_build_object(
           'n', left(coalesce(k->>'n',''), 40),
           'age', case when coalesce(k->>'age','') ~ '^[0-9]{1,3}$' then (k->>'age')::int else 0 end
         ))
         from jsonb_array_elements(case when jsonb_typeof(p_info->'fam'->'kids')='array' then p_info->'fam'->'kids' else '[]'::jsonb end) k
         limit 6),
        '[]'::jsonb)
    );
    if coalesce(fam->>'partner','') = '' and jsonb_array_length(fam->'kids') = 0 then
      fam := null;
    end if;
  end if;

  -- Parcours professionnel (historique)
  hs := '[]'::jsonb;
  if jsonb_typeof(p_info->'hs') = 'array' then
    select coalesce(jsonb_agg(jsonb_build_object(
             'n', left(coalesce(x->>'n',''), 70),
             'p', left(coalesce(x->>'p',''), 40),
             'f', case when coalesce(x->>'f','') ~ '^[0-9]{1,6}$' then (x->>'f')::int else null end,
             't', case when coalesce(x->>'t','') ~ '^[0-9]{1,6}$' then (x->>'t')::int else null end,
             'g', left(coalesce(x->>'g',''), 40)
           )), '[]'::jsonb)
      into hs
      from (select jsonb_array_elements(p_info->'hs') as x limit 12) t;
  end if;

  inf := jsonb_build_object(
    'g',  left(coalesce(p_info->>'g', ''), 40),
    'c',  case when coalesce(p_info->>'c', '') ~ '^[0-9]{1,3}$' then (p_info->>'c')::int else 0 end,
    'w',  case when coalesce(p_info->>'w', '') ~ '^[0-9]{1,6}$' then (p_info->>'w')::int else 0 end,
    'o',  case when (p_info->>'o') = '1' then 1 else 0 end,
    'e',  case when (p_info->>'e') = '1' then 1 else 0 end,
    'em', left(coalesce(p_info->>'em', ''), 70),
    'py', left(coalesce(p_info->>'py', ''), 70),
    'ce', ce,
    'a',  av,
    'fam', fam,
    'hs', hs
  );

  update public.players
     set wealth = greatest(-10000000000000, least(10000000000000, coalesce(p_wealth, 0))),
         info = inf, profile_at = now()
   where id = pid;
  return jsonb_build_object('ok', true);
end
$$;

revoke all on function public.update_profile(text, bigint, jsonb) from public, anon, authenticated;
grant execute on function public.update_profile(text, bigint, jsonb) to anon, authenticated;

notify pgrst, 'reload schema';
