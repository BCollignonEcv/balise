import * as tus from 'tus-js-client'
import type { Mission } from '~/types/database'

/** Fichier préparé dans le formulaire (photo déjà compressée). */
export interface DraftFile {
  id: string
  kind: 'photo' | 'video'
  blob: Blob
  mime: string
  name: string
  previewUrl: string
  width: number | null
  height: number | null
  duration: number | null
  /** Empreintes : copie exacte et ressemblance (voir utils/duplicates). */
  fileHash: string | null
  visualHash: string | null
  /** Emplacement sur le serveur, fixé au premier essai : un envoi coupé reprend au même endroit. */
  path?: string
}

export interface DraftPosition {
  lat: number
  lng: number
  accuracy: number
}

export interface SubmitInput {
  mission: Mission
  gameId: string
  teamId: string
  text: string
  position: DraftPosition | null
  comment: string
  files: DraftFile[]
  /** Fichier enregistré sur le serveur : il peut quitter le formulaire. */
  onFileSent?: (id: string) => void
  /** Octets envoyés pour la vidéo en cours. */
  onBytes?: (sent: number, total: number) => void
  signal?: AbortSignal
}

export interface SubmitResult {
  id: string
  status: 'pending' | 'validated' | 'refused'
  auto: boolean
  wrong_text: boolean
  too_far: boolean
  /** Marge d'erreur GPS supérieure au rayon : la réponse attend la décision de l'admin. */
  imprecise?: boolean
  bonus_pending: boolean
}

export interface SubmitProgress {
  label: string
  /** 0–100, ou null si indéterminé. */
  percent: number | null
}

const SUBMIT_ERRORS: Record<string, string> = {
  deadline_passed: 'La date limite est dépassée : ta réponse n’a pas été prise en compte.',
  not_started: 'Le jeu n’a pas encore commencé.',
  session_not_open: 'Cette mission n’est pas encore ouverte pour ton équipe (session pas commencée ou mission clé non validée).',
  session_closed: 'La session de cette mission est terminée : ta réponse n’a pas été prise en compte.',
  max_reached: 'Cette mission a déjà atteint son nombre maximum de validations (ou une réponse est déjà en attente).',
  too_many_files: 'Ton équipe a déjà envoyé le nombre maximum de photos pour cette mission. Un coéquipier vient peut-être d’en ajouter.',
  no_attempts_left: 'Ton équipe a utilisé tous ses essais pour cette mission.',
  duplicate_file: 'Ce fichier a déjà été envoyé par ton équipe pour cette mission.',
  already_reviewed: 'Trop tard : l’organisateur vient de corriger cet envoi.',
  item_not_found: 'Cet envoi n’existe plus.',
  empty_answer: 'Ajoute au moins une réponse avant d’envoyer.',
  type_not_allowed: 'Ce type de réponse n’est pas accepté pour cette mission.',
  invalid_media: 'Un fichier joint est invalide. Retire-le et réessaie.',
  not_a_member: 'Ta session a expiré : recharge la page et choisis à nouveau ton nom.',
  not_authenticated: 'Ta session a expiré : recharge la page.',
  mission_not_found: 'Cette mission n’existe plus.',
}

/** Coupure de réseau : on peut réessayer tel quel. */
export const isNetworkError = (message: string) => /failed to fetch|load failed|networkerror|network|Connexion perdue/i.test(message)

function submitErrorMessage(error: unknown): string {
  const message = (error as { message?: string })?.message ?? ''
  const key = Object.keys(SUBMIT_ERRORS).find(k => message.includes(k))
  if (key) return SUBMIT_ERRORS[key]!
  if (/row-level security|unauthorized|403/i.test(message)) {
    return 'Envoi refusé par le serveur : la partie est peut-être terminée.'
  }
  if (/payload too large|413|exceeded the maximum/i.test(message)) return 'Fichier trop volumineux.'
  if (isNetworkError(message)) return 'Connexion perdue pendant l’envoi. Vérifie ton réseau et réessaie.'
  return friendlyError(error, 'L’envoi a échoué. Réessaie.')
}

