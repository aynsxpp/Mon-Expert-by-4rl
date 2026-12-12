-- ============================================================
-- 9 : envoi d'argent par 4RL Studios + notification au joueur
-- À coller dans Supabase > SQL Editor > Run (une fois).
--
-- USAGE (à chaque envoi) — remplace nom, montant et motif :
--
--   select public.studio_grant(
--     'NomExactDuJoueur',   -- nom exact dans le jeu
--     500000,              -- montant en FCFA
--     'Bonus mise à jour'  -- motif (apparaît dans la notif)
--   );
--
-- Le joueur reçoit à la prochaine synchro :
--   « 4RL Studios vous envoie "500 000 FCFA" pour "Bonus mise à jour". »
-- ============================================================

create table if not exists public.studio_grants (
  id         bigint generated always as identity primary key,
  to_id      uuid        not null references public.players(id) on delete cascade,
  amount     bigint      not null check (amount > 0 and amount <= 500000000),
  motif      text        not null default '' check (char_length(motif) <= 200),
  created_at timestamptz not null default now(),
  claimed    boolean     not null default false
);
create index if not exists studio_grants_to_idx on public.studio_grants(to_id, claimed, id);
alter table public.studio_grants enable row level security;
revoke all on public.studio_grants from anon, authenticated;

-- Admin : créditer un joueur par son nom exact + motif
create or replace function public.studio_grant(p_name text, p_amount bigint, p_motif text)
returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare pid uuid; gid bigint; nm text;
begin
  nm := lower(regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g'));
  if nm = '' then
    return jsonb_build_object('ok', false, 'error', 'empty_name');
  end if;
  select id into pid from public.players where name_key = nm;
  if pid is null then
    return jsonb_build_object('ok', false, 'error', 'player_not_found', 'name', p_name);
  end if;
  if p_amount is null or p_amount <= 0 or p_amount > 500000000 then
    return jsonb_build_object('ok', false, 'error', 'bad_amount');
  end if;
  insert into public.studio_grants(to_id, amount, motif)
  values (pid, p_amount, left(btrim(coalesce(p_motif, '')), 200))
  returning id into gid;
  return jsonb_build_object(
    'ok', true,
    'id', gid,
    'player', p_name,
    'amount', p_amount,
    'motif', coalesce(p_motif, '')
  );
end
$$;

-- Client : lister les dons studio non réclamés
create or replace function public.studio_inbox(p_token text)
returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare me uuid; rws jsonb;
begin
  me := public._pid(p_token);
  if me is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_token');
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
           'i', g.id,
           'a', g.amount,
           'm', g.motif
         ) order by g.id), '[]'::jsonb)
    into rws
    from public.studio_grants g
   where g.to_id = me and not g.claimed;
  return jsonb_build_object('ok', true, 'rows', rws);
end
$$;

-- Client : réclamer les dons (marque claimed + renvoie total)
create or replace function public.studio_claim(p_token text, p_ids bigint[])
returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare me uuid; tot bigint;
begin
  me := public._pid(p_token);
  if me is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_token');
  end if;
  with u as (
    update public.studio_grants set claimed = true
     where to_id = me and not claimed and id = any(coalesce(p_ids, '{}'::bigint[]))
     returning amount)
  select coalesce(sum(amount), 0) into tot from u;
  return jsonb_build_object('ok', true, 'total', tot);
end
$$;

revoke all on function public.studio_grant(text, bigint, text) from public, anon, authenticated;
revoke all on function public.studio_inbox(text) from public, anon, authenticated;
revoke all on function public.studio_claim(text, bigint[]) from public, anon, authenticated;
-- studio_grant : exécutable seulement par le rôle service / SQL Editor (pas anon)
-- Les joueurs n'appellent que inbox + claim
grant execute on function public.studio_inbox(text) to anon, authenticated;
grant execute on function public.studio_claim(text, bigint[]) to anon, authenticated;

notify pgrst, 'reload schema';
