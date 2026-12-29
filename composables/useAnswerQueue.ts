import type { Mission } from '~/types/database'
import type { DraftFile } from '~/composables/useSubmitAnswer'

export interface QueuedFile {
  id: string
  missionId: string
  kind: 'photo' | 'video'
  previewUrl: string
  /**
   * preparing : vérification et compression · held : trop de fichiers choisis, rien ne part ·
   * waiting : dans la file · sending : en route · problem : écarté ou interrompu.
   */
  status: 'preparing' | 'held' | 'waiting' | 'sending' | 'problem'
  title: string
  text: string
  /** L'envoi peut être relancé tel quel. */
  retry: boolean
  /** Coupure de réseau : relancé tout seul dès que la connexion revient. */
  offline: boolean
  sentBytes: number
  totalBytes: number
}

interface QueueContext {
  mission: Mission
  gameId: string
  teamId: string
}

interface Work extends QueueContext {
  draft: DraftFile | null
  tried: boolean
  abort: AbortController
}

/*
 * Hors du composant : les photos continuent de partir quand le joueur quitte la mission,
 * et il les retrouve en y revenant.
 */
const queue = ref<QueuedFile[]>([])
const work = new Map<string, Work>()
let running = false
let watching = false

const isBusy = (f: QueuedFile) => f.status === 'preparing' || f.status === 'waiting' || f.status === 'sending'

export function useAnswerQueue(missionId: () => string) {
  const gameData = usePlayerGameData()
  const { submit } = useSubmitAnswer()

  const files = computed(() => queue.value.filter(f => f.missionId === missionId()))
  const held = computed(() => files.value.filter(f => f.status === 'held'))
  const busyCount = computed(() => files.value.filter(isBusy).length)

  const find = (id: string) => queue.value.find(f => f.id === id)

  function sentHashes(mission: string): string[] {
    return gameData.data.value.submissions
      .filter(s => s.mission_id === mission)
      .flatMap(s => s.items.flatMap(i => i.media?.file_hash ?? []))
  }

  function drop(id: string) {
    const file = find(id)
    if (!file) return
    const job = work.get(id)
    job?.abort.abort()
    URL.revokeObjectURL(file.previewUrl)
    if (job?.draft) URL.revokeObjectURL(job.draft.previewUrl)
    work.delete(id)
    queue.value = queue.value.filter(f => f.id !== id)
  }

  function fail(id: string, problem: { title: string; text: string }, retry = false, offline = false) {
    const file = find(id)
    if (file) Object.assign(file, { status: 'problem', retry, offline, ...problem })
  }

  async function prepare(id: string, source: File) {
    const job = work.get(id)!
    const known = [
      ...sentHashes(job.mission.id),
      ...[...work].flatMap(([other, w]) => (other !== id && w.mission.id === job.mission.id && w.draft?.fileHash) || []),
    ]
    let result: DraftFile | FileProblem
    try {
      result = await prepareAnswerFile(source, job.mission.answer_types, known)
    }
    catch {
      result = { title: 'Fichier illisible', text: 'Le téléphone n’a pas réussi à lire ce fichier. Essaie avec un autre.' }
    }
    const file = find(id)
    if (!file) {
      if (!isFileProblem(result)) URL.revokeObjectURL(result.previewUrl)
      return
    }
    if (isFileProblem(result)) return fail(id, result)
    job.draft = result
    // La version compressée s'affiche partout, même quand l'originale ne le peut pas (HEIC).
    URL.revokeObjectURL(file.previewUrl)
    file.previewUrl = result.previewUrl
    file.kind = result.kind
    file.totalBytes = result.blob.size
  }

  /** Ajoute les fichiers choisis. Tous restent affichés s'il y en a trop : au joueur de retirer. */
  async function add(sources: File[], context: QueueContext, filesLeft: () => number) {
    const ids = sources.map((source) => {
      const id = randomId()
      work.set(id, { ...context, draft: null, tried: false, abort: new AbortController() })
      queue.value.push({
        id, missionId: context.mission.id, kind: source.type.startsWith('video/') ? 'video' : 'photo',
        previewUrl: URL.createObjectURL(source), status: 'preparing', title: '', text: '',
        retry: false, offline: false, sentBytes: 0, totalBytes: source.size,
      })
      return id
    })
    for (const [index, id] of ids.entries()) await prepare(id, sources[index]!)
    const ready = ids.map(find).filter((f): f is QueuedFile => f?.status === 'preparing')
    const others = queue.value.filter(f => f.missionId === context.mission.id && isBusy(f) && !ids.includes(f.id)).length
    const status = ready.length + others > filesLeft() ? 'held' : 'waiting'
    for (const file of ready) file.status = status
    run()
  }

  /** Fichiers retenus : partent une fois le compte bon. */
  function release() {
    for (const file of held.value) file.status = 'waiting'
    run()
  }

  function retry(id: string) {
    const file = find(id)
    if (!file || !work.get(id)?.draft) return
    work.get(id)!.abort = new AbortController()
    Object.assign(file, { status: 'waiting', title: '', text: '', retry: false, offline: false })
    run()
  }

  async function run() {
    watchPage()
    if (running) return
    running = true
    try {
      for (let next = nextFile(); next; next = nextFile()) await send(next)
    }
    finally {
      running = false
    }
  }
  const nextFile = () => queue.value.find(f => f.status === 'waiting')

  async function send(file: QueuedFile) {
    const { id } = file
    const job = work.get(id)!
    const { draft } = job
    // Coupé juste après l'enregistrement : le fichier est déjà dans la réponse, rien à refaire.
    if (job.tried && draft!.fileHash && sentHashes(job.mission.id).includes(draft!.fileHash)) return drop(id)
    Object.assign(file, { status: 'sending', sentBytes: 0 })
    job.tried = true
    try {
      await submit({
        mission: job.mission, gameId: job.gameId, teamId: job.teamId,
        text: '', position: null, comment: '', files: [draft!],
        signal: job.abort.signal,
        onBytes: (sent, total) => {
          const current = find(id)
          if (current) Object.assign(current, { sentBytes: sent, totalBytes: total })
        },
      })
      await gameData.refresh()
      drop(id)
    }
    catch (e) {
      const message = (e as Error).message
      const noun = file.kind === 'video' ? 'ta vidéo' : 'ta photo'
      if (/déjà été envoyé/.test(message)) fail(id, DUPLICATE_PROBLEM(file.kind))
      else if (isNetworkError(message)) {
        fail(id, { title: 'Envoi interrompu', text: `La connexion a coupé. On garde ${noun} : elle repartira dès que le réseau revient, ou réessaie maintenant.` }, true, true)
      }
      else fail(id, { title: 'Envoi impossible', text: message }, true)
      gameData.refresh()
    }
  }

  /** Une seule fois : reprise au retour du réseau, et avertissement si on ferme pendant un envoi. */
  function watchPage() {
    if (watching) return
    watching = true
    window.addEventListener('online', () => {
      for (const file of queue.value.filter(f => f.offline)) retry(file.id)
    })
    window.addEventListener('beforeunload', (event) => {
      if (queue.value.some(isBusy)) event.preventDefault()
    })
  }

  return { files, held, busyCount, add, release, retry, drop }
}
