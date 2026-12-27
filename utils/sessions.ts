import type { GameMode, GameSession } from '~/types/database'

/** upcoming : pas encore commencée · open : en cours · closed : terminée. */
export type SessionState = 'upcoming' | 'open' | 'closed'

const MINUTE = 60 * 1000

/** Ouverture / fermeture réelles d'une session (ms), ou null si le début du jeu n'est pas connu. */
export function sessionWindow(session: GameSession, startsAtMs: number | null) {
  if (startsAtMs === null) return null
  return {
    opensAt: startsAtMs + session.start_offset_min * MINUTE,
    closesAt: startsAtMs + session.end_offset_min * MINUTE,
  }
}

/** Même règle que public.mission_state côté serveur (qui reste seul juge à l'envoi). */
export function sessionState(session: GameSession, startsAtMs: number | null, nowMs: number): SessionState {
  const w = sessionWindow(session, startsAtMs)
  if (!w || nowMs < w.opensAt) return 'upcoming'
  if (nowMs >= w.closesAt) return 'closed'
  return 'open'
}

/** La partie est-elle découpée en sessions ? Sinon, toutes les missions durent toute la partie. */
export function hasSessions(game: { mode: GameMode } | null | undefined, sessions: GameSession[]): boolean {
  return game?.mode === 'split' && sessions.length > 0
}

/** Session qui s'applique à une mission : aucune en partie classique ou si la mission n'en a pas. */
export function missionSession<T extends { session_id: string | null }>(
  mission: T,
  sessions: GameSession[],
  mode: GameMode | undefined,
): GameSession | null {
  if (mode !== 'split' || !mission.session_id) return null
  return sessions.find(s => s.id === mission.session_id) ?? null
}

/** Sessions triées par ouverture, puis fermeture, puis nom. */
export function sortSessions(sessions: GameSession[]): GameSession[] {
  return [...sessions].sort((a, b) =>
    a.start_offset_min - b.start_offset_min
    || a.end_offset_min - b.end_offset_min
    || a.label.localeCompare(b.label, 'fr'))
}

/** Décalage lisible : 0 → « 0h00 », 90 → « 1h30 ». */
export function formatOffset(minutes: number): string {
  const h = Math.floor(minutes / 60)
  const m = minutes % 60
  return `${h}h${String(m).padStart(2, '0')}`
}

/** « de 0h00 à 1h00 après le début » */
export function formatSessionOffsets(session: Pick<GameSession, 'start_offset_min' | 'end_offset_min'>): string {
  return `${formatOffset(session.start_offset_min)} → ${formatOffset(session.end_offset_min)} après le début`
}
