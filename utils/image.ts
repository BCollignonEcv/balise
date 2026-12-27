export interface CompressOptions {
  /** Côté le plus long, en pixels. */
  maxSize?: number
  /** Qualité JPEG/WebP entre 0 et 1. */
  quality?: number
  type?: 'image/jpeg' | 'image/webp'
  /** Calcule aussi l'empreinte visuelle, pour repérer les photos ressemblantes. */
  fingerprint?: boolean
}

export interface CompressedImage {
  blob: Blob
  width: number
  height: number
  visualHash: string | null
}

interface DecodedImage {
  source: ImageBitmap | HTMLImageElement
  width: number
  height: number
  release: () => void
}

/**
 * <img> d'abord : le navigateur peut décoder une grande photo directement à taille réduite
 * au moment du dessin, là où createImageBitmap garde tous les pixels en mémoire (près de
 * 200 Mo pour 48 mégapixels, de quoi faire recharger la page sur un iPhone).
 */
async function decode(file: Blob): Promise<DecodedImage> {
  const url = URL.createObjectURL(file)
  const img = new Image()
  const release = () => {
    URL.revokeObjectURL(url)
    img.removeAttribute('src')
  }
  try {
    await new Promise<void>((resolve, reject) => {
      img.onload = () => resolve()
      img.onerror = () => reject(new Error('Image illisible.'))
      img.src = url
    })
    if (img.naturalWidth && img.naturalHeight) {
      return { source: img, width: img.naturalWidth, height: img.naturalHeight, release }
    }
  }
  catch {
    // on tente createImageBitmap
  }
  release()
  // imageOrientation : respecte l'orientation EXIF des photos de téléphone
  const bitmap = await createImageBitmap(file, { imageOrientation: 'from-image' })
  return { source: bitmap, width: bitmap.width, height: bitmap.height, release: () => bitmap.close() }
}

/**
 * Redimensionne et recompresse une image dans le navigateur.
 * Les GIF et SVG sont renvoyés tels quels (animation / vectoriel).
 */
export async function compressImage(file: File, options: CompressOptions = {}): Promise<CompressedImage | { blob: File; width: null; height: null; visualHash: null }> {
  const { maxSize = 1600, quality = 0.82, type = 'image/jpeg' } = options
  if (file.type === 'image/gif' || file.type === 'image/svg+xml') {
    return { blob: file, width: null, height: null, visualHash: null }
  }

  const image = await decode(file)
  const canvas = document.createElement('canvas')
  try {
    const scale = Math.min(1, maxSize / Math.max(image.width, image.height))
    const width = Math.max(1, Math.round(image.width * scale))
    const height = Math.max(1, Math.round(image.height * scale))
    canvas.width = width
    canvas.height = height
    const ctx = canvas.getContext('2d')
    if (!ctx) throw new Error('Compression d’image impossible sur cet appareil.')
    ctx.drawImage(image.source, 0, 0, width, height)

    const blob = await new Promise<Blob | null>(resolve => canvas.toBlob(resolve, type, quality))
    if (!blob) throw new Error('Compression d’image impossible sur cet appareil.')
    return { blob, width, height, visualHash: options.fingerprint ? visualFingerprint(canvas) : null }
  }
  finally {
    image.release()
    // Safari ne rend la mémoire d'un canvas que tardivement, sauf si on le vide.
    canvas.width = 0
    canvas.height = 0
  }
}

export function extensionFor(mime: string): string {
  return ({ 'image/jpeg': 'jpg', 'image/webp': 'webp', 'image/png': 'png', 'image/gif': 'gif', 'image/svg+xml': 'svg' } as Record<string, string>)[mime] ?? 'bin'
}