export function useSubmitAnswer() {
  const supabase = usePlayerSupabase()
  const { supabaseUrl, supabaseKey } = useRuntimeConfig().public

  const progress = ref<SubmitProgress | null>(null)

  async function uploadPhoto(path: string, file: DraftFile) {
    const { error } = await supabase.storage.from(SUBMISSIONS_BUCKET).upload(path, file.blob, {
      contentType: file.mime,
      upsert: false,
    })
    // Déjà là : arrivé juste avant une coupure, à cet emplacement qui n'appartient qu'à lui.
    if (error && !/already exists|duplicate/i.test(error.message)) throw error
  }

  /** Envoi reprenable (TUS) : par morceaux, avec progression, reprise si le réseau coupe. */
  async function uploadVideo(path: string, file: DraftFile, onProgress: (sent: number, total: number) => void, signal?: AbortSignal) {
    const { data } = await supabase.auth.getSession()
    const token = data.session?.access_token
    if (!token) throw new Error('not_authenticated')

    await new Promise<void>((resolve, reject) => {
      const upload = new tus.Upload(file.blob, {
        endpoint: `${supabaseUrl}/storage/v1/upload/resumable`,
        retryDelays: [0, 2000, 5000, 10000, 20000],
        headers: { authorization: `Bearer ${token}`, apikey: supabaseKey, 'x-upsert': 'false' },
        uploadDataDuringCreation: true,
        removeFingerprintOnSuccess: true,
        metadata: {
          bucketName: SUBMISSIONS_BUCKET,
          objectName: path,
          contentType: file.mime,
          cacheControl: '3600',
        },
        // Taille de morceau imposée par Supabase
        chunkSize: 6 * 1024 * 1024,
        onProgress,
        onSuccess: () => resolve(),
        onError: (err) => {
          const status = (err as tus.DetailedError).originalResponse?.getStatus()
          if (status === 409) return resolve()
          reject(new Error(status === 413 ? 'Payload too large' : status === 403 ? '403' : err.message))
        },
      })
      signal?.addEventListener('abort', () => {
        upload.abort(true).catch(() => {})
        reject(new Error('aborted'))
      })
      upload.findPreviousUploads().then((all) => {
        // Seulement un envoi vers ce même emplacement : c'est lui qui sera enregistré ensuite.
        const previous = all.find(u => u.metadata?.objectName === path)
        if (previous) upload.resumeFromPreviousUpload(previous)
        if (!signal?.aborted) upload.start()
      })
    })
  }

  async function uploadFile(input: SubmitInput, file: DraftFile, step: string) {
    const ext = file.kind === 'photo' ? extensionFor(file.mime) : videoExtension(file.mime, file.name)
    const path = file.path ??= `games/${input.gameId}/teams/${input.teamId}/${input.mission.id}/${randomId()}.${ext}`
    if (file.kind === 'video') {
      progress.value = { label: `Envoi de la vidéo${step}…`, percent: 0 }
      await uploadVideo(path, file, (sent, total) => {
        progress.value = { label: `Envoi de la vidéo${step}…`, percent: total ? Math.round((sent / total) * 100) : 0 }
        input.onBytes?.(sent, total)
      }, input.signal)
    }
    else {
      progress.value = { label: `Envoi de la photo${step}…`, percent: null }
      await uploadPhoto(path, file)
    }
    return {
      path,
      kind: file.kind,
      mime: file.mime,
      size_bytes: file.blob.size,
      width: file.width,
      height: file.height,
      duration_s: file.duration,
      file_hash: file.fileHash,
      visual_hash: file.visualHash,
    }
  }

  /** Enregistre des éléments dans la réponse de l'équipe. */
  async function register(input: SubmitInput, media: { path: string }[], withRest: boolean): Promise<SubmitResult> {
    const { data, error } = await supabase.rpc('submit_answer', {
      p_mission_id: input.mission.id,
      p_text: withRest ? input.text.trim() || null : null,
      p_lat: withRest ? input.position?.lat ?? null : null,
      p_lng: withRest ? input.position?.lng ?? null : null,
      p_accuracy: withRest ? input.position?.accuracy ?? null : null,
      p_comment: withRest ? input.comment.trim() || null : null,
      p_media: media,
    })
    if (error) {
      // Fichiers devenus inutiles. Le serveur refuse d'effacer ceux qui sont bien enregistrés.
      if (media.length) await supabase.storage.from(SUBMISSIONS_BUCKET).remove(media.map(m => m.path)).catch(() => {})
      throw error
    }
    return data as SubmitResult
  }

  /**
   * Photos et vidéos seules : enregistrées une par une, pour ne rien perdre de ce qui est
   * déjà parti si le réseau coupe. Avec un texte ou une position, tout part ensemble.
   */
  async function submit(input: SubmitInput): Promise<SubmitResult> {
    const total = input.files.length
    const step = (index: number) => (total > 1 ? ` ${index + 1} / ${total}` : '')
    let sent = 0
    try {
      if (total > 0 && !input.text.trim() && !input.position) {
        let result: SubmitResult | null = null
        for (const [index, file] of [...input.files].entries()) {
          const media = await uploadFile(input, file, step(index))
          result = await register(input, [media], index === 0)
          sent++
          input.onFileSent?.(file.id)
        }
        return result!
      }

      const media: { path: string }[] = []
      for (const [index, file] of input.files.entries()) media.push(await uploadFile(input, file, step(index)))
      progress.value = { label: 'Enregistrement de la réponse…', percent: null }
      return await register(input, media, true)
    }
    catch (e) {
      const partial = sent ? `${sent} fichier${sent > 1 ? 's' : ''} sur ${total} bien envoyé${sent > 1 ? 's' : ''}. ` : ''
      throw new Error(partial + submitErrorMessage(e))
    }
    finally {
      progress.value = null
    }
  }

  /** Retire un envoi pas encore corrigé. */
  async function removeItem(itemId: string) {
    const { data: path, error } = await supabase.rpc('remove_answer_item', { p_item_id: itemId })
    if (error) throw new Error(submitErrorMessage(error))
    if (path) await supabase.storage.from(SUBMISSIONS_BUCKET).remove([path as string])
  }

  return { submit, removeItem, progress }
}
