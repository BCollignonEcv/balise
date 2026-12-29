import type { Mission } from '~/types/database'
import type { AnswerType } from '~/types/game'
import type { MissionProgress } from '~/utils/scoring'

const plural = (n: number, one: string, many = `${one}s`) => `${n} ${n > 1 ? many : one}`
export const countOf = plural

const isFile = (t: AnswerType) => t === 'photo' || t === 'video'

/** Nom d'un envoi selon ce que la mission accepte. */
export function fileWord(types: AnswerType[]): 'photo' | 'vidéo' | 'fichier' {
  if (types.includes('photo')) return types.includes('video') ? 'fichier' : 'photo'
  return 'vidéo'
}

/** Ce que l'équipe doit envoyer : « 1 photo », « Un texte », « Photo, texte ». */
export function expectedAnswer(types: AnswerType[], limit: number, rule: Partial<Pick<Mission, 'answer_rule' | 'answer_format'>> = {}): string {
  const files = types.filter(isFile)
  const others = types.filter(t => !isFile(t))
  if (!others.length) {
    if (files.length > 1 && rule.answer_rule === 'all') return '1 photo et 1 vidéo'
    if (files.length > 1) return limit > 1 ? `${limit} photos ou vidéos` : 'Une photo ou une vidéo'
    if (files[0] === 'video') return limit > 1 ? `${limit} vidéos` : 'Une vidéo'
    return plural(limit, 'photo')
  }
  const text = rule.answer_format === 'number' ? 'nombre' : 'texte'
  if (types.length === 1) return types[0] === 'text' ? `Un ${text}` : 'Ta position'
  const names: Record<AnswerType, string> = { photo: 'photo', video: 'vidéo', text, gps: 'position' }
  const list = (['photo', 'video', 'text', 'gps'] as const).filter(t => types.includes(t)).map(t => `1 ${names[t]}`).join(rule.answer_rule === 'all' ? ' et ' : ' ou ')
  return list
}

export interface MissionSummary {
  answerTypes: AnswerType[]
  basePoints: number
  maxValidations: number
  isKey: boolean
  rule?: Partial<Pick<Mission, 'answer_rule' | 'answer_format'>>
  progress?: MissionProgress | null
}

/** Deuxième ligne d'une mission dans la liste : « 7 / 10 photos, 10 pts chacune ». */
export function missionSubtitle(m: MissionSummary): string {
  if (m.isKey) return 'Mission clé'
  const repeatable = m.maxValidations > 1
  const limit = m.progress?.fileLimit ?? m.maxValidations
  const pts = `${m.basePoints} pts${repeatable ? ' chacune' : ''}`
  if (m.answerTypes.length && m.answerTypes.every(isFile) && limit > 1 && m.rule?.answer_rule !== 'all') {
    const word = m.answerTypes.length > 1 ? 'photos ou vidéos' : m.answerTypes[0] === 'video' ? 'vidéos' : 'photos'
    if (repeatable || m.progress?.filesUsed) return `${m.progress?.filesUsed ?? 0} / ${limit} ${word}, ${pts}`
    return `Jusqu’à ${limit} ${word}, ${pts}`
  }
  const expected = expectedAnswer(m.answerTypes, 1, m.rule)
  return repeatable ? `${expected}, ${m.progress?.validatedCount ?? 0} / ${m.maxValidations}, ${m.basePoints} pts la réponse` : `${expected}, ${pts}`
}

/** « Il manque un nombre » : ce qu'il reste à envoyer quand tout est demandé. */
export function missingText(missing: AnswerType[], rule: MissionSummary['rule']): string {
  const names: Record<AnswerType, string> = {
    photo: 'une photo', video: 'une vidéo', text: rule?.answer_format === 'number' ? 'un nombre' : 'un texte', gps: 'ta position',
  }
  return `Il manque ${missing.map(t => names[t]).join(' et ')}`
}

export type MissionTone = 'todo' | 'pending' | 'validated' | 'refused' | 'closed'

/** Troisième ligne : où en est l'équipe. */
export function missionState(m: MissionSummary & { closed: boolean; done: boolean }): { label: string; tone: MissionTone } {
  const p = m.progress
  if (!p) return { label: 'À faire', tone: 'todo' }
  if (p.missing.length && !m.closed && p.status !== 'refused') return { label: missingText(p.missing, m.rule), tone: 'todo' }
  const word = fileWord(m.answerTypes)
  const onlyFiles = m.answerTypes.every(isFile)
  const feminine = onlyFiles && word !== 'fichier'
  const refused = onlyFiles ? `${plural(p.refusedCount, word)} refusé${feminine ? 'e' : ''}${p.refusedCount > 1 ? 's' : ''}` : 'Réponse refusée'

  if (p.pendingCount) {
    return { label: onlyFiles ? `${plural(p.pendingCount, word)} en attente` : 'En attente de correction', tone: 'pending' }
  }
  if (p.status === 'pending') return { label: 'En attente de correction', tone: 'pending' }
  if (p.status === 'refused') return { label: p.refusedCount ? refused : 'Terminée', tone: p.refusedCount ? 'refused' : 'closed' }
  if (p.completed || (p.status === 'validated' && (m.closed || m.done))) {
    return { label: m.maxValidations > 1 ? `Réussie ${p.validatedCount} fois` : 'Réussie', tone: 'validated' }
  }
  if (p.refusedCount) return { label: refused, tone: 'refused' }
  return p.status === 'validated' ? { label: 'En cours', tone: 'todo' } : { label: 'À faire', tone: 'todo' }
}
