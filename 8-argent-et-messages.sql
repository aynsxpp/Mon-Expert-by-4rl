-- ============================================================
-- 8 : recevoir les messages des amis et l'argent envoyé par un ami
-- À coller dans Supabase > SQL Editor > New query > Run.
-- Sans danger si vous le lancez deux fois.
-- Prérequis : 7-amis-et-biens.sql déjà exécuté (amis et discussion).
-- ============================================================

-- ---------- Table des virements entre joueurs ----------
create table if not exists public.transfers (
  id         bigint generated always as identity primary key,
  from_id    uuid        not null references public.players(id) on delete cascade,
  to_id      uuid        not null references public.players(id) on delete cascade,
  amount     bigint      not null check (amount between 1000 and 50000000),
  note       text        not null default '' check (char_length(note) <= 140),
  created_at timestamptz not null default now(),
  claimed    boolean     not null default false,
  check (from_id <> to_id)
);
create index if not exists transfers_to_idx   on public.transfers(to_id, claimed, id);
create index if not exists transfers_from_idx on public.transfers(from_id, created_at);
alter table public.transfers enable row level security;
revoke all on public.transfers from anon, authenticated;

-- ---------- Envoyer de l'argent à un ami ----------
create or replace function public.money_send(p_token text, p_to text, p_amount bigint, p_note text)
returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare me uuid; other uuid; k text; tid bigint;
begin
  me := public._pid(p_token);
  if me is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_token');
  end if;
  k := lower(regexp_replace(btrim(coalesce(p_to, '')), '\s+', ' ', 'g'));
  select id into other from public.players where name_key = k;
  if other is null or other = me or not exists (
       select 1 from public.friendships
        where status = 'accepted' and ((a = me and b = other) or (a = other and b = me))) then
    return jsonb_build_object('ok', false, 'error', 'not_friends');
  end if;
  if p_amount is null or p_amount < 1000 or p_amount > 50000000 then
    return jsonb_build_object('ok', false, 'error', 'bad_amount');
  end if;
  if (select coalesce(sum(amount), 0) from public.transfers
       where from_id = me and created_at > now() - interval '1 day') + p_amount > 100000000 then
    return jsonb_build_object('ok', false, 'error', 'limit');
  end if;
  insert into public.transfers(from_id, to_id, amount, note)
  values (me, other, p_amount, left(btrim(coalesce(p_note, '')), 140))
  returning id into tid;
  return jsonb_build_object('ok', true, 'id', tid);
end
$$;

-- ---------- Virements en attente pour moi ----------
create or replace function public.money_inbox(p_token text)
returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare me uuid; rws jsonb;
begin
  me := public._pid(p_token);
  if me is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_token');
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('i', t.id, 'n', t.sender, 'a', t.amount, 'b', t.note) order by t.id), '[]'::jsonb)
    into rws
    from (select x.id, x.amount, x.note, p.name as sender
            from public.transfers x
            join public.players p on p.id = x.from_id
           where x.to_id = me and not x.claimed
           order by x.id
           limit 50) t;
  return jsonb_build_object('ok', true, 'rows', rws);
end
$$;

-- ---------- Encaisser (une seule fois, même si plusieurs appareils) ----------
create or replace function public.money_claim(p_token text, p_ids bigint[])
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
    update public.transfers set claimed = true
     where to_id = me and not claimed and id = any(coalesce(p_ids, '{}'::bigint[]))
     returning amount)
  select coalesce(sum(amount), 0) into tot from u;
  return jsonb_build_object('ok', true, 'total', tot);
end
$$;

-- ---------- Nouveaux messages reçus des amis ----------
-- p_after = null : renvoie seulement le dernier numéro (pour ne pas recevoir tout l'historique).
create or replace function public.inbox_fetch(p_token text, p_after bigint)
returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare me uuid; mx bigint; rws jsonb;
begin
  me := public._pid(p_token);
  if me is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_token');
  end if;
  select coalesce(max(id), 0) into mx from public.messages where to_id = me;
  if p_after is null then
    return jsonb_build_object('ok', true, 'rows', '[]'::jsonb, 'max', mx);
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('i', t.id, 'n', t.sender, 'b', t.body) order by t.id), '[]'::jsonb)
    into rws
    from (select m.id, m.body, p.name as sender
            from public.messages m
            join public.players p on p.id = m.from_id
           where m.to_id = me and m.id > p_after
           order by m.id
           limit 30) t;
  return jsonb_build_object('ok', true, 'rows', rws, 'max', mx);
end
$$;

revoke all on function public.money_send(text, text, bigint, text) from public, anon, authenticated;
revoke all on function public.money_inbox(text)                    from public, anon, authenticated;
revoke all on function public.money_claim(text, bigint[])          from public, anon, authenticated;
revoke all on function public.inbox_fetch(text, bigint)            from public, anon, authenticated;
grant execute on function public.money_send(text, text, bigint, text) to anon, authenticated;
grant execute on function public.money_inbox(text)                    to anon, authenticated;
grant execute on function public.money_claim(text, bigint[])          to anon, authenticated;
grant execute on function public.inbox_fetch(text, bigint)            to anon, authenticated;

notify pgrst, 'reload schema';
