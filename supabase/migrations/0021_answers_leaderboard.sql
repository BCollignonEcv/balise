-- =============================================================================
-- Balise · Points en attente, classement masquable, réponses automatiques
-- À exécuter une seule fois dans Supabase (après 0020) : SQL Editor > New query > Run.
--
-- - Classement : points en attente de correction, et option pour le cacher aux joueurs.
-- - Réponses automatiques : plusieurs réponses acceptées, marge d'erreur pour un nombre,
--   articles ignorés, réponse presque juste envoyée à l'admin, nombre d'essais limité.
-- Aucune réponse existante n'est modifiée. Le site déjà en ligne continue de fonctionner.
-- =============================================================================

begin;

alter table public.games
  -- Classement caché aux joueurs à partir de N minutes avant la fin, jusqu'à ce que l'admin
  -- retire l'option (la correction se termine souvent après la partie). Null : toujours visible.
  add column hide_leaderboard_min integer check (hide_leaderboard_min >= 0);

alter table public.missions
  -- Null : essais illimités
  add column max_attempts integer check (max_attempts >= 1);

alter table public.mission_secrets
  add column accepted_answers text[] not null default '{}',
  -- Écart accepté quand la réponse attendue est un nombre
  add column tolerance double precision check (tolerance >= 0);

-- -----------------------------------------------------------------------------
-- Comparaison d'une réponse
-- -----------------------------------------------------------------------------

-- Nombre écrit par un joueur : « 6 159 jours », « 3,5 km ». Null si ce n'en est pas un.
create or replace function public.parse_number(p_value text)
returns double precision
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_parts text[];
begin
  -- Un nombre, puis éventuellement une unité sans chiffre
  v_parts := regexp_match(
    translate(coalesce(p_value, ''), U&'\00A0\202F\2009', '   '),
    '^\s*([+-]?\d[\d ]*(?:[.,]\d+)?)\s*[^\d]*$'
  );
  if v_parts is null then return null; end if;
  return replace(replace(v_parts[1], ' ', ''), ',', '.')::double precision;
end;
$$;

-- Nombre de lettres à changer pour passer d'un mot à l'autre
create or replace function public.edit_distance(p_a text, p_b text)
returns integer
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_row  integer[];
  v_prev integer;
  v_old  integer;
begin
  v_row := array(select generate_series(0, length(p_b)));
  for i in 1 .. length(p_a) loop
    v_prev := v_row[1];
    v_row[1] := i;
    for j in 1 .. length(p_b) loop
      v_old := v_row[j + 1];
      v_row[j + 1] := least(
        v_row[j + 1] + 1,
        v_row[j] + 1,
        v_prev + case when substr(p_a, i, 1) = substr(p_b, j, 1) then 0 else 1 end
      );
      v_prev := v_old;
    end loop;
  end loop;
  return v_row[length(p_b) + 1];
end;
$$;

-- ok : juste · near : une ou deux lettres d'écart · wrong : faux
create or replace function public.check_answer(p_text text, p_expected text, p_accepted text[], p_tolerance double precision)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  -- L'article du début ne compte pas : « le phare » = « phare »
  c_article constant text := '^(les |le |la |l''|un |une |des |du |de la |de l'')';
  v_text    text := regexp_replace(public.normalize_answer(p_text), c_article, '');
  v_number  double precision := public.parse_number(p_text);
  v_target  double precision;
  v_answer  text;
  v_one     text;
  v_near    boolean := false;
begin
  foreach v_answer in array array[p_expected] || coalesce(p_accepted, '{}') loop
    v_one := regexp_replace(public.normalize_answer(v_answer), c_article, '');
    continue when v_one = '';
    if v_one = v_text then return 'ok'; end if;
    -- Seulement si la réponse attendue est un nombre seul : « 14 juillet » reste un texte
    v_target := case when v_answer !~ '[[:alpha:]]' then public.parse_number(v_answer) end;
    if v_target is not null then
      -- Un nombre est juste ou faux : jamais « presque »
      if v_number is not null and abs(v_number - v_target) <= coalesce(p_tolerance, 0) + 1e-9 then return 'ok'; end if;
    elsif length(v_one) between 4 and 100 and abs(length(v_one) - length(v_text)) <= 2 then
      v_near := v_near or public.edit_distance(v_text, v_one) <= case when length(v_one) < 8 then 1 else 2 end;
    end if;
  end loop;
  return case when v_near then 'near' else 'wrong' end;
end;
$$;

