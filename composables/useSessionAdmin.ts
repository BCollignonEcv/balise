import type { GameSession } from '~/types/database'

export type SessionFormValues = Pick<GameSession, 'label' | 'start_offset_min' | 'end_offset_min' | 'show_name'>

/** Message d'erreur si la session saisie n'est pas valide, sinon null. */
export function validateSession(values: SessionFormValues): string | null {
  if (!values.label.trim()) return 'Donne un nom à la session.'
  if (!Number.isInteger(values.start_offset_min) || values.start_offset_min < 0) return 'Début de session invalide.'
  if (!Number.isInteger(values.end_offset_min) || values.end_offset_min <= values.start_offset_min) {
    return 'La fin de la session doit être après son début.'
  }
  return null
}

/** Sessions d'une partie (admin). */
export function useSessionAdmin(gameId: string) {
  const supabase = useAdminSupabase()

  async function list(): Promise<GameSession[]> {
    const { data, error } = await supabase.from('game_sessions').select('*').eq('game_id', gameId)
    if (error) throw error
    return sortSessions(data as GameSession[])
  }

  async function save(sessionId: string | null, values: SessionFormValues): Promise<GameSession> {
    const row = { ...values, label: values.label.trim() }
    const query = sessionId
      ? supabase.from('game_sessions').update(row).eq('id', sessionId)
      : supabase.from('game_sessions').insert({ ...row, game_id: gameId })
    const { data, error } = await query.select('*').single()
    if (error) throw error
    return data as GameSession
  }

  /** Les missions de la session supprimée redeviennent disponibles pendant toute la partie. */
  async function remove(sessionId: string) {
    const { error } = await supabase.from('game_sessions').delete().eq('id', sessionId)
    if (error) throw error
  }

  return { list, save, remove }
}

/**
 * Sessions proposées dans le formulaire de mission (aucune : le champ est masqué).
 */
export function useMissionFormSessions(gameId: string) {
  const { list } = useSessionAdmin(gameId)
  const sessions = ref<GameSession[]>([])

  async function load() {
    sessions.value = await list()
  }

  return { sessions, load }
}
