-- =============================================================================
-- 0023 : réponses à fournir et étapes cachées
--
--  * Mission à plusieurs types : une réponse au choix (comme avant) ou toutes demandées.
--  * Réponse « nombre » : clavier numérique côté joueurs, marge d'erreur côté organisateur.
--  * Le nom d'une session et les titres de ses missions ne sont plus envoyés aux téléphones
--    avant son ouverture, sauf si l'organisateur choisit de montrer le nom.
--
-- Aucune donnée existante n'est modifiée : toutes les missions gardent « une réponse au choix ».
-- À exécuter en une fois, quand aucune partie n'est en cours.
-- =============================================================================

alter table public.missions
  add column answer_rule   text not null default 'any'  check (answer_rule in ('any', 'all')),
  add column answer_format text not null default 'text' check (answer_format in ('text', 'number'));

alter table public.game_sessions
  add column show_name boolean not null default false;

-- -----------------------------------------------------------------------------
-- Toutes les réponses demandées : réponses complètes, avec une réponse de chaque type.
-- p_pending : compte aussi ce qui attend, pour estimer les points à venir.
-- -----------------------------------------------------------------------------
create or replace function public.complete_answers(p_submission_id uuid, p_pending boolean)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select min(coalesce((
      select sum(greatest(i.weight, 1))
      from public.answer_items i
      where i.submission_id = s.id and i.kind = t.kind::text
        and (i.status = 'validated' or p_pending and i.status = 'pending')
    ), 0))
    from unnest(m.answer_types) as t(kind)
  ), 0)::integer + (
    -- « Valider quand même » vaut une réponse complète
    select count(*) from public.answer_items i
    where i.submission_id = s.id and i.kind = 'manual' and i.status = 'validated'
  )::integer
  from public.submissions s
  join public.missions m on m.id = s.mission_id
  where s.id = p_submission_id;
$$;
revoke execute on function public.complete_answers(uuid, boolean) from public, anon, authenticated;

create or replace function public.refresh_submission(p_submission_id uuid)
returns public.submissions
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_sub       public.submissions;
  v_items     integer;
  v_pending   integer;
  v_validated integer;
  v_weight    integer;
  v_auto      boolean;
  v_count     integer;
begin
  select count(*),
         count(*) filter (where status = 'pending'),
         count(*) filter (where status = 'validated'),
         coalesce(sum(weight) filter (where status = 'validated'), 0),
         coalesce(bool_and(auto_validated), false)
  into v_items, v_pending, v_validated, v_weight, v_auto
  from public.answer_items
  where submission_id = p_submission_id;

  -- Plus rien dans la réponse : elle disparaît
  if v_items = 0 then
    delete from public.submissions where id = p_submission_id;
    return null;
  end if;

  -- Un élément validé seul compte toujours pour une validation, même s'il en accompagnait un autre
  -- (toutes les réponses demandées : il en faut une de chaque type)
  select least(m.max_validations, case
    when m.answer_rule = 'all' then public.complete_answers(s.id, false)
    else greatest(v_weight, case when v_validated > 0 then 1 else 0 end)
  end)
  into v_count
  from public.submissions s
  join public.missions m on m.id = s.mission_id
  where s.id = p_submission_id;

  update public.submissions
  set status = case
        when v_pending > 0 then 'pending'::public.submission_status
        when v_validated > 0 then 'validated'::public.submission_status
        else 'refused'::public.submission_status
      end,
      validation_count = v_count,
      -- Pas de bonus sans mission réussie
      bonus_count = case when v_count > 0 then bonus_count else 0 end,
      bonus_state = case when v_count > 0 then bonus_state else 'none'::public.bonus_state end,
      auto_validated = v_auto,
      reviewed_at = case when v_pending > 0 then null else coalesce(reviewed_at, now()) end
  where id = p_submission_id
  returning * into v_sub;
  return v_sub;
end;
$$;
revoke execute on function public.refresh_submission(uuid) from public, anon, authenticated;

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
  elsif v_mission.answer_rule <> 'all' and v_done + (
    select count(*) from public.answer_items
    where submission_id = v_id and kind in ('text', 'gps') and status = 'pending' and weight > 0
  ) >= v_mission.max_validations then
    raise exception 'max_reached' using errcode = 'P0001';
  end if;
  -- Toutes les réponses demandées : chacune s'envoie à part, une fois par validation possible
  if v_mission.answer_rule = 'all' and exists (
    select 1 from public.answer_items i
    where i.submission_id = v_id and i.status <> 'refused'
      and (i.kind = 'text' and v_text is not null or i.kind = 'gps' and v_has_gps)
    group by i.kind
    having count(*) >= v_mission.max_validations
  ) then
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
           case when s.status = 'pending' then greatest(0, least(m.max_validations, case
             when m.answer_rule = 'all' then public.complete_answers(s.id, true)
             else (
               select greatest(1, coalesce(sum(i.weight), 0)) from public.answer_items i
               where i.submission_id = s.id and i.status <> 'refused'
             )
           end) - s.validation_count) else 0 end as more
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

