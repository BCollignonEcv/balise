-- =============================================================================
-- Balise · Mission clé d'une session (partie splitée)
-- À exécuter une seule fois dans Supabase (après 0011) : SQL Editor > New query > Run.
--
-- Une session peut avoir une mission clé : elle appartient à la session mais
-- reste disponible pendant toute la partie, sans contrainte horaire.
-- Les autres missions de la session ne s'ouvrent pour une équipe que si
--   - l'heure de la session est atteinte,
--   - ET l'équipe a une réponse VALIDÉE à la mission clé.
-- La fin de la session reste la même pour toutes les équipes.
-- =============================================================================

alter table public.missions add column is_key boolean not null default false;

-- Une seule mission clé par session. (Sans session, le drapeau est simplement ignoré.)
create unique index missions_session_key_idx on public.missions (session_id) where is_key;

-- -----------------------------------------------------------------------------
-- État d'une mission pour l'équipe de l'utilisateur courant : 'upcoming' | 'open' | 'closed'.
-- Une session pas encore débloquée par l'équipe est vue comme 'upcoming' : son
-- contenu reste caché (RLS, get_upcoming_missions) et les réponses sont refusées
-- (submit_answer), sans autre modification de ces fonctions.
-- -----------------------------------------------------------------------------
create or replace function public.mission_state(p_mission_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when g.mode <> 'split' or s.id is null or m.is_key then 'open'
    when g.starts_at is null or now() < g.starts_at + make_interval(mins => s.start_offset_min) then 'upcoming'
    when now() >= g.starts_at + make_interval(mins => s.end_offset_min) then 'closed'
    when k.id is not null and not public.is_admin() and not exists (
      select 1 from public.submissions sub
      where sub.mission_id = k.id
        and sub.status = 'validated'
        and sub.team_id = public.my_team_id(m.game_id)
    ) then 'upcoming'
    else 'open'
  end
  from public.missions m
  join public.games g on g.id = m.game_id
  left join public.game_sessions s on s.id = m.session_id
  left join public.missions k on k.session_id = s.id and k.is_key
  where m.id = p_mission_id;
$$;

-- -----------------------------------------------------------------------------
-- Duplication : copie aussi le drapeau « mission clé »
-- -----------------------------------------------------------------------------
create or replace function public.duplicate_game(p_game_id uuid)
returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_new_game_id uuid;
  v_mission record;
  v_session record;
  v_new_mission_id uuid;
  v_new_session_id uuid;
  v_session_map jsonb := '{}'::jsonb;
begin
  if not public.is_admin() then
    raise exception 'Accès réservé à l''administrateur' using errcode = '42501';
  end if;

  insert into public.games (name, mode, starts_at, deadline_at, status, theme, custom_css)
  select name || ' (copie)', mode, starts_at, deadline_at, 'draft'::public.game_status, theme, custom_css
  from public.games
  where id = p_game_id
  returning id into v_new_game_id;

  if v_new_game_id is null then
    raise exception 'Partie introuvable' using errcode = 'P0002';
  end if;

  for v_session in
    select * from public.game_sessions where game_id = p_game_id
  loop
    insert into public.game_sessions (game_id, label, start_offset_min, end_offset_min)
    values (v_new_game_id, v_session.label, v_session.start_offset_min, v_session.end_offset_min)
    returning id into v_new_session_id;
    v_session_map := v_session_map || jsonb_build_object(v_session.id::text, v_new_session_id);
  end loop;

  for v_mission in
    select * from public.missions where game_id = p_game_id order by position
  loop
    insert into public.missions (
      game_id, position, title, description, image_path, base_points, answer_types,
      validation_mode, max_validations, bonus_label, bonus_points, bonus_max, session_id, is_key
    ) values (
      v_new_game_id, v_mission.position, v_mission.title, v_mission.description,
      v_mission.image_path, v_mission.base_points, v_mission.answer_types,
      v_mission.validation_mode, v_mission.max_validations, v_mission.bonus_label,
      v_mission.bonus_points, v_mission.bonus_max,
      (v_session_map ->> v_mission.session_id::text)::uuid,
      v_mission.is_key
    )
    returning id into v_new_mission_id;

    insert into public.mission_secrets (mission_id, expected_answer, target_lat, target_lng, radius_m)
    select v_new_mission_id, expected_answer, target_lat, target_lng, radius_m
    from public.mission_secrets
    where mission_id = v_mission.id;
  end loop;

  return v_new_game_id;
end;
$$;
