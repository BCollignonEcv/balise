-- =============================================================================
-- Balise · Plusieurs validations sur une seule réponse
-- À exécuter une seule fois dans Supabase (après 0014) : SQL Editor > New query > Run.
-- Peut être lancée pendant une partie : les réponses déjà validées comptent pour 1.
--
-- Une équipe peut envoyer plusieurs photos différentes dans une même réponse :
-- l'admin choisit pour combien de validations elle compte, dans la limite du
-- nombre maximum de validations de la mission.
-- =============================================================================

begin;

alter table public.submissions
  add column validation_count integer not null default 1
  constraint submissions_validation_count_check check (validation_count >= 1);

-- -----------------------------------------------------------------------------
-- Décision de l'admin : avec le nombre de validations accordées.
-- Le bonus maximum s'applique à chaque validation.
-- -----------------------------------------------------------------------------
drop function public.review_submission(uuid, public.submission_status, integer, text);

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
security invoker
set search_path = ''
as $$
declare
  v_sub       public.submissions;
  v_mission   public.missions;
  v_validated integer;
  v_bonus     integer := coalesce(p_bonus_count, 0);
  v_count     integer := 1;
begin
  if not public.is_admin() then
    raise exception 'Accès réservé à l''administrateur' using errcode = '42501';
  end if;

  select * into v_sub from public.submissions where id = p_submission_id for update;
  if not found then
    raise exception 'submission_not_found' using errcode = 'P0002';
  end if;
  select * into v_mission from public.missions where id = v_sub.mission_id;

  if p_status = 'validated' then
    -- Non précisé (page admin pas encore rechargée) : le nombre déjà accordé est conservé
    v_count := coalesce(p_validation_count, v_sub.validation_count);
    if v_count < 1 then
      raise exception 'invalid_validation_count' using errcode = '22023';
    end if;

    -- Une mission ne peut pas dépasser son nombre maximum de validations
    perform pg_advisory_xact_lock(hashtextextended(v_sub.team_id::text || v_sub.mission_id::text, 0));
    select coalesce(sum(validation_count), 0) into v_validated
    from public.submissions
    where team_id = v_sub.team_id
      and mission_id = v_sub.mission_id
      and status = 'validated'
      and id <> v_sub.id;
    if v_validated + v_count > v_mission.max_validations then
      raise exception 'max_reached' using errcode = 'P0001';
    end if;

    if v_mission.bonus_label is null then
      v_bonus := 0;
    elsif v_bonus < 0 or v_bonus > v_mission.bonus_max * v_count then
      raise exception 'invalid_bonus' using errcode = '22023';
    end if;
  else
    v_bonus := 0;
  end if;

  update public.submissions
  set status         = p_status,
      bonus_count    = v_bonus,
      validation_count = v_count,
      bonus_state    = case
                         when p_status = 'validated' and v_mission.bonus_label is not null
                         then 'reviewed'::public.bonus_state
                         else 'none'::public.bonus_state
                       end,
      admin_comment  = nullif(btrim(coalesce(p_comment, '')), ''),
      auto_validated = false,
      reviewed_at    = case when p_status = 'pending' then null else now() end
  where id = p_submission_id
  returning * into v_sub;

  return v_sub;
end;
$$;

revoke execute on function public.review_submission(uuid, public.submission_status, integer, text, integer) from public, anon;
grant execute on function public.review_submission(uuid, public.submission_status, integer, text, integer) to authenticated;

