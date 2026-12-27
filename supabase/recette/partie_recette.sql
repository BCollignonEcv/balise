-- =============================================================================
-- Balise · Partie de recette (test des photos sur téléphone)
-- À exécuter dans Supabase : SQL Editor > New query > Run.
--
-- Crée une partie « Recette photos », code RECETTE, ouverte pendant 30 jours.
-- Une équipe par navigateur à tester : les essais ne se gênent pas entre eux.
-- N'ajoute que cette partie, ne modifie et ne supprime rien d'autre.
-- Relancée alors que la partie existe déjà, elle s'arrête sans rien changer.
-- =============================================================================

do $$
declare
  v_game uuid;
  v_team uuid;
  v_text uuid;
  v_name text;
  v_position integer := 0;
begin
  if exists (select 1 from public.games where code = 'RECETTE') then
    raise exception 'La partie RECETTE existe déjà : rien n''a été changé.';
  end if;

  insert into public.games (code, name, mode, status, deadline_at)
  values ('RECETTE', 'Recette photos', 'classic', 'live', now() + interval '30 days')
  returning id into v_game;

  foreach v_name in array array['Safari', 'Chrome', 'WhatsApp', 'Qwant', 'Android'] loop
    v_position := v_position + 1;
    insert into public.teams (game_id, name, color, position)
    values (
      v_game, 'Équipe ' || v_name,
      (array['#0F5E63', '#A83200', '#146C2E', '#3B4BA3', '#8A1C5B'])[v_position],
      v_position
    )
    returning id into v_team;

    insert into public.participants (game_id, team_id, name)
    values (v_game, v_team, v_name), (v_game, v_team, v_name || ' (coéquipier)');
  end loop;

  insert into public.missions (game_id, position, title, description, base_points, answer_types, max_validations)
  values
    (v_game, 1, 'Une photo, puis plusieurs',
     'Prends une photo et envoie-la. Recommence en choisissant 5 photos d’un coup dans la galerie.',
     10, array['photo']::public.answer_type[], 50),
    (v_game, 2, 'Photo ou vidéo',
     'Envoie une vidéo courte, puis une photo choisie dans la galerie.',
     10, array['photo', 'video']::public.answer_type[], 50),
    (v_game, 3, 'Deux coéquipiers en même temps',
     'Choisis une photo sans l’envoyer. Sur un autre téléphone, le coéquipier envoie la sienne. '
     || 'Ta photo doit rester affichée, avec un message qui dit qu’elle n’a pas été envoyée.',
     10, array['photo']::public.answer_type[], 1);

  insert into public.missions (game_id, position, title, description, base_points, answer_types, validation_mode)
  values (v_game, 4, 'Réponse texte',
          'Quelle est la capitale de la France ? La réponse doit être validée tout de suite.',
          10, array['text']::public.answer_type[], 'auto')
  returning id into v_text;

  insert into public.mission_secrets (mission_id, expected_answer) values (v_text, 'Paris');
end;
$$;

-- Vérification : doit renvoyer 5 équipes, 10 joueurs, 4 missions
select g.code, g.name,
       (select count(*) from public.teams t where t.game_id = g.id)        as equipes,
       (select count(*) from public.participants p where p.game_id = g.id) as joueurs,
       (select count(*) from public.missions m where m.game_id = g.id)     as missions
from public.games g
where g.code = 'RECETTE';
