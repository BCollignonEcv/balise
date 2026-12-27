-- =============================================================================
-- Balise · Une réponse par équipe et par mission, chaque élément jugé séparément
-- À exécuter une seule fois dans Supabase (après 0017) : SQL Editor > New query > Run.
-- À lancer quand aucune partie n'est en cours.
--
-- Une équipe n'a plus qu'une réponse par mission (submissions). Tout ce qu'elle envoie
-- s'y ajoute (answer_items) : photo, vidéo, texte, position. Chaque élément a son statut.
--
-- Les anciennes réponses d'une même équipe à une même mission sont regroupées. Le score de
-- chaque équipe est comparé avant et après : au moindre écart, tout est annulé.
-- =============================================================================

begin;

-- -----------------------------------------------------------------------------
-- Copie de sécurité des anciennes réponses, invisible pour le site. À supprimer quand tout
-- est vérifié : drop schema sauvegarde_0018 cascade;
-- -----------------------------------------------------------------------------
create schema sauvegarde_0018;
create table sauvegarde_0018.submissions as table public.submissions;
create table sauvegarde_0018.submission_media as table public.submission_media;

-- -----------------------------------------------------------------------------
-- Scores avant la migration
-- -----------------------------------------------------------------------------
create temporary table scores_before on commit drop as
select s.team_id,
       sum(m.base_points * s.validation_count + s.bonus_count * coalesce(m.bonus_points, 0)) as points,
       count(distinct s.mission_id) as missions
from public.submissions s
join public.missions m on m.id = s.mission_id
where s.status = 'validated'
group by s.team_id;

-- -----------------------------------------------------------------------------
-- Nombre maximum de fichiers par équipe. Vide : le nombre de joueurs de l'équipe, ou le
-- nombre maximum de validations si la mission est répétable.
-- -----------------------------------------------------------------------------
alter table public.missions
  add column max_files integer
  constraint missions_max_files_check check (max_files between 1 and 200);

create or replace function public.file_limit(p_mission_id uuid, p_team_id uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    m.max_files,
    case when m.max_validations > 1 then m.max_validations end,
    greatest(1, (select count(*)::integer from public.participants p where p.team_id = p_team_id))
  )
  from public.missions m
  where m.id = p_mission_id;
$$;

revoke execute on function public.file_limit(uuid, uuid) from public, anon, authenticated;

-- -----------------------------------------------------------------------------
-- Éléments envoyés
-- -----------------------------------------------------------------------------
create table public.answer_items (
  id             uuid primary key default gen_random_uuid(),
  submission_id  uuid not null references public.submissions (id) on delete cascade,
  -- manual : validation sans rien d'envoyé (ex. objet remis en main propre)
  kind           text not null check (kind in ('photo', 'video', 'text', 'gps', 'manual')),
  -- Fichier de la photo ou de la vidéo
  media_id       uuid unique references public.submission_media (id) on delete cascade,
  text_answer    text,
  lat            double precision,
  lng            double precision,
  accuracy_m     double precision,
  distance_m     double precision,
  participant_id uuid references public.participants (id) on delete set null,
  team_comment   text,
  status         public.submission_status not null default 'pending',
  auto_validated boolean not null default false,
  -- Validations que vaut l'élément une fois validé. 0 : il accompagne un autre élément.
  weight         integer not null default 1 check (weight >= 0),
  admin_comment  text,
  reviewed_at    timestamptz,
  created_at     timestamptz not null default now(),
  check ((kind in ('photo', 'video')) = (media_id is not null))
);

create index answer_items_submission_idx on public.answer_items (submission_id, created_at);
create index submission_media_path_idx on public.submission_media (path);

alter table public.answer_items enable row level security;

create policy "Admin : éléments" on public.answer_items
  for all to authenticated using (public.is_admin()) with check (public.is_admin());
create policy "Participant : éléments de son équipe" on public.answer_items
  for select to authenticated using (
    exists (
      select 1 from public.submissions s
      where s.id = submission_id and s.team_id = public.my_team_id(s.game_id)
    )
  );

