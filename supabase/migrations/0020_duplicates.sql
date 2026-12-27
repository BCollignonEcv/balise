-- =============================================================================
-- Balise · Doublons et raisons de refus
-- À exécuter une seule fois dans Supabase (après 0019) : SQL Editor > New query > Run.
--
-- - Chaque fichier garde deux empreintes calculées par le téléphone : l'une reconnaît une
--   copie exacte (bloquée à l'envoi), l'autre une photo ressemblante (signalée à l'admin).
-- - Un refus peut porter une raison, montrée à l'équipe.
-- Aucune réponse existante n'est modifiée. Le site déjà en ligne continue de fonctionner.
-- =============================================================================

begin;

alter table public.submission_media
  add column file_hash   text check (length(file_hash) <= 64),
  add column visual_hash text check (visual_hash ~ '^[0-9a-f]{36}$');

create index submission_media_file_hash_idx on public.submission_media (submission_id, file_hash);

alter table public.answer_items
  add column refusal_reason text check (refusal_reason in ('duplicate', 'nobody', 'off_topic', 'unreadable')),
  -- Photos ressemblantes que l'admin a déclarées différentes de celle-ci
  add column not_duplicate_of uuid[] not null default '{}';

-- -----------------------------------------------------------------------------
-- Correction d'un élément, avec une raison de refus facultative.
-- L'ancienne version est retirée : deux fonctions du même nom seraient ambiguës.
-- -----------------------------------------------------------------------------
drop function public.review_item(uuid, public.submission_status, text);

create or replace function public.review_item(
  p_item_id uuid,
  p_status  public.submission_status,
  p_comment text default null,
  p_reason  text default null
)
returns public.submissions
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_sub_id uuid;
begin
  if not public.is_admin() then
    raise exception 'Accès réservé à l''administrateur' using errcode = '42501';
  end if;
  select s.id into v_sub_id
  from public.submissions s
  join public.answer_items i on i.submission_id = s.id
  where i.id = p_item_id
  for update of s;
  if not found then
    raise exception 'item_not_found' using errcode = 'P0002';
  end if;

  update public.answer_items
  set status = p_status,
      auto_validated = false,
      -- La raison ne vaut que pour un refus
      refusal_reason = case when p_status = 'refused' then p_reason end,
      admin_comment = nullif(btrim(coalesce(p_comment, '')), ''),
      reviewed_at = case when p_status = 'pending' then null else now() end
  where id = p_item_id;
  return public.refresh_submission(v_sub_id);
end;
$$;

revoke execute on function public.review_item(uuid, public.submission_status, text, text) from public, anon;
grant execute on function public.review_item(uuid, public.submission_status, text, text) to authenticated;

-- -----------------------------------------------------------------------------
-- Envoi par l'équipe : identique à 0018, plus les empreintes et le blocage des copies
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
-- Ajout par l'admin : identique à 0018, plus les empreintes et le blocage des copies
-- -----------------------------------------------------------------------------
create or replace function public.add_item_for_team(p_mission_id uuid, p_team_id uuid, p_media jsonb default null)
returns public.submissions
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_game_id  uuid;
  v_id       uuid;
  v_media_id uuid;
begin
  if not public.is_admin() then
    raise exception 'Accès réservé à l''administrateur' using errcode = '42501';
  end if;
  select m.game_id into v_game_id
  from public.missions m
  join public.teams t on t.game_id = m.game_id and t.id = p_team_id
  where m.id = p_mission_id;
  if not found then
    raise exception 'mission_not_found' using errcode = 'P0002';
  end if;
  if p_media is not null and (
    coalesce(p_media ->> 'kind', '') not in ('photo', 'video')
    or coalesce(p_media ->> 'path', '') not like 'games/' || v_game_id || '/teams/' || p_team_id || '/%'
  ) then
    raise exception 'invalid_media' using errcode = '22023';
  end if;

  v_id := public.lock_submission(v_game_id, p_mission_id, p_team_id, null);
  if p_media is not null then
    if exists (select 1 from public.submission_media m where m.submission_id = v_id and m.file_hash = p_media ->> 'file_hash') then
      raise exception 'duplicate_file' using errcode = 'P0001';
    end if;
    insert into public.submission_media (submission_id, path, kind, mime, size_bytes, width, height, duration_s, file_hash, visual_hash)
    values (
      v_id, p_media ->> 'path', p_media ->> 'kind', p_media ->> 'mime', (p_media ->> 'size_bytes')::bigint,
      (p_media ->> 'width')::integer, (p_media ->> 'height')::integer, (p_media ->> 'duration_s')::double precision,
      p_media ->> 'file_hash', p_media ->> 'visual_hash'
    )
    returning id into v_media_id;
  end if;
  insert into public.answer_items (submission_id, kind, media_id, status, reviewed_at)
  values (v_id, coalesce(p_media ->> 'kind', 'manual'), v_media_id, 'validated', now());
  return public.refresh_submission(v_id);
end;
$$;

notify pgrst, 'reload schema';

commit;

-- Vérification : doit renvoyer 4
select count(*) as colonnes_ajoutees
from information_schema.columns
where table_schema = 'public'
  and (table_name, column_name) in (
    ('submission_media', 'file_hash'), ('submission_media', 'visual_hash'),
    ('answer_items', 'refusal_reason'), ('answer_items', 'not_duplicate_of')
  );
