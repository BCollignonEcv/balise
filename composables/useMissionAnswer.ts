import type { AnswerItem } from '~/types/database'

/** Pourquoi on ne peut plus (ou pas encore) répondre. */
export interface AnswerClosed {
  kind: 'done' | 'sent' | 'wait' | 'over'
  title: string
  text: string
}

/** Une mission et la réponse de l'équipe : ce qui est envoyé, ce qui reste possible. */
export function useMissionAnswer(missionId: () => string | undefined) {
  const { data } = usePlayerGameData()
  const clock = useGameClock()
  const { gameOver, notStarted, now, startsAtMs } = clock
  const sessions = usePlayerSessions(clock)

  const mission = computed(() => data.value.missions.find(m => m.id === missionId()) ?? null)
  const number = computed(() => (mission.value ? sessions.numbers.value.get(mission.value.id) ?? null : null))
  /** Réponse de l'équipe : une seule par mission, tous les joueurs y ajoutent leurs envois. */
  const answer = computed(() => data.value.submissions.find(s => s.mission_id === missionId()) ?? null)
  const items = computed<AnswerItem[]>(() => answer.value?.items ?? [])
  const session = computed(() => (mission.value ? sessions.sessionOf(mission.value) : null))
  /** Une mission clé est toujours ouverte. */
  const state = computed(() => (session.value ? sessions.missionState(mission.value!) : null))
  const isKey = computed(() => !!session.value && !!mission.value?.is_key)
  const progress = computed(() => (mission.value
    ? missionProgress(mission.value, data.value.submissions, gameOver.value || state.value === 'closed', data.value.teamSize)
    : null))

  const acceptsFiles = computed(() => !!mission.value?.answer_types.some(t => t === 'photo' || t === 'video'))
  const filesLeft = computed(() => (progress.value ? Math.max(0, progress.value.fileLimit - progress.value.filesUsed) : 0))
  const attempts = computed(() => (mission.value ? attemptsLeft(mission.value, items.value) : null))
  const over = computed(() => gameOver.value || notStarted.value || (!!state.value && state.value !== 'open'))

  const earned = computed(() => {
    if (!answer.value) return 0
    const pts = submissionPoints(answer.value, mission.value ?? undefined)
    return pts.base + pts.bonus
  })

  const closed = computed<AnswerClosed | null>(() => {
    const m = mission.value
    const p = progress.value
    if (!m || !p) return null
    if (p.completed) {
      const times = m.max_validations > 1 ? `Maximum atteint, ${m.max_validations} fois. ` : ''
      return { kind: 'done', title: 'Mission réussie', text: `${times}${earned.value} points gagnés.` }
    }
    if (gameOver.value) return { kind: 'over', title: 'Partie terminée', text: 'Plus aucune réponse ne peut être envoyée.' }
    if (notStarted.value) return { kind: 'wait', title: 'Pas encore commencé', text: `Le jeu débute ${prefixed(startsAtMs.value!)}.` }
    if (state.value === 'closed') return { kind: 'over', title: 'Étape terminée', text: 'Plus aucune réponse ne peut être envoyée pour cette mission.' }
    if (state.value === 'upcoming') return { kind: 'wait', title: 'Pas encore ouverte', text: 'Cette étape n’a pas commencé.' }
    if (state.value === 'locked') return { kind: 'wait', title: 'À débloquer', text: 'Réussis d’abord la mission clé de cette étape.' }
    if (attempts.value === 0 && !(acceptsFiles.value && filesLeft.value > 0)) {
      return { kind: 'over', title: 'Plus d’essai', text: `Ton équipe a utilisé ${m.max_attempts! > 1 ? `ses ${m.max_attempts} essais` : 'son seul essai'} pour cette mission.` }
    }
    if (p.open.length) return null
    return {
      kind: 'sent',
      title: 'C’est envoyé',
      text: acceptsFiles.value && p.fileLimit > 1
        ? `Les ${p.fileLimit} envois possibles sont faits, l’organisateur va les vérifier.`
        : 'En attente de correction.',
    }
  })

  function prefixed(ms: number) {
    const hour = formatHour(ms, now.value)
    return hour.includes(' à ') ? hour : `à ${hour}`
  }

  return {
    ...sessions, mission, number, answer, items, session, state, isKey, progress, acceptsFiles, filesLeft,
    attempts, over, earned, closed, gameOver, notStarted, now, prefixed,
  }
}
