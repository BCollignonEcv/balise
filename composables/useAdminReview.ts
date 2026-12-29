import type { RealtimeChannel } from '@supabase/supabase-js'
import type {
  Game, Mission, MissionSecret, ScoreAdjustment, Team, TeamSubmission,
} from '~/types/database'

export type MissionWithSecret = Mission & { secret: MissionSecret | null }

/**
 * Données de validation d'une partie (admin), tenues à jour en direct :
 * équipes, missions (avec réponses attendues), soumissions, ajustements.
 */
export function useAdminReview(gameId: string) {
  const supabase = useAdminSupabase()

  const game = ref<Game | null>(null)
  const teams = ref<Team[]>([])
  const missions = ref<MissionWithSecret[]>([])
  const submissions = ref<TeamSubmission[]>([])
  const adjustments = ref<ScoreAdjustment[]>([])
  const loading = ref(true)
  const error = ref<string | null>(null)

  let channel: RealtimeChannel | null = null
  let refreshTimer: ReturnType<typeof setTimeout> | undefined

  async function fetchSubmissions() {
    const [subsRes, adjRes] = await Promise.all([
      supabase
        .from('submissions')
        .select(SUBMISSION_SELECT)
        .eq('game_id', gameId)
        .order('created_at', { ascending: false })
        .order('created_at', { referencedTable: 'items' }),
      supabase.from('score_adjustments').select('*').eq('game_id', gameId).order('created_at', { ascending: false }),
    ])
    if (subsRes.error || adjRes.error) {
      error.value = friendlyError(subsRes.error ?? adjRes.error)
      return
    }
    submissions.value = subsRes.data as unknown as TeamSubmission[]
    adjustments.value = adjRes.data as ScoreAdjustment[]
  }

  async function load() {
    loading.value = true
    const [gameRes, teamsRes, missionsRes] = await Promise.all([
      supabase.from('games').select('*').eq('id', gameId).maybeSingle(),
      supabase.from('teams').select('*').eq('game_id', gameId).order('position').order('created_at'),
      supabase.from('missions').select('*, secret:mission_secrets(*)').eq('game_id', gameId).order('position'),
    ])
    const err = gameRes.error ?? teamsRes.error ?? missionsRes.error
    if (err) error.value = friendlyError(err)
    else if (!gameRes.data) error.value = 'Partie introuvable.'
    else {
      game.value = gameRes.data as Game
      teams.value = teamsRes.data as Team[]
      missions.value = missionsRes.data as MissionWithSecret[]
      await fetchSubmissions()
    }
    loading.value = false
  }

  function scheduleRefresh() {
    clearTimeout(refreshTimer)
    refreshTimer = setTimeout(fetchSubmissions, 300)
  }

  useCatchUp(scheduleRefresh)

  onMounted(async () => {
    await load()
    channel = supabase
      .channel(`admin-review:${gameId}`)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'submissions', filter: `game_id=eq.${gameId}` }, scheduleRefresh)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'score_adjustments', filter: `game_id=eq.${gameId}` }, scheduleRefresh)
      // Aussi rappelé après chaque reconnexion : les événements manqués ne sont pas rejoués.
      .subscribe((status) => {
        if (status === 'SUBSCRIBED') scheduleRefresh()
      })
  })

  onBeforeUnmount(() => {
    clearTimeout(refreshTimer)
    if (channel) supabase.removeChannel(channel)
  })

  /** Dans l'ordre du menu : fil rouge, puis sessions. */
  const { numbers } = useAdminGame()
  const ordered = computed(() => [...missions.value].sort((a, b) => (numbers.value.get(a.id) ?? 0) - (numbers.value.get(b.id) ?? 0)))

  const missionById = computed(() => new Map(missions.value.map(m => [m.id, m])))
  const teamById = computed(() => new Map(teams.value.map(t => [t.id, t])))

  /** Nombre d'envois à vérifier (d'une équipe, ou de toute la partie). */
  function pendingCount(teamId?: string) {
    return submissions.value.reduce((sum, s) => sum + (!teamId || s.team_id === teamId ? itemsToReview(s) : 0), 0)
  }

  function scoreOf(teamId: string) {
    return teamScore(
      missions.value,
      submissions.value.filter(s => s.team_id === teamId),
      adjustments.value.filter(a => a.team_id === teamId),
    )
  }

  /* ---- Actions ---- */

  async function addAdjustment(teamId: string, points: number, reason: string) {
    const { error: err } = await supabase
      .from('score_adjustments')
      .insert({ game_id: gameId, team_id: teamId, points, reason: reason.trim() })
    if (err) throw new Error(friendlyError(err))
    await fetchSubmissions()
  }

  async function deleteAdjustment(adjustment: ScoreAdjustment) {
    const { error: err } = await supabase.from('score_adjustments').delete().eq('id', adjustment.id)
    if (err) throw new Error(friendlyError(err))
    await fetchSubmissions()
  }

  return {
    game, teams, missions: ordered, submissions, adjustments, loading, error,
    missionById, teamById, pendingCount, scoreOf, addAdjustment, deleteAdjustment,
  }
}