revoke execute on function public.check_answer(text, text, text[], double precision) from public, anon, authenticated;

-- « Tester une réponse », dans le formulaire de mission
create or replace function public.test_answer(p_text text, p_expected text, p_accepted text[] default '{}', p_tolerance double precision default null)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'Accès réservé à l''administrateur' using errcode = '42501';
  end if;
  return public.check_answer(p_text, p_expected, p_accepted, p_tolerance);
end;
$$;

revoke execute on function public.test_answer(text, text, text[], double precision) from public, anon;
grant execute on function public.test_answer(text, text, text[], double precision) to authenticated;

-- -----------------------------------------------------------------------------
-- Envoi par l'équipe : identique à 0020, plus la nouvelle comparaison et les essais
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
  v_media_count  integer;
  v_prefix       text;
  v_item         jsonb;
  v_done         integer;
  v_status       public.submission_status := 'pending';
  v_auto         boolean := false;
  v_wrong_text   boolean := false;
  v_too_far      boolean := false;
  v_imprecise    boolean := false;
  v_needs_review boolean := false;
  v_checked      boolean := false;
  v_distance     double precision;
  v_id           uuid;
  v_media_id     uuid;
  v_mission_state text;
  v_first        boolean := true;
  v_verdict      text;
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

  v_mission_state := public.mission_state(v_mission.id);
  if v_mission_state = 'upcoming' then
    raise exception 'session_not_open' using errcode = 'P0001';
  elsif v_mission_state = 'closed' then
    raise exception 'session_closed' using errcode = 'P0001';
  end if;

  -- Contenu : au moins un élément, uniquement des types acceptés
  if jsonb_typeof(v_media) <> 'array' or jsonb_array_length(v_media) > 50 then
    raise exception 'invalid_media' using errcode = '22023';
  end if;
  v_media_count := jsonb_array_length(v_media);
  if v_text is null and not v_has_gps and v_media_count = 0 then
    raise exception 'empty_answer' using errcode = '22023';
  end if;
  if (v_text is not null and not ('text' = any (v_mission.answer_types)))
     or (v_has_gps and not ('gps' = any (v_mission.answer_types))) then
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

  -- À partir d'ici, un seul envoi à la fois pour cette équipe et cette mission
  v_id := public.lock_submission(v_game.id, v_mission.id, v_participant.team_id, v_participant.id);

  select validation_count into v_done from public.submissions where id = v_id;
  if v_done >= v_mission.max_validations then
    raise exception 'max_reached' using errcode = 'P0001';
  end if;
  -- Essais : chaque refus automatique en consomme un
  if v_mission.max_attempts is not null and v_mission.validation_mode = 'auto' and (v_text is not null or v_has_gps) and (
    select count(*) from public.answer_items
    where submission_id = v_id and kind in ('text', 'gps') and status = 'refused' and auto_validated
  ) >= v_mission.max_attempts then
    raise exception 'no_attempts_left' using errcode = 'P0001';
  end if;
  -- Même fichier que dans la réponse de l'équipe, ou deux fois dans cet envoi
  if exists (
    select 1 from jsonb_array_elements(v_media) e
    join public.submission_media m on m.file_hash = e.value ->> 'file_hash'
    where m.submission_id = v_id
  ) or (
    select count(e.value ->> 'file_hash') <> count(distinct e.value ->> 'file_hash')
    from jsonb_array_elements(v_media) e
  ) then
    raise exception 'duplicate_file' using errcode = 'P0001';
  end if;
  -- Un élément refusé ne compte pas dans les maximums
  if v_media_count > 0 then
    if v_media_count + (
      select count(*) from public.answer_items
      where submission_id = v_id and kind in ('photo', 'video') and status <> 'refused'
    ) > public.file_limit(v_mission.id, v_participant.team_id) then
      raise exception 'too_many_files' using errcode = 'P0001';
    end if;
  elsif v_done + (
    select count(*) from public.answer_items
    where submission_id = v_id and kind in ('text', 'gps') and status = 'pending' and weight > 0
  ) >= v_mission.max_validations then
    raise exception 'max_reached' using errcode = 'P0001';
  end if;

  -- Validation automatique : seuls le texte et le GPS sont vérifiés
  if v_mission.validation_mode = 'auto' then
    select * into v_secret from public.mission_secrets where mission_id = v_mission.id;

    if v_text is not null then
      if v_secret.expected_answer is null then
        v_needs_review := true;
      else
        v_verdict := public.check_answer(v_text, v_secret.expected_answer, v_secret.accepted_answers, v_secret.tolerance);
        -- Presque juste, ou faux mais accompagné d'une photo : l'admin décide.
        -- Une mission clé doit trancher tout de suite : pas de « presque ».
        if v_verdict = 'near' and not v_mission.is_key or v_verdict <> 'ok' and v_media_count > 0 then
          v_needs_review := true;
        elsif v_verdict <> 'ok' then
          v_wrong_text := true;
        end if;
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
    v_checked := v_auto and (v_text is not null or v_has_gps);
  end if;

  -- Ce qui compte pour une validation : chaque fichier, ou bien le texte (la position) si
  -- c'est lui qui a été vérifié, ou s'il est envoyé seul.
  for v_item in select value from jsonb_array_elements(v_media) loop
    insert into public.submission_media (submission_id, path, kind, mime, size_bytes, width, height, duration_s, file_hash, visual_hash)
    values (
      v_id, v_item ->> 'path', v_item ->> 'kind', v_item ->> 'mime', (v_item ->> 'size_bytes')::bigint,
      (v_item ->> 'width')::integer, (v_item ->> 'height')::integer, (v_item ->> 'duration_s')::double precision,
      v_item ->> 'file_hash', v_item ->> 'visual_hash'
    )
    returning id into v_media_id;
    insert into public.answer_items
      (submission_id, kind, media_id, participant_id, team_comment, status, auto_validated, weight, reviewed_at, created_at)
    values (
      v_id, v_item ->> 'kind', v_media_id, v_participant.id, case when v_first then v_comment end,
      v_status, v_auto, case when v_checked then 0 else 1 end, case when v_auto then now() end,
      clock_timestamp() -- garde l'ordre d'envoi
    );
    v_first := false;
  end loop;

  if v_text is not null then
    insert into public.answer_items
      (submission_id, kind, text_answer, participant_id, team_comment, status, auto_validated, weight, reviewed_at, created_at)
    values (
      v_id, 'text', v_text, v_participant.id, case when v_first then v_comment end,
      v_status, v_auto, case when v_checked or v_media_count = 0 then 1 else 0 end,
      case when v_auto then now() end, clock_timestamp()
    );
    v_first := false;
  end if;

  if v_has_gps then
    insert into public.answer_items
      (submission_id, kind, lat, lng, accuracy_m, distance_m, participant_id, team_comment,
       status, auto_validated, weight, reviewed_at, created_at)
    values (
      v_id, 'gps', p_lat, p_lng, p_accuracy, v_distance, v_participant.id, case when v_first then v_comment end,
      v_status, v_auto, case when v_text is null and (v_checked or v_media_count = 0) then 1 else 0 end,
      case when v_auto then now() end, clock_timestamp()
    );
  end if;

  -- Dernier contenu envoyé, recopié sur la réponse ; un bonus est toujours vérifié par l'admin
  update public.submissions
  set text_answer  = coalesce(v_text, text_answer),
      lat          = case when v_has_gps then p_lat else lat end,
      lng          = case when v_has_gps then p_lng else lng end,
      accuracy_m   = case when v_has_gps then p_accuracy else accuracy_m end,
      distance_m   = case when v_has_gps then v_distance else distance_m end,
      team_comment = coalesce(v_comment, team_comment),
      bonus_state  = case
                       when v_status = 'validated' and v_mission.bonus_label is not null and bonus_state = 'none'
                       then 'pending'::public.bonus_state else bonus_state
                     end
  where id = v_id;
  perform public.refresh_submission(v_id);

  -- La distance n'est pas renvoyée à l'équipe (pour ne pas guider au « chaud / froid »).
  return jsonb_build_object(
    'id', v_id,
    'status', v_status,
    'auto', v_auto,
    'wrong_text', v_wrong_text,
    'too_far', v_too_far,
    'imprecise', v_imprecise,
    'bonus_pending', v_status = 'validated' and v_mission.bonus_label is not null
  );
