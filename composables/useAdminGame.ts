import type { RealtimeChannel } from '@supabase/supabase-js'
import type { AnswerItem, Game, GameSession, Mission, TeamSubmission } from '~/types/database'

type NavMission = Pick<Mission, 'id' | 'title' | 'session_id' | 'is_key'>

interface AdminGameState {
  id: string | null
  game: Game | null
  missions: NavMission[]
  sessions: GameSession[]
  /** Équipes et missions où il reste des réponses à valider. */
  pending: (Pick<TeamSubmission, 'mission_id' | 'bonus_state'> & { items: Pick<AnswerItem, 'status'>[] })[]
  loaded: boolean
  error: string | null
}

export interface AdminMissionGroup<T> {
  key: string
  session: GameSession | null
  missions: T[]
}

/**
 * Missions groupées comme dans le menu et chez les joueurs : le fil rouge, puis une section par session.
 * Sans session, une seule liste.
 */
export function groupMissions<T extends { session_id: string | null }>(
  missions: T[], sessions: GameSession[], split: boolean,
): AdminMissionGroup<T>[] {
  if (!split) return [{ key: 'all', session: null, missions }]
  const known = new Set(sessions.map(s => s.id))
  return [
    { key: 'all', session: null, missions: missions.filter(m => !m.session_id || !known.has(m.session_id)) },
    ...sessions.map(session => ({
      key: session.id,
      session,
      missions: missions.filter(m => m.session_id === session.id),
    })),
  ]
}

let channel: RealtimeChannel | null = null
let refreshTimer: ReturnType<typeof setTimeout> | undefined

/** Partie ouverte dans le back-office : données du menu, partagées entre les pages et tenues à jour en direct. */
export function useAdminGame() {
  const supabase = useAdminSupabase()
  const state = useState<AdminGameState>('admin-game', () => ({
    id: null, game: null, missions: [], sessions: [], pending: [], loaded: false, error: null,
  }))

  async function refresh() {
    const id = state.value.id
    if (!id) return
    const [gameRes, missionsRes, sessionsRes, pendingRes] = await Promise.all([
      supabase.from('games').select('*').eq('id', id).maybeSingle(),
      supabase.from('missions').select('id, title, session_id, is_key').eq('game_id', id).order('position').order('created_at'),
      supabase.from('game_sessions').select('*').eq('game_id', id),
      supabase.from('submissions').select('mission_id, bonus_state, items:answer_items(status)').eq('game_id', id).or('status.eq.pending,bonus_state.eq.pending'),
    ])
    if (state.value.id !== id) return // partie changée entre-temps
    const error = gameRes.error ?? missionsRes.error ?? sessionsRes.error ?? pendingRes.error
    if (error) {
      state.value.error = friendlyError(error)
      return
    }
    state.value.game = gameRes.data as Game | null
    state.value.missions = missionsRes.data as NavMission[]
    state.value.sessions = sortSessions(sessionsRes.data as GameSession[])
    state.value.pending = pendingRes.data as unknown as AdminGameState['pending']
    state.value.error = null
    state.value.loaded = true
  }

  function scheduleRefresh() {
    clearTimeout(refreshTimer)
    refreshTimer = setTimeout(refresh, 300)
  }

  function start(id: string) {
    if (state.value.id === id && channel) return
    stop()
    state.value = { id, game: null, missions: [], sessions: [], pending: [], loaded: false, error: null }
    refresh()
    const filter = `game_id=eq.${id}`
    channel = supabase
      .channel(`admin-nav:${id}`)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'submissions', filter }, scheduleRefresh)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'missions', filter }, scheduleRefresh)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'game_sessions', filter }, scheduleRefresh)
      .on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'games', filter: `id=eq.${id}` }, scheduleRefresh)
      .subscribe((status) => {
        if (status === 'SUBSCRIBED') scheduleRefresh()
      })
  }

  function stop() {
    clearTimeout(refreshTimer)
    if (channel) supabase.removeChannel(channel)
    channel = null
    state.value.id = null
  }

  const game = computed(() => state.value.game)
  const groups = computed(() => groupMissions(state.value.missions, state.value.sessions, hasSessions(state.value.game, state.value.sessions)))

  /** Numéro de chaque mission, dans l'ordre du menu. */
  const numbers = computed(() => new Map(groups.value.flatMap(g => g.missions).map((m, i) => [m.id, i + 1])))

  /** Nombre de réponses à valider, par mission (comme dans l'onglet Correction). */
  const answersToReview = computed(() => {
    const counts = new Map<string, number>()
    for (const submission of state.value.pending) {
      counts.set(submission.mission_id, (counts.get(submission.mission_id) ?? 0) + itemsToReview(submission))
    }
    return counts
  })

  return { state, game, groups, numbers, answersToReview, start, stop, refresh, scheduleRefresh }
}
