import type { AnswerType } from '~/types/game'
import type { DraftFile } from '~/composables/useSubmitAnswer'

/** Fichier écarté avant l'envoi, avec de quoi l'expliquer au joueur. */
export interface FileProblem {
  title: string
  text: string
  duplicate?: boolean
}

export const isFileProblem = (r: DraftFile | FileProblem): r is FileProblem => 'title' in r

export const DUPLICATE_PROBLEM = (kind: 'photo' | 'video'): FileProblem => ({
  title: kind === 'video' ? 'Vidéo déjà envoyée' : 'Photo déjà envoyée',
  text: 'Ton équipe l’a déjà ajoutée à cette mission.',
  duplicate: true,
})

/** Vérifie un fichier choisi, le compresse si c'est une photo, et calcule ses empreintes. */
export async function prepareAnswerFile(file: File, types: AnswerType[], known: string[]): Promise<DraftFile | FileProblem> {
  const isVideo = file.type.startsWith('video/')
  const imageMime = photoMime(file)
  const fileHash = await fileFingerprint(file)
  if (fileHash && known.includes(fileHash)) return DUPLICATE_PROBLEM(isVideo ? 'video' : 'photo')

  if (imageMime && types.includes('photo')) {
    try {
      const { blob, width, height, visualHash } = await withTimeout(
        compressImage(file, { maxSize: MEDIA_LIMITS.photoMaxSize, quality: MEDIA_LIMITS.photoQuality, fingerprint: true }),
        MEDIA_LIMITS.photoTimeoutMs,
      )
      return {
        id: randomId(), kind: 'photo', blob, mime: blob.type || 'image/jpeg', name: file.name,
        previewUrl: URL.createObjectURL(blob), width, height, duration: null, fileHash, visualHash,
      }
    }
    catch {
      // Compression impossible (mémoire, délai…) : l'original part tel quel si l'organisateur pourra le lire.
      if (!['image/jpeg', 'image/png', 'image/webp'].includes(imageMime)) {
        return { title: 'Photo illisible', text: 'Ce format de photo n’est pas pris en charge. Essaie avec une autre, ou prends-la directement depuis cette page.' }
      }
      if (file.size > MEDIA_LIMITS.maxOriginalPhotoBytes) {
        return { title: 'Photo trop lourde', text: `Elle pèse ${formatBytes(file.size)}, c’est trop pour ce téléphone. Essaie avec une autre.` }
      }
      return {
        id: randomId(), kind: 'photo', blob: file, mime: imageMime, name: file.name,
        previewUrl: URL.createObjectURL(file), width: null, height: null, duration: null, fileHash, visualHash: null,
      }
    }
  }

  if (isVideo && types.includes('video')) {
    const meta = await readVideoMetadata(file)
    if (meta.duration !== null && meta.duration > MEDIA_LIMITS.maxVideoSeconds + 1) {
      return {
        title: 'Vidéo trop longue',
        text: `Elle dure ${Math.round(meta.duration)} secondes, le maximum est de ${MEDIA_LIMITS.maxVideoSeconds}. Raccourcis-la dans ta galerie ou filmes-en une autre.`,
      }
    }
    if (file.size > MEDIA_LIMITS.maxVideoBytes) {
      return {
        title: 'Vidéo trop lourde',
        text: `Elle pèse ${formatBytes(file.size)}, le maximum est de ${formatBytes(MEDIA_LIMITS.maxVideoBytes)}. Filme un passage plus court.`,
      }
    }
    return {
      id: randomId(), kind: 'video', blob: file, mime: file.type || 'video/mp4', name: file.name,
      previewUrl: URL.createObjectURL(file), width: meta.width, height: meta.height, duration: meta.duration, fileHash, visualHash: null,
    }
  }

  return { title: 'Fichier non accepté', text: `Cette mission attend ${types.includes('photo') ? types.includes('video') ? 'une photo ou une vidéo' : 'une photo' : 'une vidéo'}.` }
}