grant select, insert, update, delete on public.answer_items to authenticated;
revoke all on public.answer_items from anon;

-- -----------------------------------------------------------------------------
-- Décision globale sur une réponse, répartie entre ses éléments.
-- p_count validations : une par fichier, dans l'ordre d'envoi, les suivants étant refusés.
-- S'il y a plus de validations que de fichiers, le dernier porte la différence.
-- Un texte ou une position envoyés avec un fichier l'accompagnent, sans compter en plus.
-- Validation automatique : tout est validé, le premier élément porte le total.
-- -----------------------------------------------------------------------------
create or replace function public.distribute_decision(
  p_submission_id uuid,
  p_status        public.submission_status,
  p_count         integer,
  p_auto          boolean
)
returns void
language sql
volatile
set search_path = ''
as $$
  with items as (
    select i.id, i.created_at,
           case
             when p_auto then i.kind in ('text', 'gps') or not bool_or(i.kind in ('text', 'gps')) over ()
             else i.kind in ('photo', 'video') or not bool_or(i.kind in ('photo', 'video')) over ()
           end as main
    from public.answer_items i
    where i.submission_id = p_submission_id
  ),
  ranked as (
    select id, main,
           row_number() over (partition by main order by created_at, id) as rank,
           count(*) over (partition by main) as total
    from items
  )
  update public.answer_items i
  set status = case
        when p_status = 'validated' and not p_auto and r.main and r.rank > p_count
          then 'refused'::public.submission_status
        else p_status
      end,
      weight = case
        when not r.main then 0
        when p_status <> 'validated' then 1
        when p_auto then case when r.rank = 1 then p_count else 0 end
        when r.rank = r.total and p_count > r.total then p_count - r.total + 1
        else 1
      end,
      auto_validated = p_auto,
      reviewed_at = case when p_status = 'pending' then null else now() end
  from ranked r
  where r.id = i.id;
$$;

revoke execute on function public.distribute_decision(uuid, public.submission_status, integer, boolean) from public, anon, authenticated;

-- -----------------------------------------------------------------------------
-- Reprise des anciennes réponses
-- -----------------------------------------------------------------------------
alter table public.submissions disable trigger submissions_scores_notify;

insert into public.answer_items (submission_id, kind, media_id, participant_id, created_at)
select s.id, m.kind, m.id, s.participant_id, m.created_at
from public.submission_media m
join public.submissions s on s.id = m.submission_id;

insert into public.answer_items (submission_id, kind, text_answer, participant_id, created_at)
select id, 'text', text_answer, participant_id, created_at
from public.submissions where text_answer is not null;

insert into public.answer_items (submission_id, kind, lat, lng, accuracy_m, distance_m, participant_id, created_at)
select id, 'gps', lat, lng, accuracy_m, distance_m, participant_id, created_at
from public.submissions where lat is not null and lng is not null;

insert into public.answer_items (submission_id, kind, participant_id, created_at)
select s.id, 'manual', s.participant_id, s.created_at
from public.submissions s
where not exists (select 1 from public.answer_items i where i.submission_id = s.id);

do $$
declare
  v_sub record;
begin
  for v_sub in select * from public.submissions loop
    perform public.distribute_decision(v_sub.id, v_sub.status, v_sub.validation_count, v_sub.auto_validated);
    update public.answer_items set reviewed_at = v_sub.reviewed_at where submission_id = v_sub.id;
    -- Les commentaires sont portés par le premier élément
    update public.answer_items
    set team_comment = v_sub.team_comment, admin_comment = v_sub.admin_comment
    where id = (select id from public.answer_items where submission_id = v_sub.id order by weight = 0, created_at, id limit 1);
  end loop;
end;
$$;

alter table public.submissions drop constraint submissions_validation_count_check;
alter table public.submissions
  alter column validation_count set default 0,
  add constraint submissions_validation_count_check check (validation_count >= 0);
update public.submissions set validation_count = 0 where status <> 'validated' and validation_count <> 0;
update public.submissions set bonus_count = 0 where status <> 'validated' and bonus_count <> 0;

