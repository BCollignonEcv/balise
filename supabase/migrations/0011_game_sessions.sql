-- =============================================================================
-- Balise · Types de partie : classique ou splitée (sessions)
-- À exécuter une seule fois dans Supabase : SQL Editor > New query > Run.
--
-- Partie classique : toutes les missions sont disponibles pendant tout le jeu.
-- Partie splitée   : des sessions groupent des missions disponibles seulement
-- pendant une fenêtre, comptée en minutes après le début du jeu (starts_at).
-- Les sessions peuvent se chevaucher. Une mission sans session reste
-- disponible pendant toute la partie.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- Type de partie
-- -----------------------------------------------------------------------------
create type public.game_mode as enum ('classic', 'split');

alter table public.games add column mode public.game_mode not null default 'classic';

-- Partie splitée lancée sans heure de début : le jeu commence au passage « En cours ».
create or replace function public.games_split_autostart()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.mode = 'split' and new.status = 'live' and new.starts_at is null then
    new.starts_at := now();
  end if;
  return new;
end;
$$;

create trigger games_split_autostart before insert or update on public.games
  for each row execute function public.games_split_autostart();

-- -----------------------------------------------------------------------------
-- Sessions
-- -----------------------------------------------------------------------------
create table public.game_sessions (
  id               uuid primary key default gen_random_uuid(),
  game_id          uuid not null references public.games (id) on delete cascade,
  label            text not null check (length(btrim(label)) > 0),
  -- Minutes après le début du jeu
  start_offset_min integer not null check (start_offset_min >= 0),
  end_offset_min   integer not null,
  created_at       timestamptz not null default now(),
  unique (id, game_id),
  constraint game_sessions_window_check check (start_offset_min < end_offset_min)
);

create index game_sessions_game_idx on public.game_sessions (game_id, start_offset_min);

-- Session supprimée : ses missions redeviennent disponibles pendant toute la partie.
alter table public.missions add column session_id uuid;
alter table public.missions
  add constraint missions_session_fkey
  foreign key (session_id, game_id) references public.game_sessions (id, game_id)
  on delete set null (session_id);

create index missions_session_idx on public.missions (session_id);

-- -----------------------------------------------------------------------------
-- État d'une mission maintenant (heure du serveur) : 'upcoming' | 'open' | 'closed'.
-- En partie classique, ou sans session, une mission est toujours 'open'
-- (la date limite de la partie est contrôlée à part).
-- -----------------------------------------------------------------------------
create or replace function public.mission_state(p_mission_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when g.mode <> 'split' or s.id is null then 'open'
    when g.starts_at is null or now() < g.starts_at + make_interval(mins => s.start_offset_min) then 'upcoming'
    when now() >= g.starts_at + make_interval(mins => s.end_offset_min) then 'closed'
    else 'open'
  end
  from public.missions m
  join public.games g on g.id = m.game_id
  left join public.game_sessions s on s.id = m.session_id
  where m.id = p_mission_id;
$$;

revoke execute on function public.mission_state(uuid) from public, anon;
grant execute on function public.mission_state(uuid) to authenticated;

-- -----------------------------------------------------------------------------
-- Sécurité (RLS)
-- -----------------------------------------------------------------------------
alter table public.game_sessions enable row level security;

create policy "Admin : sessions" on public.game_sessions
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

create policy "Participant : sessions de sa partie" on public.game_sessions
  for select to authenticated using (
    public.is_game_member(game_id)
    and exists (select 1 from public.games g where g.id = game_id and g.status <> 'draft')
  );

grant select, insert, update, delete on public.game_sessions to authenticated;

-- Le contenu d'une mission dont la session n'a pas commencé reste secret :
-- les participants n'en voient qu'un aperçu (get_upcoming_missions).
drop policy "Participant : missions de sa partie" on public.missions;
create policy "Participant : missions de sa partie" on public.missions
  for select to authenticated using (
    public.is_game_member(game_id)
    and exists (select 1 from public.games g where g.id = game_id and g.status <> 'draft')
    and public.mission_state(id) <> 'upcoming'
  );

-- Aperçu des missions à venir : titre, points et types, sans description ni image.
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
  select m.id, m.session_id, m.position, m.title, m.base_points, m.answer_types
  from public.missions m
  join public.games g on g.id = m.game_id
  where m.game_id = p_game_id
    and g.status <> 'draft'
    and (public.is_admin() or public.is_game_member(p_game_id))
    and public.mission_state(m.id) = 'upcoming'
  order by m.position, m.created_at;
$$;

revoke execute on function public.get_upcoming_missions(uuid) from public, anon;
grant execute on function public.get_upcoming_missions(uuid) to authenticated;

-- Sessions modifiées par l'admin pendant la partie : les téléphones se mettent à jour.
alter publication supabase_realtime add table public.game_sessions;

-- -----------------------------------------------------------------------------
-- Duplication : copie aussi le type de partie et les sessions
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
      validation_mode, max_validations, bonus_label, bonus_points, bonus_max, session_id
    ) values (
      v_new_game_id, v_mission.position, v_mission.title, v_mission.description,
      v_mission.image_path, v_mission.base_points, v_mission.answer_types,
      v_mission.validation_mode, v_mission.max_validations, v_mission.bonus_label,
      v_mission.bonus_points, v_mission.bonus_max,
      (v_session_map ->> v_mission.session_id::text)::uuid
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

-- -----------------------------------------------------------------------------
-- Écran « rejoindre » : le type de partie est transmis aux participants
-- -----------------------------------------------------------------------------
create or replace function public.get_join_info(p_code text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_game public.games;
  v_me jsonb;
  v_participants jsonb;
begin
  select * into v_game
  from public.games
  where code = upper(btrim(p_code)) and archived_at is null;

  if not found then
    return jsonb_build_object('error', 'not_found');
  end if;
  if v_game.status = 'draft' then
    return jsonb_build_object('error', 'not_open', 'name', v_game.name);
  end if;

  if auth.uid() is not null then
    select jsonb_build_object(
      'id', p.id, 'name', p.name,
      'team_id', t.id, 'team_name', t.name, 'team_color', t.color
    )
    into v_me
    from public.participants p
    join public.teams t on t.id = p.team_id
    where p.game_id = v_game.id and p.claimed_by = auth.uid();
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
      'id', p.id, 'name', p.name,
      'team_name', t.name, 'team_color', t.color,
      'taken', p.claimed_by is not null
    ) order by lower(p.name)), '[]'::jsonb)
  into v_participants
  from public.participants p
  join public.teams t on t.id = p.team_id
  where p.game_id = v_game.id;

  return jsonb_build_object(
    'game', jsonb_build_object(
      'id', v_game.id, 'code', v_game.code, 'name', v_game.name, 'status', v_game.status,
      'mode', v_game.mode,
      'starts_at', v_game.starts_at, 'deadline_at', v_game.deadline_at,
      'theme', v_game.theme, 'custom_css', v_game.custom_css
    ),
    'participants', v_participants,
    'me', v_me,
    'server_now', now()
  );
end;
$$;

-- -----------------------------------------------------------------------------
-- Envoi d'une réponse : refusé hors de la session de la mission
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
  select count(*) into v_used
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
