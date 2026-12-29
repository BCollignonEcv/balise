import type { AnswerType, MissionStatus } from '~/types/game'
import type { AnswerItem, Mission, ScoreAdjustment, Submission, TeamSubmission } from '~/types/database'

export interface MissionProgress {
  status: MissionStatus
  validatedCount: number
  /** Éléments qui attendent une décision (hors textes qui accompagnent un fichier). */
  pendingCount: number
  refusedCount: number
  /** Pendant la partie : tout a été refusé (la mission reste à faire). */
  lastRefused: boolean
  /** Nombre maximum de validations atteint : plus aucune réponse possible. */
  completed: boolean
  /** Types qu'on peut encore envoyer. */
  open: AnswerType[]
  /** Toutes les réponses demandées et l'équipe a commencé : ce qu'il manque. */
  missing: AnswerType[]
  /** Photos et vidéos envoyées, sans les refusées, et maximum pour l'équipe. */
  filesUsed: number
  fileLimit: number
}

/** Même règle que public.file_limit côté serveur (qui reste seul juge à l'envoi). */
export function fileLimit(mission: Pick<Mission, 'max_files' | 'max_validations'>, teamSize: number): number {
  return mission.max_files ?? (mission.max_validations > 1 ? mission.max_validations : Math.max(1, teamSize))
}

/** Validations obtenues par une réponse (une photo validée compte même si d'autres attendent). */
export function validationsOf(submission: Submission): number {
  return submission.validation_count
}

export type AnswerRule = Pick<Mission, 'max_validations' | 'answer_types' | 'answer_rule'>

/** Éléments d'un type, chacun pour ce qu'il vaut. */
const countKind = (items: AnswerItem[], kind: AnswerItem['kind']) =>
  items.reduce((sum, i) => sum + (i.kind === kind ? Math.max(1, i.weight) : 0), 0)

/** Réponses complètes quand tous les types sont demandés. Même calcul que public.complete_answers. */
function completeAnswers(items: AnswerItem[], mission: AnswerRule): number {
  return Math.min(...mission.answer_types.map(t => countKind(items, t))) + items.filter(i => i.kind === 'manual').length
}

/** Même calcul que public.refresh_submission, pour afficher une décision sans attendre le serveur. */
export function countValidations(items: AnswerItem[], mission: AnswerRule): number {
  const max = mission.max_validations
  if (mission.answer_rule === 'all') return Math.min(max, completeAnswers(items.filter(i => i.status === 'validated'), mission))
  const validated = items.filter(i => i.status === 'validated')
  return Math.min(max, Math.max(validated.reduce((sum, i) => sum + i.weight, 0), validated.length ? 1 : 0))
}

/** Décisions attendues de l'organisateur : envois en attente, et bonus d'une réponse automatique. */
export function itemsToReview(submission: Pick<TeamSubmission, 'bonus_state'> & { items: Pick<AnswerItem, 'status'>[] }): number {
  return submission.items.filter(i => i.status === 'pending').length + (submission.bonus_state === 'pending' ? 1 : 0)
}

/**
 * Statut d'une mission pour une équipe.
 * - Pendant la partie, un refus ne ferme jamais la mission : elle reste « à faire ».
 * - Une fois la partie terminée, une mission sans réponse validée ni en attente est « refusée ».
 */
export function missionProgress(
  mission: Mission, submissions: TeamSubmission[], gameOver: boolean, teamSize: number,
): MissionProgress {
  const own = submissions.filter(s => s.mission_id === mission.id)
  const items = own.flatMap(s => s.items)
  const validatedCount = own.reduce((sum, s) => sum + validationsOf(s), 0)
  const pendingCount = items.filter(i => i.status === 'pending' && i.weight > 0).length

  let status: MissionStatus
  if (validatedCount > 0) status = 'validated'
  else if (items.some(i => i.status === 'pending')) status = 'pending'
  else status = gameOver ? 'refused' : 'todo'

  const kept = items.filter(i => i.status !== 'refused')
  const limit = fileLimit(mission, teamSize)
  const filesUsed = kept.filter(i => i.media).length
  const completed = validatedCount >= mission.max_validations
  const all = mission.answer_rule === 'all'
  const open = completed
    ? []
    : mission.answer_types.filter((t) => {
        if (t === 'photo' || t === 'video') return filesUsed < limit
        if (all) return countKind(kept, t) < mission.max_validations
        return validatedCount + pendingCount < mission.max_validations
      })
  // Une réponse complète de plus que ce qui est déjà validé
  const missing = all && !completed && kept.length
    ? mission.answer_types.filter(t => countKind(kept, t) <= validatedCount && !kept.some(i => i.kind === 'manual'))
    : []

  return {
    status,
    validatedCount,
    pendingCount,
    open,
    missing: missing.length < mission.answer_types.length ? missing : [],
    refusedCount: items.filter(i => i.status === 'refused').length,
    lastRefused: !gameOver && status === 'todo' && items.length > 0 && !kept.length,
    completed,
    filesUsed,
    fileLimit: limit,
  }
}

/** Essais qui restent pour une réponse vérifiée automatiquement ; null = illimités. */
export function attemptsLeft(mission: Pick<Mission, 'max_attempts'>, items: AnswerItem[]): number | null {
  if (mission.max_attempts == null) return null
  return Math.max(0, mission.max_attempts - items.filter(i => !i.media && i.status === 'refused' && i.auto_validated).length)
}

/** Points de base en plus si tout ce qui attend était validé. Même calcul que public.get_leaderboard. */
export function pendingPoints(submission: TeamSubmission, mission: Mission | undefined): number {
  if (!mission || !submission.items.some(i => i.status === 'pending')) return 0
  if (mission.answer_rule === 'all') {
    const possible = completeAnswers(submission.items.filter(i => i.status !== 'refused'), mission)
    return mission.base_points * Math.max(0, Math.min(mission.max_validations, possible) - validationsOf(submission))
  }
  const weight = submission.items.reduce((sum, i) => sum + (i.status === 'refused' ? 0 : i.weight), 0)
  return mission.base_points * Math.max(0, Math.min(mission.max_validations, Math.max(1, weight)) - validationsOf(submission))
}

/** Points d'une soumission : base (× validations accordées) + bonus obtenus. */
export function submissionPoints(submission: Submission, mission: Mission | undefined) {
  if (!mission || validationsOf(submission) === 0) return { base: 0, bonus: 0 }
  return {
    base: mission.base_points * validationsOf(submission),
    bonus: submission.bonus_count * (mission.bonus_points ?? 0),
  }
}

export interface TeamScore {
  base: number
  bonus: number
  adjustments: number
  total: number
  validatedMissions: number
}

/** Score d'une équipe = soumissions validées (base + bonus) + ajustements manuels. */
export function teamScore(missions: Mission[], submissions: Submission[], adjustments: ScoreAdjustment[]): TeamScore {
  const byId = new Map(missions.map(m => [m.id, m]))
  let base = 0
  let bonus = 0
  const validated = new Set<string>()
  for (const s of submissions) {
    const pts = submissionPoints(s, byId.get(s.mission_id))
    base += pts.base
    bonus += pts.bonus
    if (validationsOf(s) > 0) validated.add(s.mission_id)
  }
  const adj = adjustments.reduce((sum, a) => sum + a.points, 0)
  return { base, bonus, adjustments: adj, total: base + bonus + adj, validatedMissions: validated.size }
}