-- Une seule réponse par équipe et par mission : la plus ancienne reçoit les éléments des autres
create temporary table merged on commit drop as
select id,
       first_value(id) over (partition by team_id, mission_id order by created_at, id) as keeper
from public.submissions;

update public.submission_media m set submission_id = g.keeper
from merged g where g.id = m.submission_id and g.keeper <> g.id;
update public.answer_items i set submission_id = g.keeper
from merged g where g.id = i.submission_id and g.keeper <> g.id;

update public.submissions s
set validation_count = t.validations,
    bonus_count      = t.bonus,
    bonus_state      = t.bonus_state,
    auto_validated   = t.auto,
    team_comment     = t.team_comment,
    admin_comment    = t.admin_comment,
    text_answer      = t.text_answer,
    reviewed_at      = t.reviewed_at,
    status           = case
                         when t.has_pending then 'pending'::public.submission_status
                         when t.validations > 0 then 'validated'::public.submission_status
                         else 'refused'::public.submission_status
                       end
from (
  select g.keeper,
         sum(o.validation_count)::integer as validations,
         sum(o.bonus_count)::integer      as bonus,
         case
           when bool_or(o.bonus_state = 'pending')  then 'pending'::public.bonus_state
           when bool_or(o.bonus_state = 'reviewed') then 'reviewed'::public.bonus_state
           else 'none'::public.bonus_state
         end                              as bonus_state,
         bool_and(o.auto_validated)       as auto,
         bool_or(o.status = 'pending')    as has_pending,
         string_agg(o.team_comment, E'\n' order by o.created_at)  as team_comment,
         string_agg(o.admin_comment, E'\n' order by o.created_at) as admin_comment,
         (array_agg(o.text_answer order by o.created_at desc) filter (where o.text_answer is not null))[1] as text_answer,
         max(o.reviewed_at)               as reviewed_at
  from merged g
  join public.submissions o on o.id = g.id
  group by g.keeper
  having count(*) > 1
) t
where s.id = t.keeper;

delete from public.submissions s using merged g where g.id = s.id and g.keeper <> g.id;

alter table public.submissions add constraint submissions_team_mission_key unique (team_id, mission_id);
drop index public.submissions_team_mission_idx;

alter table public.submissions enable trigger submissions_scores_notify;

-- Contrôle : aucun score n'a changé
do $$
declare
  v_diff integer;
begin
  select count(*) into v_diff
  from (
    select s.team_id,
           sum(m.base_points * s.validation_count + s.bonus_count * coalesce(m.bonus_points, 0)) as points,
           count(distinct s.mission_id) as missions
    from public.submissions s
    join public.missions m on m.id = s.mission_id
    where s.validation_count > 0
    group by s.team_id
  ) a
  full join scores_before b using (team_id)
  where a.points is distinct from b.points or a.missions is distinct from b.missions;
  if v_diff > 0 then
    raise exception 'Le score de % équipe(s) changerait : migration annulée, rien n''a été modifié.', v_diff;
  end if;
end;
$$;

-- -----------------------------------------------------------------------------
-- Bilan d'une réponse, recalculé après chaque changement d'un élément :
--  - en attente tant qu'un élément attend ;
--  - validations plafonnées au maximum de la mission (une seule si non répétable).
-- La ligne de la réponse doit déjà être verrouillée par l'appelant.
-- -----------------------------------------------------------------------------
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
  select least(m.max_validations, greatest(v_weight, case when v_validated > 0 then 1 else 0 end))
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

-- Réponse de l'équipe à une mission, créée au besoin et verrouillée jusqu'à la fin de l'opération
create or replace function public.lock_submission(p_game_id uuid, p_mission_id uuid, p_team_id uuid, p_participant_id uuid)
returns uuid
language sql
volatile
security definer
set search_path = ''
as $$
  insert into public.submissions (game_id, mission_id, team_id, participant_id)
  values (p_game_id, p_mission_id, p_team_id, p_participant_id)
  on conflict (team_id, mission_id) do update set updated_at = now()
  returning id;
