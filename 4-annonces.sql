-- =====================================================================
--  CABINET : annonces de mise a jour affichees sur l'accueil du jeu
--  A coller UNE SEULE FOIS dans Supabase > SQL Editor > Run.
--  Ensuite, pour annoncer quelque chose : Table Editor > announcements
--  > Insert row (title = titre, body = texte). Pour retirer une annonce,
--  decochez "active". Aucun nouveau fichier a envoyer aux joueurs.
-- =====================================================================

create table if not exists public.announcements (
  id         bigint generated always as identity primary key,
  title      text        not null,
  body       text        not null default '',
  active     boolean     not null default true,
  created_at timestamptz not null default now()
);
alter table public.announcements enable row level security;
revoke all on public.announcements from anon, authenticated;

create or replace function public.get_news()
returns jsonb
language sql security definer set search_path = public
as $$
  select coalesce(
           jsonb_agg(jsonb_build_object('id', 'n' || t.id, 't', t.title, 'b', t.body) order by t.id desc),
           '[]'::jsonb)
    from (select id, title, body
            from public.announcements
           where active
           order by id desc
           limit 5) t
$$;

revoke all on function public.get_news() from public, anon, authenticated;
grant execute on function public.get_news() to anon, authenticated;

notify pgrst, 'reload schema';
