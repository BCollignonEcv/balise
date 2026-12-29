import type { RealtimeChannel } from '@supabase/supabase-js'
import type { GameSession, Mission, ScoreAdjustment, TeamSubmission, UpcomingMission } from '~/types/database'

interface PlayerGameData {
  key: string | null
  missions: Mission[]
  /** Sessions de la partie (partie splitée). */
  sessions: GameSession[]
  /** Aperçu des missions dont la session n'a pas commencé (le contenu reste caché). */
  upcoming: UpcomingMission[]
  submissions: TeamSubmission[]
  adjustments: ScoreAdjustment[]
  /** Joueurs de l'équipe : fixe le nombre de photos acceptées par défaut. */
  teamSize: number
  loaded: boolean
  error: string | null
}

let channel: RealtimeChannel | null = null
let refreshTimer: ReturnType<typeof setTimeout> | undefined
let noticeTimer: ReturnType<typeof setTimeout> | undefined

/**
 * Missions de la partie + soumissions et ajustements de l'équipe, tenus à jour
 * en direct. Démarré par la page /j/[code] dès que le participant est identifié.
 */
export function usePlayerGameData() {
  const supabase = usePlayerSupabase()
  const { state: session } = usePlayerSession()
  const data = useState<PlayerGameData>('player-game-data', () => ({
    key: null,
    missions: [],
    sessions: [],
    upcoming: [],
    submissions: [],
    adjustments: [],
    teamSize: 1,
    loaded: false,
    error: null,
  }))

  /** Sessions dans l'ordre des étapes ; le nom de celles qui sont cachées reste sur le serveur. */
  async function loadSessions(gameId: string) {
    const { data: rows, error } = await supabase.rpc('get_player_sessions', { p_game_id: gameId })
    // Base pas encore à jour (migration 0023)
    if (error?.code === 'PGRST202') {
      const old = await supabase.from('game_sessions').select('*').eq('game_id', gameId)
      return { data: sortSessions((old.data ?? []) as GameSession[]), error: old.error }
    }
    return { data: ((rows ?? []) as GameSession[]).map(s => ({ ...s, label: s.label ?? '' })), error }
  }

  async function fetchAll(gameId: string, teamId: string) {
    const [missionsRes, submissionsRes, adjustmentsRes, sessionsRes, upcomingRes, membersRes] = await Promise.all([
      supabase.from('missions').select('*').eq('game_id', gameId).order('position').order('created_at'),
      supabase
        .from('submissions')
        .select(PLAYER_SUBMISSION_SELECT)
        .eq('team_id', teamId)
        .order('created_at', { ascending: false })
        .order('created_at', { referencedTable: 'items' }),
      supabase.from('score_adjustments').select('*').eq('team_id', teamId).order('created_at', { ascending: false }),
      loadSessions(gameId),
      supabase.rpc('get_upcoming_missions', { p_game_id: gameId }),
      supabase.from('participants').select('id', { count: 'exact', head: true }).eq('team_id', teamId),
    ])
    const error = missionsRes.error ?? submissionsRes.error ?? adjustmentsRes.error ?? sessionsRes.error ?? upcomingRes.error ?? membersRes.error
    if (error) {
      data.value.error = friendlyError(error)
      return
    }
    data.value.missions = missionsRes.data as Mission[]
    data.value.submissions = holdRefusals(submissionsRes.data as unknown as TeamSubmission[], () => fetchAll(gameId, teamId))
    data.value.adjustments = adjustmentsRes.data as ScoreAdjustment[]
    data.value.sessions = sessionsRes.data
    data.value.upcoming = upcomingRes.data as UpcomingMission[]
    data.value.teamSize = membersRes.count ?? 1
    data.value.error = null
    data.value.loaded = true
  }

  /** Refus trop récents : encore « en attente » pour l'équipe, puis relus une fois le délai passé. */
  function holdRefusals(submissions: TeamSubmission[], reload: () => void): TeamSubmission[] {
    clearTimeout(noticeTimer)
    let wait = 0
    const shown = submissions.map(s => ({
      ...s,
      items: s.items.map((item) => {
        const left = refusalWait(item, Date.now() + session.value.clockOffsetMs)
        if (!left) return item
        wait = Math.max(wait, left)
        return { ...item, status: 'pending' as const, refusal_reason: null }
      }),
    }))
    if (wait) noticeTimer = setTimeout(reload, wait + 100)
    return shown
  }

  /** Recharge en regroupant les événements rapprochés (plusieurs changements d'affilée). */
  function scheduleRefresh(gameId: string, teamId: string) {
    clearTimeout(refreshTimer)
    refreshTimer = setTimeout(() => fetchAll(gameId, teamId), 300)
  }

  async function start(gameId: string, teamId: string) {
    const key = `${gameId}:${teamId}`
    if (data.value.key === key && channel) return
    stop()
    data.value = { key, missions: [], sessions: [], upcoming: [], submissions: [], adjustments: [], teamSize: 1, loaded: false, error: null }
    await fetchAll(gameId, teamId)

    const refresh = () => scheduleRefresh(gameId, teamId)
    channel = supabase
      .channel(`team:${teamId}`)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'submissions', filter: `team_id=eq.${teamId}` }, refresh)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'score_adjustments', filter: `team_id=eq.${teamId}` }, refresh)
      // Mission ajoutée, modifiée ou supprimée par l'admin pendant la partie
      .on('postgres_changes', { event: '*', schema: 'public', table: 'missions', filter: `game_id=eq.${gameId}` }, refresh)
      // Aussi rappelé après chaque reconnexion : les événements manqués ne sont pas rejoués.
      .subscribe((status) => {
        if (status === 'SUBSCRIBED') refresh()
      })
  }

  function stop() {
    clearTimeout(refreshTimer)
    clearTimeout(noticeTimer)
    if (channel) supabase.removeChannel(channel)
    channel = null
    data.value.key = null
  }

  /** Rechargement complet (retour sur l'onglet, modification des missions par l'admin…). */
  function refresh() {
    const [gameId, teamId] = data.value.key?.split(':') ?? []
    if (gameId && teamId) return fetchAll(gameId, teamId)
  }

  return { data, start, stop, refresh }
}
