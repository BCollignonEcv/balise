-- =============================================================================
-- Balise · Réponses texte : tirets ignorés à la comparaison
-- À exécuter une seule fois dans Supabase (après 0013) : SQL Editor > New query > Run.
--
-- « aix en provence » est accepté pour « Aix-en-Provence », et inversement : un tiret
-- (y compris les variantes des claviers de téléphone) compte comme une espace.
-- =============================================================================

create or replace function public.normalize_answer(p_value text)
returns text
language sql
stable
set search_path = ''
as $$
  select lower(
    btrim(
      regexp_replace(
        translate(
          extensions.unaccent(translate(coalesce(p_value, ''), '‐‑‒–—−', '------')),
          '’‘`´“”«»-', '''''''''"""" '
        ),
        '\s+', ' ', 'g'
      )
    )
  );
$$;
