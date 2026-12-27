import type { RealtimeChannel } from '@supabase/supabase-js'
import type { AnswerItem, Mission, SubmissionStatus, Team, TeamSubmission } from '~/types/database'

const REVIEW_ERRORS: Record<string, string> = {
  invalid_bonus: 'Nombre de bonus invalide.',
  item_not_found: 'Cet envoi n’existe plus : l’équipe vient peut-être de le retirer.',
  submission_not_found: 'Cette réponse n’existe plus.',
}

function reviewError(error: unknown): Error {
  const message = (error as { message?: string })?.message ?? ''
  const key = Object.keys(REVIEW_ERRORS).find(k => message.includes(k))
  return new Error(key ? REVIEW_ERRORS[key] : friendlyError(error))
}

/** Temps laissé pour annuler une suppression. */
export const UNDO_DELAY_MS = 5000

/** Suppression demandée, pas encore faite : l'envoi est masqué et peut revenir. */
export interface PendingRemoval {
  id: string
  label: string
  held: boolean
}

/** Réponses de toutes les équipes à une mission : correction élément par élément, en direct. */
export function useMissionReview(gameId: string, missionId: string, maxValidations: () => number) {
  const supabase = useAdminSupabase()

  const teams = ref<Team[]>([])
  /** Telles qu'enregistrées, suppressions en attente comprises. */
  const stored = ref<TeamSubmission[]>([])
  const loaded = ref(false)
  const loadError = ref<string | null>(null)
  /** Gardé jusqu'à la décision suivante, même si l'écran se recharge entre-temps. */
  const actionError = ref<string | null>(null)
  const error = computed(() => actionError.value ?? loadError.value)

  let channel: RealtimeChannel | null = null
  let timer: ReturnType<typeof setTimeout> | undefined
  /** Décisions en cours d'enregistrement : on ne recharge pas par-dessus. */
  let running = 0
  let changes = 0

  async function load() {
    const before = changes
    const [teamsRes, subsRes] = await Promise.all([
      supabase.from('teams').select('*').eq('game_id', gameId).order('position').order('created_at'),
      supabase.from('submissions').select(SUBMISSION_SELECT).eq('mission_id', missionId).order('created_at', { referencedTable: 'items' }),
    ])
    // Une décision a été prise pendant la lecture : ce résultat est déjà périmé.
    if (running || before !== changes) return
    const err = teamsRes.error ?? subsRes.error
    if (err) loadError.value = friendlyError(err)
    else {
      teams.value = teamsRes.data as Team[]
      stored.value = subsRes.data as unknown as TeamSubmission[]
      loadError.value = null
      loaded.value = true
    }
  }

  function scheduleLoad() {
    clearTimeout(timer)
    timer = setTimeout(load, 400)
  }

  useCatchUp(scheduleLoad)
  onMounted(() => {
    load()
    channel = supabase
      .channel(`admin-mission:${missionId}`)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'submissions', filter: `mission_id=eq.${missionId}` }, scheduleLoad)
      .subscribe((status) => {
        if (status === 'SUBSCRIBED') scheduleLoad()
      })
  })
  onBeforeUnmount(() => {
    // On quitte la page : plus moyen d'annuler, les suppressions demandées sont faites.
    for (const removal of [...removals.value]) commit(removal.id)
    clearTimeout(timer)
    if (channel) supabase.removeChannel(channel)
  })

  /* ---- Suppressions annulables ---- */
  const removals = ref<PendingRemoval[]>([])
  /** Masqués jusqu'à ce que la base confirme (ou refuse) leur suppression. */
  const hidden = ref(new Set<string>())
  const timers = new Map<string, ReturnType<typeof setTimeout>>()

  /** Réponses affichées : comme si les suppressions en attente étaient déjà faites. */
  const submissions = computed<TeamSubmission[]>(() => {
    if (!hidden.value.size) return stored.value
    return stored.value.flatMap((s) => {
      const items = s.items.filter(i => !hidden.value.has(i.id))
      if (items.length === s.items.length) return [s]
      if (!items.length) return []
      const count = countValidations(items, maxValidations())
      return [{ ...s, items, validation_count: count, ...(count ? {} : { bonus_count: 0, bonus_state: 'none' as const }) }]
    })
  })

  function release(id: string) {
    const removal = removals.value.find(r => r.id === id)
    if (!removal) return
    removal.held = false
    clearTimeout(timers.get(id))
    timers.set(id, setTimeout(() => commit(id), UNDO_DELAY_MS))
  }

  /** Suspend le délai (souris ou focus sur le message). */
  function hold(id: string) {
    const removal = removals.value.find(r => r.id === id)
    if (removal) removal.held = true
    clearTimeout(timers.get(id))
  }

  function forget(id: string) {
    clearTimeout(timers.get(id))
    timers.delete(id)
    removals.value = removals.value.filter(r => r.id !== id)
  }

  /** Masque l'envoi tout de suite ; il n'est vraiment supprimé qu'à la fin du délai. */
  function removeItem(item: AnswerItem, label: string) {
    if (hidden.value.has(item.id)) return
    hidden.value = new Set(hidden.value).add(item.id)
    removals.value.push({ id: item.id, label, held: false })
    release(item.id)
  }

  function show(id: string) {
    const next = new Set(hidden.value)
    next.delete(id)
    hidden.value = next
  }

  function undo(id: string) {
    forget(id)
    show(id)
  }

  async function commit(id: string) {
    forget(id)
    try {
      await run(async () => {
        const res = await supabase.rpc('remove_answer_item', { p_item_id: id })
        if (!res.error && res.data) await supabase.storage.from(SUBMISSIONS_BUCKET).remove([res.data as string])
        return res
      })
      for (const s of stored.value) s.items = s.items.filter(i => i.id !== id)
      stored.value = stored.value.filter(s => s.items.length)
    }
    catch { /* l'envoi réapparaît, avec le message d'erreur */ }
    finally {
      show(id)
    }
  }

  const byTeam = computed(() => new Map(submissions.value.map(s => [s.team_id, s])))

  async function run(action: () => PromiseLike<{ error: unknown }>) {
    running++
    changes++
    actionError.value = null
    try {
      const { error: err } = await action()
      if (err) throw reviewError(err)
    }
    catch (e) {
      actionError.value = (e as Error).message
      throw e
    }
    finally {
      running--
      // Confirme (ou rétablit) l'affichage avec ce qui est réellement enregistré.
      if (!running) scheduleLoad()
    }
  }

  /** Affiché tout de suite, pour enchaîner les photos sans attendre le réseau. */
  function decide(item: AnswerItem, status: SubmissionStatus, mission: Mission) {
    const submission = stored.value.find(s => s.id === item.submission_id)
    item.status = status
    if (submission) submission.validation_count = countValidations(submission.items, mission.max_validations)
    return run(() => supabase.rpc('review_item', { p_item_id: item.id, p_status: status, p_comment: item.admin_comment }))
  }

  function setBonus(submissionId: string, count: number) {
    const submission = stored.value.find(s => s.id === submissionId)
    if (submission) Object.assign(submission, { bonus_count: count, bonus_state: 'reviewed' })
    return run(() => supabase.rpc('set_bonus', { p_submission_id: submissionId, p_count: count }))
  }

  /** Valide une équipe qui n'a rien envoyé (ex. objet remis en main propre). */
  async function validateWithoutAnswer(teamId: string) {
    await run(() => supabase.rpc('add_item_for_team', { p_mission_id: missionId, p_team_id: teamId }))
    await load()
  }

  async function addFile(teamId: string, file: File) {
    await run(async () => {
      const mime = photoMime(file)
      let blob: Blob = file
      let size: { width: number | null; height: number | null } = { width: null, height: null }
      if (mime) {
        const photo = await compressImage(file, { maxSize: MEDIA_LIMITS.photoMaxSize, quality: MEDIA_LIMITS.photoQuality })
        blob = photo.blob
        size = { width: photo.width, height: photo.height }
      }
      else if (file.size > MEDIA_LIMITS.maxVideoBytes) {
        throw new Error(`Vidéo trop lourde (${formatBytes(file.size)}, maximum ${formatBytes(MEDIA_LIMITS.maxVideoBytes)}).`)
      }
      const type = blob.type || file.type
      const path = `games/${gameId}/teams/${teamId}/${missionId}/${randomId()}.${mime ? extensionFor(type) : videoExtension(type, file.name)}`
      const upload = await supabase.storage.from(SUBMISSIONS_BUCKET).upload(path, blob, { contentType: type })
      if (upload.error) return upload
      const res = await supabase.rpc('add_item_for_team', {
        p_mission_id: missionId,
        p_team_id: teamId,
        p_media: { path, kind: mime ? 'photo' : 'video', mime: type, size_bytes: blob.size, ...size },
      })
      if (res.error) await supabase.storage.from(SUBMISSIONS_BUCKET).remove([path])
      return res
    })
    await load()
  }

  return { teams, submissions, byTeam, loaded, error, decide, setBonus, validateWithoutAnswer, addFile, removals, removeItem, undo, hold, release }
}
