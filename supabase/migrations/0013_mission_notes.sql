-- =============================================================================
-- Balise · Notes d'une mission (règles supplémentaires, complément d'information)
-- À exécuter une seule fois dans Supabase (après 0012) : SQL Editor > New query > Run.
--
-- Visibles par les équipes dans la fiche de la mission, sous la description.
-- Comme le reste du contenu, elles restent cachées tant que la session de la
-- mission n'est pas ouverte (get_upcoming_missions ne les renvoie pas).
-- =============================================================================

alter table public.missions add column notes text not null default '';

-- -----------------------------------------------------------------------------
-- Duplication : copie aussi les notes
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
      game_id, position, title, description, notes, image_path, base_points, answer_types,
      validation_mode, max_validations, bonus_label, bonus_points, bonus_max, session_id, is_key
    ) values (
      v_new_game_id, v_mission.position, v_mission.title, v_mission.description, v_mission.notes,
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