$$;

revoke execute on function public.lock_submission(uuid, uuid, uuid, uuid) from public, anon, authenticated;

-- -----------------------------------------------------------------------------
-- Envoi par l'équipe : les éléments s'ajoutent à la réponse existante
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
    insert into public.submission_media (submission_id, path, kind, mime, size_bytes, width, height, duration_s)
    values (
      v_id, v_item ->> 'path', v_item ->> 'kind', v_item ->> 'mime', (v_item ->> 'size_bytes')::bigint,
      (v_item ->> 'width')::integer, (v_item ->> 'height')::integer, (v_item ->> 'duration_s')::double precision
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
-- Retirer un élément : l'équipe tant qu'il n'est pas corrigé et que la mission est ouverte,
-- l'admin à tout moment. Renvoie le chemin du fichier à supprimer du stockage.
-- -----------------------------------------------------------------------------
create or replace function public.remove_answer_item(p_item_id uuid)
returns text
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_sub  public.submissions;
  v_item public.answer_items;
  v_path text;
begin
  select s.* into v_sub
  from public.submissions s
  join public.answer_items i on i.submission_id = s.id
  where i.id = p_item_id
  for update of s;
  -- Relu après le verrou : l'élément a pu être corrigé entre-temps
  select * into v_item from public.answer_items where id = p_item_id;
  if v_sub.id is null or v_item.id is null then
    raise exception 'item_not_found' using errcode = 'P0002';
  end if;

  if not public.is_admin() then
    if v_sub.team_id is distinct from public.my_team_id(v_sub.game_id) then
      raise exception 'item_not_found' using errcode = 'P0002';
    end if;
    if v_item.status <> 'pending' then
      raise exception 'already_reviewed' using errcode = 'P0001';
    end if;
    if not public.game_accepts_answers(v_sub.game_id) or public.mission_state(v_sub.mission_id) <> 'open' then
      raise exception 'deadline_passed' using errcode = 'P0001';
    end if;
  end if;

  delete from public.answer_items where id = p_item_id;
  delete from public.submission_media where id = v_item.media_id returning path into v_path;
  perform public.refresh_submission(v_sub.id);
  return v_path;
end;
$$;

revoke execute on function public.remove_answer_item(uuid) from public, anon;
grant execute on function public.remove_answer_item(uuid) to authenticated;

-- -----------------------------------------------------------------------------
-- Correction : un élément à la fois
-- -----------------------------------------------------------------------------
create or replace function public.review_item(
  p_item_id uuid,
  p_status  public.submission_status,
  p_comment text default null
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
      admin_comment = nullif(btrim(coalesce(p_comment, '')), ''),
      reviewed_at = case when p_status = 'pending' then null else now() end
  where id = p_item_id;
  return public.refresh_submission(v_sub_id);
end;
$$;

revoke execute on function public.review_item(uuid, public.submission_status, text) from public, anon;
grant execute on function public.review_item(uuid, public.submission_status, text) to authenticated;

-- Bonus de l'équipe sur la mission. Un bonus déjà accordé au-delà du maximum actuel est toléré.
create or replace function public.set_bonus(p_submission_id uuid, p_count integer)
returns public.submissions
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_sub     public.submissions;
  v_mission public.missions;
begin
  if not public.is_admin() then
    raise exception 'Accès réservé à l''administrateur' using errcode = '42501';
  end if;
  select * into v_sub from public.submissions where id = p_submission_id for update;
  if not found then
    raise exception 'submission_not_found' using errcode = 'P0002';
  end if;
  select * into v_mission from public.missions where id = v_sub.mission_id;
  if v_mission.bonus_label is null or p_count is null or p_count < 0
     or p_count > greatest(v_mission.bonus_max, v_sub.bonus_count)
     or (p_count > 0 and v_sub.validation_count = 0) then
    raise exception 'invalid_bonus' using errcode = '22023';
  end if;
  update public.submissions
  set bonus_count = p_count,
      bonus_state = case when validation_count > 0 then 'reviewed'::public.bonus_state else 'none'::public.bonus_state end
  where id = p_submission_id
  returning * into v_sub;
  return v_sub;
end;
$$;

revoke execute on function public.set_bonus(uuid, integer) from public, anon;
grant execute on function public.set_bonus(uuid, integer) to authenticated;

-- L'admin ajoute un fichier à la place de l'équipe, ou valide sans rien d'envoyé
-- (p_media vide). Déjà validé : c'est lui qui décide.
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
    insert into public.submission_media (submission_id, path, kind, mime, size_bytes, width, height, duration_s)
    values (
      v_id, p_media ->> 'path', p_media ->> 'kind', p_media ->> 'mime', (p_media ->> 'size_bytes')::bigint,
      (p_media ->> 'width')::integer, (p_media ->> 'height')::integer, (p_media ->> 'duration_s')::double precision
    )
    returning id into v_media_id;
  end if;
  insert into public.answer_items (submission_id, kind, media_id, status, reviewed_at)
  values (v_id, coalesce(p_media ->> 'kind', 'manual'), v_media_id, 'validated', now());
  return public.refresh_submission(v_id);
end;
$$;

revoke execute on function public.add_item_for_team(uuid, uuid, jsonb) from public, anon;
grant execute on function public.add_item_for_team(uuid, uuid, jsonb) to authenticated;

-- -----------------------------------------------------------------------------
-- Ancien écran de correction (une décision pour toute la réponse) : conservé tant que la
-- version précédente du site est en ligne.
-- -----------------------------------------------------------------------------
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

  v_count := coalesce(p_validation_count, greatest(1, v_sub.validation_count));
  if p_status = 'validated' then
    if v_count < 1 then
      raise exception 'invalid_validation_count' using errcode = '22023';
    elsif v_count > v_mission.max_validations then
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

-- -----------------------------------------------------------------------------
-- Une photo validée compte tout de suite, même si d'autres attendent encore :
-- classement et mission clé regardent les validations, plus le statut de la réponse.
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
           count(*)::bigint                                            as missions
    from public.submissions s
    join public.missions m on m.id = s.mission_id
    where s.game_id = p_game_id and s.validation_count > 0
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
        and sub.validation_count > 0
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
-- Fichiers : l'admin peut en ajouter ; l'équipe peut supprimer un fichier qui n'est plus
-- rattaché à aucune réponse (photo retirée, envoi interrompu).
-- -----------------------------------------------------------------------------
create or replace function public.can_delete_submission_media(p_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select ids.team_id is not null
    and ids.team_id = public.my_team_id(ids.game_id)
    and not exists (select 1 from public.submission_media m where m.path = p_name)
  from public.submission_path_ids(p_name) as ids;
$$;

create policy "Admin : envoi de médias" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'submissions' and public.is_admin());

create policy "Équipe : suppression de ses fichiers retirés" on storage.objects
  for delete to authenticated
  using (bucket_id = 'submissions' and public.can_delete_submission_media(name));

-- -----------------------------------------------------------------------------
-- Duplication : copie aussi le nombre maximum de fichiers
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
      validation_mode, max_validations, bonus_label, bonus_points, bonus_max, session_id, is_key,
      max_files
    ) values (
      v_new_game_id, v_mission.position, v_mission.title, v_mission.description, v_mission.notes,
      v_mission.image_path, v_mission.base_points, v_mission.answer_types,
      v_mission.validation_mode, v_mission.max_validations, v_mission.bonus_label,
      v_mission.bonus_points, v_mission.bonus_max,
      (v_session_map ->> v_mission.session_id::text)::uuid,
      v_mission.is_key,
      v_mission.max_files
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

commit;

-- L'API prend en compte la nouvelle table et les nouvelles fonctions tout de suite
notify pgrst, 'reload schema';

-- Vérification : autant de réponses que de couples équipe + mission
select (select count(*) from public.submissions)  as reponses,
       (select count(*) from public.answer_items) as elements,
       (select count(*) from public.answer_items where status = 'pending') as a_corriger;