end;
$$;

-- -----------------------------------------------------------------------------
-- Classement : points en attente, et masquage aux joueurs.
-- Le type de retour change : la fonction doit être recréée.
-- -----------------------------------------------------------------------------
create or replace function public.leaderboard_hidden(p_game_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select now() >= deadline_at - make_interval(mins => hide_leaderboard_min) or status = 'finished'
     from public.games where id = p_game_id and hide_leaderboard_min is not null),
    false
  );
$$;

revoke execute on function public.leaderboard_hidden(uuid) from public, anon, authenticated;

drop function public.get_leaderboard(uuid);

create function public.get_leaderboard(p_game_id uuid)
returns table (
  team_id            uuid,
  name               text,
  color              text,
  base_points        bigint,
  bonus_points       bigint,
  adjustment_points  bigint,
  total_points       bigint,
  validated_missions bigint,
  rank               bigint,
  pending_points     bigint
)
language sql
stable
security definer
set search_path = ''
as $$
  with answers as (
    select s.team_id, s.validation_count, s.bonus_count, m.base_points, m.bonus_points,
           -- Validations en plus si tout ce qui attend était validé, dans la limite de la mission
           case when s.status = 'pending' then greatest(0, least(m.max_validations, (
             select greatest(1, coalesce(sum(i.weight), 0)) from public.answer_items i
             where i.submission_id = s.id and i.status <> 'refused'
           )) - s.validation_count) else 0 end as more
    from public.submissions s
    join public.missions m on m.id = s.mission_id
    where s.game_id = p_game_id
  ),
  validated as (
    select a.team_id,
           sum(a.base_points * a.validation_count)::bigint           as base,
           sum(a.bonus_count * coalesce(a.bonus_points, 0))::bigint  as bonus,
           count(*) filter (where a.validation_count > 0)::bigint    as missions,
           sum(a.base_points * a.more)::bigint                       as pending
    from answers a
    group by a.team_id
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
           coalesce(v.missions, 0) as missions,
           coalesce(v.pending, 0)  as pending
    from public.teams t
    left join validated v on v.team_id = t.id
    left join adjusted a on a.team_id = t.id
    where t.game_id = p_game_id
      and (public.is_admin() or (public.is_game_member(p_game_id) and not public.leaderboard_hidden(p_game_id)))
  )
  select id, name, color, base, bonus, adjustments, total, missions,
         rank() over (order by total desc), pending
  from scored
  order by total desc, position, name;
