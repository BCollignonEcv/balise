import type { AnswerItem, RefusalReason } from '~/types/database'

/** Libellé affiché sur la photo côté organisateur, et explication montrée à l'équipe. */
const REASONS: Record<RefusalReason, { label: string; explanation: string }> = {
  duplicate: { label: 'Doublon', explanation: 'elle ressemble à une autre déjà envoyée' },
  off_topic: { label: 'Hors sujet', explanation: 'elle ne correspond pas à la mission' },
  unreadable: { label: 'Illisible', explanation: 'on n’arrive pas à voir ce qu’elle montre' },
  nobody: { label: 'Sans joueur', explanation: 'on n’y voit personne de l’équipe' },
}

/** Raisons proposées après un refus. « Doublon » n'en fait pas partie : elle est donnée toute seule. */
export const QUICK_REASONS = (['off_topic', 'unreadable', 'nobody'] as const).map(value => ({ value, label: REASONS[value].label }))

export function refusalLabel(item: AnswerItem): string {
  return item.refusal_reason ? REASONS[item.refusal_reason].label : 'Refusée'
}

export function refusalExplanation(item: AnswerItem): string | null {
  return item.status === 'refused' && item.refusal_reason ? REASONS[item.refusal_reason].explanation : null
}

/**
 * Un refus n'est montré à l'équipe qu'après ce délai : l'organisateur a le temps de se reprendre,
 * et les refus donnés à la suite apparaissent ensemble.
 */
export const REFUSAL_NOTICE_MS = 10_000

/** Temps restant avant de montrer ce refus à l'équipe (0 : il peut l'être). */
export function refusalWait(item: AnswerItem, serverNow: number): number {
  if (item.status !== 'refused' || item.auto_validated || !item.reviewed_at) return 0
  // Borné : une horloge mal calée ne doit pas cacher un refus plus longtemps.
  return Math.min(REFUSAL_NOTICE_MS, Math.max(0, new Date(item.reviewed_at).getTime() + REFUSAL_NOTICE_MS - serverNow))
}
