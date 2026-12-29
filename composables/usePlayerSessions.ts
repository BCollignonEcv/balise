import type { GameSession, Mission } from '~/types/database'
import type { SessionState } from '~/utils/sessions'

type GameClock = Pick<ReturnType<typeof useGameClock>, 'now' | 'startsAtMs'>

/**
 * État d'une session pour l'équipe : celui de l'horloge, plus « locked » quand
 * l'heure est atteinte mais que la mission clé n'est pas encore validée.
 */
export type TeamSessionState = SessionState | 'locked'

/**
 * Sessions côté participant : état de chaque session et de chaque
 * mission à l'heure du serveur. Le serveur reste seul juge à l'envoi d'une réponse.
 */
export function usePlayerSessions(clock: GameClock) {
  const { game } = usePlayerSession()
  const { data } = usePlayerGameData()

  const isSplit = computed(() => hasSessions(game.value, data.value.sessions))

  function sessionOf(mission: { session_id: string | null }): GameSession | null {
    return missionSession(mission, data.value.sessions, game.value?.mode)
  }

  /** Mission clé de la session (toujours visible : elle est disponible toute la partie). */
  function keyOf(session: GameSession): Mission | null {
    return data.value.missions.find(m => m.is_key && m.session_id === session.id) ?? null
  }

  function keyValidated(session: GameSession): boolean {
    const key = keyOf(session)
    return !key || data.value.submissions.some(s => s.mission_id === key.id && validationsOf(s) > 0)
  }

  function stateOf(session: GameSession): TeamSessionState {
    const state = sessionState(session, clock.startsAtMs.value, clock.now.value)
    return state === 'open' && !keyValidated(session) ? 'locked' : state
  }

  /** Mission sans session ou mission clé : toujours ouverte. */
  function missionState(mission: { session_id: string | null; is_key?: boolean }): TeamSessionState {
    const session = sessionOf(mission)
    if (!session || mission.is_key) return 'open'
    return stateOf(session)
  }

  /** « Étape 2 », dans l'ordre d'ouverture. */
  function stepLabel(session: GameSession): string {
    return `Étape ${data.value.sessions.findIndex(s => s.id === session.id) + 1}`
  }

  /** Nom de l'étape, ou « Étape 2 » tant que le serveur le garde caché. */
  function sessionName(session: GameSession): string {
    return session.label || stepLabel(session)
  }

  /** Numéro d'une mission : son rang dans toute la partie, comme dans le back-office. */
  const numbers = computed(() => {
    const all = [...data.value.missions, ...data.value.upcoming].sort((a, b) => a.position - b.position)
    return new Map(groupMissions(all, data.value.sessions, isSplit.value).flatMap(g => g.missions).map((m, i) => [m.id, i + 1]))
  })

  function windowOf(session: GameSession) {
    return sessionWindow(session, clock.startsAtMs.value)
  }

  return { isSplit, sessionOf, keyOf, keyValidated, stateOf, missionState, windowOf, stepLabel, sessionName, numbers }
}

/** Bandeau « nouvelle session ouverte », affiché sur la liste des missions. */
export function useSessionOpenedNotice() {
  return useState<string | null>('session-opened-notice', () => null)
}
