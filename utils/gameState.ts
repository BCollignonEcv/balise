import type { Game } from '~/types/database'

/** État d'une partie, déduit de ses dates et de son ouverture aux joueurs. */
export type GameState = 'preparing' | 'upcoming' | 'live' | 'finished'

export const GAME_STATE_LABELS: Record<GameState, string> = {
  preparing: 'En préparation',
  upcoming: 'À venir',
  live: 'En cours',
  finished: 'Terminée',
}

/**
 * En base, « draft » veut dire fermée aux joueurs, et « live » ouverte : les dates font le reste.
 * « finished » n'est plus écrit, mais d'anciennes parties ont été clôturées ainsi avant l'heure.
 */
export function gameState(game: Pick<Game, 'status' | 'starts_at' | 'deadline_at'>, nowMs: number): GameState {
  if (game.status === 'draft') return 'preparing'
  if (game.status === 'finished' || nowMs >= new Date(game.deadline_at).getTime()) return 'finished'
  return game.starts_at && nowMs < new Date(game.starts_at).getTime() ? 'upcoming' : 'live'
}