-- -----------------------------------------------------------------------------
-- Classement : points de base multipliés par le nombre de validations accordées
-- -----------------------------------------------------------------------------
create or replace function public.get_leaderboard(p_game_id uuid)
returns table (
  team_id            uuid,
  name               text,
  color              text,
  base_points        bigint,
  bonus_points       bigint,
  adjustment_points  bigint,
  total_points       bigint,
  validated_missions bigint,
  rank               bigint
)
language sql
stable
security definer
set search_path = ''
as $$
  with validated as (
    select s.team_id,
           sum(m.base_points * s.validation_count)::bigint             as base,
           sum(s.bonus_count * coalesce(m.bonus_points, 0))::bigint    as bonus,
           count(distinct s.mission_id)::bigint                        as missions
    from public.submissions s
    join public.missions m on m.id = s.mission_id
    where s.game_id = p_game_id and s.status = 'validated'
    group by s.team_id
  ),
  adjusted as (
    select a.team_id, sum(a.points)::bigint as points
    from public.score_adjustments a
    where a.game_id = p_game_id
    group by a.team_id
  ),
  scored as (
    select t.id, t.name, t.color, t.position,
           coalesce(v.base, 0)     as base,
           coalesce(v.bonus, 0)    as bonus,
           coalesce(a.points, 0)   as adjustments,
           coalesce(v.base, 0) + coalesce(v.bonus, 0) + coalesce(a.points, 0) as total,
           coalesce(v.missions, 0) as missions
    from public.teams t
    left join validated v on v.team_id = t.id
    left join adjusted a on a.team_id = t.id
    where t.game_id = p_game_id
      and (public.is_admin() or public.is_game_member(p_game_id))
  )
  select id, name, color, base, bonus, adjustments, total, missions,
         rank() over (order by total desc)
  from scored
  order by total desc, position, name;
$$;

