-- =============================================================================
-- Balise · Reprendre un nom déjà pris sur un autre appareil
-- À exécuter une seule fois dans Supabase (après 0015) : SQL Editor > New query > Run.
-- Peut être lancée pendant une partie : l'ancienne version du site continue de fonctionner.
--
-- Un joueur qui change de navigateur ou de téléphone peut reprendre son nom lui-même,
-- après confirmation (p_force). L'autre appareil est déconnecté ; les réponses de
-- l'équipe sont conservées.
-- =============================================================================

begin;

drop function public.claim_participant(uuid);

create function public.claim_participant(p_participant_id uuid, p_force boolean default false)
returns uuid
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_participant public.participants;
  v_status public.game_status;
  v_existing uuid;
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  select * into v_participant from public.participants where id = p_participant_id;
  if not found or v_participant.team_id is null then
    raise exception 'participant_not_found' using errcode = 'P0002';
  end if;

  select status into v_status
  from public.games
  where id = v_participant.game_id and archived_at is null;
  if v_status is null or v_status = 'draft' then
    raise exception 'game_not_open' using errcode = 'P0001';
  end if;

  -- Cet appareil a déjà choisi un nom dans cette partie : on le garde.
  select id into v_existing
  from public.participants
  where game_id = v_participant.game_id and claimed_by = v_uid;
  if v_existing is not null then
    return v_existing;
  end if;

  -- Sans p_force, un seul appareil gagne en cas de clic simultané.
  update public.participants
  set claimed_by = v_uid, claimed_at = now()
  where id = p_participant_id and (claimed_by is null or coalesce(p_force, false));

  if not found then
    raise exception 'already_taken' using errcode = 'P0001';
  end if;

  return p_participant_id;
end;
$$;

revoke execute on function public.claim_participant(uuid, boolean) from public, anon;
grant execute on function public.claim_participant(uuid, boolean) to authenticated;

-- L'appareil déconnecté apprend si son nom a été repris ailleurs (taken_over)
-- ou réinitialisé par l'organisateur.
create or replace function public.notify_participant_released()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.claimed_by is not null
     and (tg_op = 'DELETE' or new.claimed_by is distinct from old.claimed_by) then
    begin
      perform realtime.send(
        jsonb_build_object(
          'participant_id', old.id,
          'taken_over', tg_op = 'UPDATE' and new.claimed_by is not null
        ),
        'participant_released',
        'game:' || old.game_id::text,
        false
      );
    exception when others then
      -- La notification est un confort : elle ne doit jamais bloquer l'opération.
      null;
    end;
  end if;
  return coalesce(new, old);
end;
$$;

commit;
