-- =============================================================================
-- Balise · Correctif : valider une réponse en attente
-- À exécuter une seule fois dans Supabase (après 0018) : SQL Editor > New query > Run.
--
-- Depuis 0018, une réponse en attente vaut 0 validation (1 auparavant). L'écran de
-- correction en ligne renvoyait ce 0, et la validation était refusée.
-- =============================================================================

create or replace function public.review_submission(
  p_submission_id uuid,
  p_status        public.submission_status,
  p_bonus_count   integer default 0,
  p_comment       text default null,
  p_validation_count integer default null
)
returns public.submissions
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_sub     public.submissions;
  v_mission public.missions;
  v_bonus   integer := coalesce(p_bonus_count, 0);
  v_count   integer;
begin
  if not public.is_admin() then
    raise exception 'Accès réservé à l''administrateur' using errcode = '42501';
  end if;
  select * into v_sub from public.submissions where id = p_submission_id for update;
  if not found then
    raise exception 'submission_not_found' using errcode = 'P0002';
  end if;
  select * into v_mission from public.missions where id = v_sub.mission_id;

  -- L'écran en ligne renvoie le nombre actuel : 0 pour une réponse encore en attente
  v_count := greatest(1, coalesce(p_validation_count, v_sub.validation_count));
  if p_status = 'validated' then
    if v_count > v_mission.max_validations then
      raise exception 'max_reached' using errcode = 'P0001';
    elsif v_mission.bonus_label is null then
      v_bonus := 0;
    elsif v_bonus < 0 or v_bonus > v_mission.bonus_max * v_count then
      raise exception 'invalid_bonus' using errcode = '22023';
    end if;
  else
    v_bonus := 0;
  end if;

  perform public.distribute_decision(p_submission_id, p_status, v_count, false);
  update public.submissions
  set bonus_count = v_bonus,
      bonus_state = case
                      when p_status = 'validated' and v_mission.bonus_label is not null
                      then 'reviewed'::public.bonus_state else 'none'::public.bonus_state
                    end,
      admin_comment = nullif(btrim(coalesce(p_comment, '')), '')
  where id = p_submission_id;
  return public.refresh_submission(p_submission_id);
end;
$$;
