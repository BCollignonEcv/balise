import type { RealtimeChannel } from '@supabase/supabase-js'
import type { AnswerItem, RefusalReason, SubmissionStatus, Team, TeamSubmission } from '~/types/database'

const REVIEW_ERRORS: Record<string, string> = {
  duplicate_file: 'Ce fichier est déjà dans la réponse de l’équipe.',
  invalid_weight: 'Cette photo ne peut pas compter autant de fois : la mission a un maximum.',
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

/** Suppression demandée, pas encore faite : les envois sont masqués et peuvent revenir. */
export interface PendingRemoval {
  id: number
  itemIds: string[]
  label: string
  /** Souris ou focus sur le message : le délai est suspendu. */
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
  const timers = new Map<number, ReturnType<typeof setTimeout>>()
  let lastRemoval = 0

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

  function hold(id: number) {
    const removal = removals.value.find(r => r.id === id)
    if (removal) removal.held = true
    clearTimeout(timers.get(id))
  }

  function release(id: number) {
    const removal = removals.value.find(r => r.id === id)
    if (!removal) return
    removal.held = false
    clearTimeout(timers.get(id))
    timers.set(id, setTimeout(() => commit(id), UNDO_DELAY_MS))
  }

  /** Masque les envois tout de suite ; ils ne sont vraiment supprimés qu'à la fin du délai. */
  function removeItems(items: AnswerItem[], label: string) {
    if (!items.length) return
    const itemIds = items.map(i => i.id)
    hidden.value = new Set([...hidden.value, ...itemIds])
    const id = ++lastRemoval
    removals.value.push({ id, itemIds, label, held: false })
    release(id)
  }

  /** Retire le message et rend ses envois. */
  function forget(id: number): string[] {
    clearTimeout(timers.get(id))
    timers.delete(id)
    const itemIds = removals.value.find(r => r.id === id)?.itemIds ?? []
    removals.value = removals.value.filter(r => r.id !== id)
    return itemIds
  }

  function show(itemIds: string[]) {
    hidden.value = new Set([...hidden.value].filter(id => !itemIds.includes(id)))
  }

  function undo(id: number) {
    show(forget(id))
  }

  async function commit(id: number) {
    const itemIds = forget(id)
    const done = new Set<string>()
    try {
      await run(() => each(itemIds, async (itemId) => {
        const res = await supabase.rpc('remove_answer_item', { p_item_id: itemId })
        if (res.error) return res
        done.add(itemId)
        if (res.data) await supabase.storage.from(SUBMISSIONS_BUCKET).remove([res.data as string])
        return res
      }))
    }
    catch { /* ce qui n'a pas pu être supprimé réapparaît, avec le message d'erreur */ }
    finally {
      for (const s of stored.value) s.items = s.items.filter(i => !done.has(i.id))
      stored.value = stored.value.filter(s => s.items.length)
      show(itemIds)
    }
  }

  const byTeam = computed(() => new Map(submissions.value.map(s => [s.team_id, s])))

  /** Une action à la fois : deux décisions sur la même photo gardent leur ordre. */
  let queue: Promise<unknown> = Promise.resolve()

  async function run(action: () => PromiseLike<{ error: unknown }>) {
    running++
    changes++
    actionError.value = null
    try {
      const result = queue.then(action)
      queue = result.catch(() => {})
      const { error: err } = await result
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

  /** Enregistre plusieurs envois à la fois, six par six. */
  async function each<T>(list: T[], call: (one: T) => PromiseLike<{ error: unknown }>) {
    let error: unknown = null
    for (let i = 0; i < list.length; i += 6) {
      const results = await Promise.all(list.slice(i, i + 6).map(call))
      error ??= results.find(r => r.error)?.error ?? null
    }
    return { error }
  }

  function recount(ids: Set<string>) {
    for (const s of stored.value) if (ids.has(s.id)) s.validation_count = countValidations(s.items, maxValidations())
  }

  /** Affiché tout de suite, pour enchaîner les photos sans attendre le réseau. */
  function decide(items: AnswerItem[], status: SubmissionStatus, reasonOf: (item: AnswerItem) => RefusalReason | null = () => null, times?: number) {
    for (const item of items) {
      item.refusal_reason = status === 'refused' ? reasonOf(item) : null
      item.status = status
      // Refusé, un envoi ne garde pas le nombre de fois qu'il comptait
      item.weight = status === 'validated' ? times ?? item.weight : Math.min(item.weight, 1)
    }
    recount(new Set(items.map(i => i.submission_id)))
    // Relevé maintenant : la photo peut encore changer avant que son tour arrive.
    const calls = items.map(item => ({ p_item_id: item.id, p_status: status, p_comment: item.admin_comment, p_reason: item.refusal_reason, p_weight: times ?? null }))
    return run(() => each(calls, call => supabase.rpc('review_item', call)))
  }

  /** « Ce n'est pas un doublon » : ces photos ne seront plus rapprochées. */
  function markDistinct(item: AnswerItem, others: AnswerItem[]) {
    item.not_duplicate_of = [...new Set([...(item.not_duplicate_of ?? []), ...others.map(o => o.id)])]
    return run(() => supabase.from('answer_items').update({ not_duplicate_of: item.not_duplicate_of }).eq('id', item.id))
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
      let details: { width: number | null; height: number | null; visual_hash: string | null } = { width: null, height: null, visual_hash: null }
      if (mime) {
        const photo = await compressImage(file, { maxSize: MEDIA_LIMITS.photoMaxSize, quality: MEDIA_LIMITS.photoQuality, fingerprint: true })
        blob = photo.blob
        details = { width: photo.width, height: photo.height, visual_hash: photo.visualHash }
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
        p_media: { path, kind: mime ? 'photo' : 'video', mime: type, size_bytes: blob.size, file_hash: await fileFingerprint(file), ...details },
      })
      if (res.error) await supabase.storage.from(SUBMISSIONS_BUCKET).remove([path])
      return res
    })
    await load()
  }

  return { teams, submissions, byTeam, loaded, error, decide, markDistinct, setBonus, validateWithoutAnswer, addFile, removals, removeItems, undo, hold, release }
}
