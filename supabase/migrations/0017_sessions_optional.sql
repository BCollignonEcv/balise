-- =============================================================================
-- Balise · Plus de type de partie : une partie a des sessions, ou n'en a pas
-- À exécuter une seule fois dans Supabase (après 0016) : SQL Editor > New query > Run.
-- Peut être lancée pendant une partie : rien ne change pour les joueurs.
--
-- Toutes les parties passent en mode « split ». Sans session, toutes les missions sont
-- disponibles pendant toute la partie : c'est l'ancienne partie classique.
-- La colonne games.mode est conservée : l'ancienne version du site la lit encore.
-- =============================================================================

begin;

-- Une partie classique pouvait garder des sessions créées puis désactivées, sans effet pour
-- les joueurs. Elles sont retirées, sinon elles s'activeraient. Leurs missions sont conservées
-- et restent disponibles pendant toute la partie.
delete from public.game_sessions s
using public.games g
where g.id = s.game_id and g.mode = 'classic';

update public.missions m
set is_key = false
from public.games g
where g.id = m.game_id and g.mode = 'classic' and m.is_key;

-- Sans toucher à l'heure de début des parties en cours
alter table public.games disable trigger games_split_autostart;
update public.games set mode = 'split' where mode = 'classic';
alter table public.games enable trigger games_split_autostart;
alter table public.games alter column mode set default 'split';

-- Heure de début fixée au lancement, sauf si la date limite est déjà passée
-- (le début doit précéder la fin : l'enregistrement serait refusé).
create or replace function public.games_split_autostart()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.mode = 'split' and new.status = 'live' and new.starts_at is null and now() < new.deadline_at then
    new.starts_at := now();
  end if;
  return new;
end;
$$;

-- Première session ajoutée à une partie déjà en cours, sans heure de début :
-- les sessions se comptent à partir du début du jeu, il faut donc le fixer.
create or replace function public.game_sessions_autostart()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.games
  set starts_at = now()
  where id = new.game_id and status = 'live' and starts_at is null and now() < deadline_at;
  return new;
end;
$$;

create trigger game_sessions_autostart after insert on public.game_sessions
  for each row execute function public.game_sessions_autostart();

commit;

-- Vérification : une seule ligne attendue, « split »
select mode, count(*) as parties from public.games group by mode;
