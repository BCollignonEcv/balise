import type { AnswerItem } from '~/types/database'

/* ---- Copie exacte ---- */

const SAMPLE_BYTES = 1024 * 1024

/** Hachage simple (cyrb53) : crypto.subtle n'existe pas hors HTTPS, et aucun secret n'est en jeu. */
function hashBytes(bytes: Uint8Array, seed: number): string {
  let a = 0xdeadbeef ^ seed
  let b = 0x41c6ce57 ^ seed
  for (const byte of bytes) {
    a = Math.imul(a ^ byte, 2654435761)
    b = Math.imul(b ^ byte, 1597334677)
  }
  a = Math.imul(a ^ (a >>> 16), 2246822507) ^ Math.imul(b ^ (b >>> 13), 3266489909)
  b = Math.imul(b ^ (b >>> 16), 2246822507) ^ Math.imul(a ^ (a >>> 13), 3266489909)
  return (b >>> 0).toString(16).padStart(8, '0') + (a >>> 0).toString(16).padStart(8, '0')
}

/** Empreinte du fichier d'origine : poids, début, milieu et fin (une vidéo entière serait trop lourde à lire). */
export async function fileFingerprint(file: Blob): Promise<string | null> {
  try {
    const parts = file.size <= 3 * SAMPLE_BYTES
      ? [file]
      : [0, Math.floor((file.size - SAMPLE_BYTES) / 2), file.size - SAMPLE_BYTES].map(at => file.slice(at, at + SAMPLE_BYTES))
    const hashes: string[] = []
    for (const part of parts) {
      hashes.push(hashBytes(new Uint8Array(await new Response(part).arrayBuffer()), hashes.length))
    }
    return `${file.size.toString(16)}-${hashes.join('')}`
  }
  catch {
    return null // illisible : l'envoi reste possible, sans contrôle
  }
}

/* ---- Ressemblance ---- */

const CELLS = 9
/** Écart de luminosité (sur 255) en dessous duquel deux cases voisines sont jugées égales. */
const FLAT = 2

/**
 * Empreinte visuelle : la photo est réduite à 9 × 9 cases grises, et chaque bit dit si une case
 * est plus claire que sa voisine (72 à l'horizontale, 72 à la verticale). Elle résiste à la
 * compression, à la taille, à la lumière et à un léger décalage.
 */
export function visualFingerprint(source: CanvasImageSource): string | null {
  // Réduction en deux temps : d'un seul coup, le navigateur ne lirait que quelques pixels.
  const canvases = [288, CELLS * 8].map((size) => {
    const canvas = document.createElement('canvas')
    canvas.width = size
    canvas.height = size
    return canvas
  })
  try {
    let from = source
    for (const canvas of canvases) {
      const ctx = canvas.getContext('2d', { willReadFrequently: true })!
      ctx.imageSmoothingQuality = 'high'
      ctx.drawImage(from, 0, 0, canvas.width, canvas.height)
      from = canvas
    }
    const size = CELLS * 8
    const { data } = canvases[1]!.getContext('2d')!.getImageData(0, 0, size, size)
    const cells = new Array<number>(CELLS * CELLS).fill(0)
    for (let y = 0; y < size; y++) {
      for (let x = 0; x < size; x++) {
        const p = (y * size + x) * 4
        const light = data[p]! * 0.299 + data[p + 1]! * 0.587 + data[p + 2]! * 0.114
        cells[(y >> 3) * CELLS + (x >> 3)]! += light / 64
      }
    }
    const bits: boolean[] = []
    for (let y = 0; y < CELLS; y++) {
      for (let x = 0; x < CELLS - 1; x++) {
        bits.push(cells[y * CELLS + x]! > cells[y * CELLS + x + 1]! + FLAT)
        bits.push(cells[x * CELLS + y]! > cells[(x + 1) * CELLS + y]! + FLAT)
      }
    }
    let hex = ''
    for (let i = 0; i < bits.length; i += 4) {
      hex += ((bits[i] ? 8 : 0) + (bits[i + 1] ? 4 : 0) + (bits[i + 2] ? 2 : 0) + (bits[i + 3] ? 1 : 0)).toString(16)
    }
    return hex
  }
  catch {
    return null
  }
  finally {
    // Safari ne rend la mémoire d'un canvas que tardivement, sauf si on le vide.
    for (const canvas of canvases) canvas.width = canvas.height = 0
  }
}

const bitCount = (n: number) => [0, 1, 1, 2, 1, 2, 2, 3, 1, 2, 2, 3, 2, 3, 3, 4][n]!

/** 0 = même image, 1 = rien en commun. Une photo presque unie (nuit noire) ne ressemble à rien. */
export function visualDistance(a: string, b: string): number {
  let different = 0
  let any = 0
  for (let i = 0; i < a.length; i++) {
    const x = Number.parseInt(a[i]!, 16)
    const y = Number.parseInt(b[i]!, 16)
    different += bitCount(x ^ y)
    any += bitCount(x | y)
  }
  return any < 12 ? 1 : different / any
}

/** En dessous, deux photos sont signalées comme doublons possibles. */
export const DUPLICATE_DISTANCE = 0.4

function looksAlike(a: AnswerItem, b: AnswerItem): boolean {
  const [x, y] = [a.media?.visual_hash, b.media?.visual_hash]
  return !!x && !!y
    && !a.not_duplicate_of?.includes(b.id) && !b.not_duplicate_of?.includes(a.id)
    && visualDistance(x, y) <= DUPLICATE_DISTANCE
}

/** Photos de la réponse qui ressemblent à celle-ci, sans les refusées. */
export function lookalikes(item: AnswerItem, items: AnswerItem[]): AnswerItem[] {
  return items.filter(i => i.id !== item.id && i.status !== 'refused' && looksAlike(item, i))
}

/**
 * Doublons possibles, par groupes. Une photo refusée n'est plus signalée, ni sa jumelle ; la mention
 * revient si le refus est annulé. Un groupe dont tout est validé a déjà été tranché.
 */
export function duplicateGroups(items: AnswerItem[]): AnswerItem[][] {
  const left = items.filter(i => i.status !== 'refused' && i.media?.visual_hash)
  const groups: AnswerItem[][] = []
  while (left.length) {
    const group = [left.shift()!]
    for (const item of group) {
      for (let i = left.length - 1; i >= 0; i--) {
        if (looksAlike(item, left[i]!)) group.push(...left.splice(i, 1))
      }
    }
    if (group.length > 1 && group.some(i => i.status === 'pending')) groups.push(items.filter(i => group.includes(i)))
  }
  return groups
}
