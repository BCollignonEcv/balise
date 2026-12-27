/** Limites des médias envoyés par les équipes. */
export const MEDIA_LIMITS = {
  maxFiles: 6,
  /** Vidéo : 50 Mo (limite par fichier du plan gratuit Supabase). */
  maxVideoBytes: 50 * 1024 * 1024,
  maxVideoSeconds: 60,
  /** Photos : redimensionnées côté navigateur avant l'envoi. */
  photoMaxSize: 1920,
  photoQuality: 0.8,
  /** Au-delà, on renonce à compresser la photo. */
  photoTimeoutMs: 30_000,
  /** Photo impossible à compresser : envoyée telle quelle jusqu'à ce poids. */
  maxOriginalPhotoBytes: 15 * 1024 * 1024,
}

/** Type d'une photo, déduit du nom quand le navigateur ne le donne pas. Null si ce n'en est pas une. */
export function photoMime(file: File): string | null {
  if (file.type) return file.type.startsWith('image/') ? file.type : null
  const ext = file.name.split('.').pop()?.toLowerCase() ?? ''
  return ({ jpg: 'image/jpeg', jpeg: 'image/jpeg', png: 'image/png', webp: 'image/webp', heic: 'image/heic', heif: 'image/heif' } as Record<string, string>)[ext] ?? null
}

/** Rejette si la promesse n'aboutit pas à temps. */
export function withTimeout<T>(promise: Promise<T>, ms: number): Promise<T> {
  let timer: ReturnType<typeof setTimeout>
  const timeout = new Promise<never>((_, reject) => {
    timer = setTimeout(() => reject(new Error('timeout')), ms)
  })
  return Promise.race([promise, timeout]).finally(() => clearTimeout(timer))
}

export const SUBMISSIONS_BUCKET = 'submissions'

export function formatBytes(bytes: number): string {
  if (bytes < 1024 * 1024) return `${Math.max(1, Math.round(bytes / 1024))} Ko`
  return `${(bytes / (1024 * 1024)).toFixed(1).replace('.', ',')} Mo`
}

export interface VideoMetadata {
  duration: number | null
  width: number | null
  height: number | null
}

/** Durée et dimensions d'une vidéo, lues dans le navigateur (null si illisible). */
export function readVideoMetadata(file: File): Promise<VideoMetadata> {
  return new Promise((resolve) => {
    const url = URL.createObjectURL(file)
    const video = document.createElement('video')
    video.preload = 'metadata'
    video.muted = true
    video.playsInline = true

    const done = (meta: VideoMetadata) => {
      clearTimeout(timeout)
      URL.revokeObjectURL(url)
      video.removeAttribute('src')
      resolve(meta)
    }
    // Certains formats ne livrent jamais leurs métadonnées : on n'attend pas indéfiniment.
    const timeout = setTimeout(() => done({ duration: null, width: null, height: null }), 8000)

    video.onloadedmetadata = () => done({
      duration: Number.isFinite(video.duration) ? video.duration : null,
      width: video.videoWidth || null,
      height: video.videoHeight || null,
    })
    video.onerror = () => done({ duration: null, width: null, height: null })
    video.src = url
  })
}

export function videoExtension(mime: string, fileName: string): string {
  const known: Record<string, string> = {
    'video/mp4': 'mp4',
    'video/quicktime': 'mov',
    'video/webm': 'webm',
    'video/3gpp': '3gp',
  }
  return known[mime] ?? fileName.split('.').pop()?.toLowerCase() ?? 'mp4'
}