-- Changer ce qui est demandé recalcule les réponses déjà reçues
create or replace function public.recount_mission()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.refresh_submission(s.id) from public.submissions s where s.mission_id = new.id;
  return null;
end;
$$;
revoke execute on function public.recount_mission() from public, anon, authenticated;

create trigger missions_recount
  after update of answer_rule, answer_types on public.missions
  for each row
  when (old.answer_rule is distinct from new.answer_rule
    or new.answer_rule = 'all' and old.answer_types is distinct from new.answer_types)
  execute function public.recount_mission();

-- -----------------------------------------------------------------------------
-- Étapes cachées : les joueurs ne lisent plus la table, seulement ces deux fonctions
-- -----------------------------------------------------------------------------
drop policy "Participant : sessions de sa partie" on public.game_sessions;

create or replace function public.get_player_sessions(p_game_id uuid)
returns table (
  id               uuid,
  game_id          uuid,
  label            text,
  start_offset_min integer,
  end_offset_min   integer
)
language sql
stable
security definer
set search_path = ''
as $$
  select s.id, s.game_id,
         -- Caché (null) tant que l'étape n'est ni ouverte ni débloquée pour cette équipe
         case when s.show_name
           or now() >= g.starts_at + make_interval(mins => s.end_offset_min)
           or (k.id is null and now() >= g.starts_at + make_interval(mins => s.start_offset_min))
           or exists (
             select 1 from public.submissions sub
             where sub.mission_id = k.id and sub.validation_count > 0
               and sub.team_id = public.my_team_id(s.game_id)
           )
         then s.label end,
         s.start_offset_min, s.end_offset_min
  from public.game_sessions s
  join public.games g on g.id = s.game_id
  left join public.missions k on k.session_id = s.id and k.is_key
  where s.game_id = p_game_id
    and g.status <> 'draft'
    and (public.is_admin() or public.is_game_member(p_game_id))
  -- Ordre des étapes : il ne doit pas changer quand un nom se révèle
  order by s.start_offset_min, s.end_offset_min, s.label;
$$;
revoke execute on function public.get_player_sessions(uuid) from public, anon;
grant execute on function public.get_player_sessions(uuid) to authenticated;

create or replace function public.get_upcoming_missions(p_game_id uuid)
returns table (
  id           uuid,
  session_id   uuid,
  "position"   integer,
  title        text,
  base_points  integer,
  answer_types public.answer_type[]
)
language sql
stable
security definer
set search_path = ''
as $$
  -- Seulement de quoi les compter et numéroter les autres : ni titre, ni points, ni type
  select m.id, m.session_id, m.position, ''::text, 0, '{}'::public.answer_type[]
  from public.missions m
  join public.games g on g.id = m.game_id
  where m.game_id = p_game_id
    and g.status <> 'draft'
    and (public.is_admin() or public.is_game_member(p_game_id))
    and public.mission_state(m.id) = 'upcoming'
  order by m.position, m.created_at;
$$;

-- Les joueurs ne reçoivent plus les changements de cette table : un signal les remplace
create or replace function public.notify_sessions_changed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform realtime.send(
    jsonb_build_object('at', now()), 'sessions_changed', 'game:' || coalesce(new.game_id, old.game_id)::text, false
  );
  return null;
exception when others then
  return null; -- le signal est un confort : il ne doit jamais empêcher d'enregistrer
end;
$$;
revoke execute on function public.notify_sessions_changed() from public, anon, authenticated;

create trigger game_sessions_notify
  after insert or update or delete on public.game_sessions
  for each row execute function public.notify_sessions_changed();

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
    insert into public.game_sessions (game_id, label, start_offset_min, end_offset_min, show_name)
    values (v_new_game_id, v_session.label, v_session.start_offset_min, v_session.end_offset_min, v_session.show_name)
    returning id into v_new_session_id;
    v_session_map := v_session_map || jsonb_build_object(v_session.id::text, v_new_session_id);
  end loop;

  for v_mission in
    select * from public.missions where game_id = p_game_id order by position
  loop
    insert into public.missions (
      game_id, position, title, description, notes, image_path, base_points, answer_types,
      validation_mode, max_validations, bonus_label, bonus_points, bonus_max, session_id, is_key,
      max_files, max_attempts, answer_rule, answer_format
    ) values (
      v_new_game_id, v_mission.position, v_mission.title, v_mission.description, v_mission.notes,
      v_mission.image_path, v_mission.base_points, v_mission.answer_types,
      v_mission.validation_mode, v_mission.max_validations, v_mission.bonus_label,
      v_mission.bonus_points, v_mission.bonus_max,
      (v_session_map ->> v_mission.session_id::text)::uuid,
      v_mission.is_key,
      v_mission.max_files,
      v_mission.max_attempts,
      v_mission.answer_rule,
      v_mission.answer_format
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