$$;

revoke execute on function public.get_leaderboard(uuid) from public, anon;
grant execute on function public.get_leaderboard(uuid) to authenticated;

-- Classement caché ou révélé : les téléphones le rechargent tout de suite
create or replace function public.notify_leaderboard_visibility()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform realtime.send(jsonb_build_object('at', now()), 'scores_changed', 'game:' || new.id, false);
  return null;
exception when others then
  return null; -- le signal est un confort : il ne doit jamais empêcher d'enregistrer
end;
$$;

create trigger games_leaderboard_notify
  after update of hide_leaderboard_min on public.games
  for each row when (old.hide_leaderboard_min is distinct from new.hide_leaderboard_min)
  execute function public.notify_leaderboard_visibility();

-- -----------------------------------------------------------------------------
-- Duplication : copie aussi les nouveaux réglages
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

  insert into public.games (name, mode, starts_at, deadline_at, status, theme, custom_css, hide_leaderboard_min)
  select name || ' (copie)', mode, starts_at, deadline_at, 'draft'::public.game_status, theme, custom_css, hide_leaderboard_min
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
      validation_mode, max_validations, bonus_label, bonus_points, bonus_max, session_id, is_key,
      max_files, max_attempts
    ) values (
      v_new_game_id, v_mission.position, v_mission.title, v_mission.description, v_mission.notes,
      v_mission.image_path, v_mission.base_points, v_mission.answer_types,
      v_mission.validation_mode, v_mission.max_validations, v_mission.bonus_label,
      v_mission.bonus_points, v_mission.bonus_max,
      (v_session_map ->> v_mission.session_id::text)::uuid,
      v_mission.is_key,
      v_mission.max_files,
      v_mission.max_attempts
    )
    returning id into v_new_mission_id;

    insert into public.mission_secrets (mission_id, expected_answer, target_lat, target_lng, radius_m, accepted_answers, tolerance)
    select v_new_mission_id, expected_answer, target_lat, target_lng, radius_m, accepted_answers, tolerance
    from public.mission_secrets
    where mission_id = v_mission.id;
  end loop;

  return v_new_game_id;
end;
$$;

notify pgrst, 'reload schema';

commit;

-- Vérification : doit renvoyer 4
select count(*) as colonnes_ajoutees
from information_schema.columns
where table_schema = 'public'
  and (table_name, column_name) in (
    ('games', 'hide_leaderboard_min'), ('missions', 'max_attempts'),
    ('mission_secrets', 'accepted_answers'), ('mission_secrets', 'tolerance')
  );