-- -----------------------------------------------------------------------------
-- Envoi d'une réponse : seul le calcul du plafond de répétitions change
-- -----------------------------------------------------------------------------
create or replace function public.submit_answer(
  p_mission_id uuid,
  p_text       text default null,
  p_lat        double precision default null,
  p_lng        double precision default null,
  p_accuracy   double precision default null,
  p_comment    text default null,
  p_media      jsonb default '[]'::jsonb
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_uid          uuid := auth.uid();
  v_mission      public.missions;
  v_secret       public.mission_secrets;
  v_participant  public.participants;
  v_game         public.games;
  v_text         text := nullif(btrim(coalesce(p_text, '')), '');
  v_comment      text := nullif(btrim(coalesce(p_comment, '')), '');
  v_has_gps      boolean := p_lat is not null and p_lng is not null;
  v_media        jsonb := coalesce(p_media, '[]'::jsonb);
  v_prefix       text;
  v_item         jsonb;
  v_used         integer;
  v_status       public.submission_status := 'pending';
  v_auto         boolean := false;
  v_wrong_text   boolean := false;
  v_too_far      boolean := false;
  v_imprecise    boolean := false;
  v_needs_review boolean := false;
  v_distance     double precision;
  v_bonus_state  public.bonus_state := 'none';
  v_id           uuid;
  v_mission_state text;
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  select * into v_mission from public.missions where id = p_mission_id;
  if not found then
    raise exception 'mission_not_found' using errcode = 'P0002';
  end if;

  select * into v_participant
  from public.participants
  where game_id = v_mission.game_id and claimed_by = v_uid;
  if not found or v_participant.team_id is null then
    raise exception 'not_a_member' using errcode = '42501';
  end if;

  -- Date limite : contrôlée avec l'heure du serveur
  select * into v_game from public.games where id = v_mission.game_id;
  if v_game.status <> 'live' or v_game.archived_at is not null or now() >= v_game.deadline_at then
    raise exception 'deadline_passed' using errcode = 'P0001';
  end if;
  if v_game.starts_at is not null and now() < v_game.starts_at then
    raise exception 'not_started' using errcode = 'P0001';
  end if;

  -- Partie splitée : la mission n'accepte des réponses que pendant sa session
  v_mission_state := public.mission_state(v_mission.id);
  if v_mission_state = 'upcoming' then
    raise exception 'session_not_open' using errcode = 'P0001';
  elsif v_mission_state = 'closed' then
    raise exception 'session_closed' using errcode = 'P0001';
  end if;

  -- Contenu : au moins une réponse, uniquement des types acceptés
  if jsonb_typeof(v_media) <> 'array' or jsonb_array_length(v_media) > 10 then
    raise exception 'invalid_media' using errcode = '22023';
  end if;
  if v_text is null and not v_has_gps and jsonb_array_length(v_media) = 0 then
    raise exception 'empty_answer' using errcode = '22023';
  end if;
  if v_text is not null and not ('text' = any (v_mission.answer_types)) then
    raise exception 'type_not_allowed' using errcode = '22023';
  end if;
  if v_has_gps and not ('gps' = any (v_mission.answer_types)) then
    raise exception 'type_not_allowed' using errcode = '22023';
  end if;

  v_prefix := 'games/' || v_game.id || '/teams/' || v_participant.team_id || '/';
  for v_item in select value from jsonb_array_elements(v_media) loop
    if coalesce(v_item ->> 'kind', '') not in ('photo', 'video')
       or not ((v_item ->> 'kind')::public.answer_type = any (v_mission.answer_types)) then
      raise exception 'type_not_allowed' using errcode = '22023';
    end if;
    if left(coalesce(v_item ->> 'path', ''), length(v_prefix)) <> v_prefix then
      raise exception 'invalid_media' using errcode = '22023';
    end if;
  end loop;

  -- Plafond de répétitions (verrou par équipe + mission contre les envois simultanés)
  perform pg_advisory_xact_lock(hashtextextended(v_participant.team_id::text || v_mission.id::text, 0));
  -- (une réponse validée peut compter pour plusieurs validations)
  select coalesce(sum(case when status = 'validated' then validation_count else 1 end), 0) into v_used
  from public.submissions
  where team_id = v_participant.team_id
    and mission_id = v_mission.id
    and status in ('validated', 'pending');
  if v_used >= v_mission.max_validations then
    raise exception 'max_reached' using errcode = 'P0001';
  end if;

  -- Validation automatique : seuls le texte et le GPS sont vérifiés
  if v_mission.validation_mode = 'auto' then
    select * into v_secret from public.mission_secrets where mission_id = v_mission.id;

    if v_text is not null then
      if v_secret.expected_answer is null then
        v_needs_review := true;
      elsif public.normalize_answer(v_text) <> public.normalize_answer(v_secret.expected_answer) then
        v_wrong_text := true;
      end if;
    end if;

    if v_has_gps then
      if v_secret.target_lat is null or v_secret.target_lng is null or v_secret.radius_m is null then
        v_needs_review := true;
      else
        v_distance := public.distance_m(p_lat, p_lng, v_secret.target_lat, v_secret.target_lng);
        -- Marge d'erreur du GPS plus grande que la zone : impossible de trancher, l'admin décidera.
        v_imprecise := p_accuracy is not null and p_accuracy > v_secret.radius_m;
        if v_imprecise then
          v_needs_review := true;
        else
          v_too_far := v_distance > v_secret.radius_m;
        end if;
      end if;
    end if;

    if v_wrong_text or v_too_far then
      v_status := 'refused';
      v_auto := true;
    elsif not v_needs_review then
      v_status := 'validated';
      v_auto := true;
    end if;
  end if;

  -- Les bonus sont toujours vérifiés par l'admin
  if v_status = 'validated' and v_mission.bonus_label is not null then
    v_bonus_state := 'pending';
  end if;

  insert into public.submissions (
    game_id, mission_id, team_id, participant_id, status, auto_validated,
    text_answer, lat, lng, accuracy_m, distance_m, team_comment, bonus_state, reviewed_at
  ) values (
    v_game.id, v_mission.id, v_participant.team_id, v_participant.id, v_status, v_auto,
    v_text,
    case when v_has_gps then p_lat end,
    case when v_has_gps then p_lng end,
    case when v_has_gps then p_accuracy end,
    v_distance, v_comment, v_bonus_state,
    case when v_auto then now() end
  )
  returning id into v_id;

  insert into public.submission_media (submission_id, path, kind, mime, size_bytes, width, height, duration_s)
  select v_id,
         value ->> 'path',
         value ->> 'kind',
         value ->> 'mime',
         (value ->> 'size_bytes')::bigint,
         (value ->> 'width')::integer,
         (value ->> 'height')::integer,
         (value ->> 'duration_s')::double precision
  from jsonb_array_elements(v_media);

  -- La distance n'est pas renvoyée à l'équipe (pour ne pas guider au « chaud / froid »).
  return jsonb_build_object(
    'id', v_id,
    'status', v_status,
    'auto', v_auto,
    'wrong_text', v_wrong_text,
    'too_far', v_too_far,
    'imprecise', v_imprecise,
    'bonus_pending', v_bonus_state = 'pending'
  );
end;
$$;

commit;

-- L'API prend en compte la nouvelle colonne et la nouvelle signature tout de suite
notify pgrst, 'reload schema';
