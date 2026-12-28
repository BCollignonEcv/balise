-- =============================================================================
-- Balise · Valider une photo plusieurs fois
-- À exécuter une seule fois dans Supabase (après 0021) : SQL Editor > New query > Run.
--
-- Sur une mission répétable, l'admin peut faire compter un même envoi pour plusieurs
-- validations, dans la limite du maximum de la mission.
-- Aucune réponse existante n'est modifiée. Le site déjà en ligne continue de fonctionner.
-- =============================================================================

begin;

-- Un paramètre de plus : l'ancienne version est retirée, sinon l'appel serait ambigu.
drop function public.review_item(uuid, public.submission_status, text, text);

create or replace function public.review_item(
  p_item_id uuid,
  p_status  public.submission_status,
  p_comment text default null,
  p_reason  text default null,
  p_weight  integer default null
)
returns public.submissions
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_sub_id uuid;
  v_max    integer;
begin
  if not public.is_admin() then
    raise exception 'Accès réservé à l''administrateur' using errcode = '42501';
  end if;
  select s.id, m.max_validations into v_sub_id, v_max
  from public.submissions s
  join public.missions m on m.id = s.mission_id
  join public.answer_items i on i.submission_id = s.id
  where i.id = p_item_id
  for update of s;
  if not found then
    raise exception 'item_not_found' using errcode = 'P0002';
  end if;

  if p_weight is not null and (p_status <> 'validated' or p_weight < 1 or p_weight > v_max) then
    raise exception 'invalid_weight' using errcode = '22023';
  end if;

  update public.answer_items
  set status = p_status,
      auto_validated = false,
      -- Nombre de validations que vaut l'envoi. Refusé ou remis en attente, il ne compte plus qu'une fois.
      weight = case when p_status = 'validated' then coalesce(p_weight, weight) else least(weight, 1) end,
      -- La raison ne vaut que pour un refus
      refusal_reason = case when p_status = 'refused' then p_reason end,
      admin_comment = nullif(btrim(coalesce(p_comment, '')), ''),
      reviewed_at = case when p_status = 'pending' then null else now() end
  where id = p_item_id;
  return public.refresh_submission(v_sub_id);
end;
$$;

revoke execute on function public.review_item(uuid, public.submission_status, text, text, integer) from public, anon;
grant execute on function public.review_item(uuid, public.submission_status, text, text, integer) to authenticated;

notify pgrst, 'reload schema';

commit;

-- Vérification : doit renvoyer 1
select count(*) as fonction_a_jour
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public' and p.proname = 'review_item' and p.pronargs = 5;
