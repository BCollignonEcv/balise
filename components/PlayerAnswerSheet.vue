<script setup lang="ts">
import { Camera, ChevronRight, MapPin, X } from '@lucide/vue'
import type { Mission } from '~/types/database'
import type { DraftFile, DraftPosition, SubmitResult } from '~/composables/useSubmitAnswer'

/**
 * Réponse par texte, par position, ou à plusieurs types (préparés ici puis envoyés ensemble).
 * Les photos et vidéos seules partent directement depuis la page (voir useAnswerQueue).
 * Ce qui est préparé reste en place quand on ferme la feuille.
 */
const props = defineProps<{
  open: boolean
  mission: Mission
  gameId: string
  teamId: string
  /** L'envoi n'est plus possible (ex. : un coéquipier vient de répondre) : pourquoi. */
  blocked: string | null
  filesLeft: number
  sentHashes: string[]
  /** Essais restants pour une réponse vérifiée automatiquement ; null = illimités. */
  attempts: number | null
  /** Toutes les réponses demandées : la feuille ne s'occupe que de celle-ci. */
  only?: 'text' | 'gps' | null
}>()

const emit = defineEmits<{ close: []; submitted: [result: SubmitResult] }>()

const TEXT_MAX = 1000

const { submit, progress } = useSubmitAnswer()

const types = computed(() => (props.only ? [props.only] : props.mission.answer_types))
const isNumber = computed(() => props.mission.answer_format === 'number')
const hasText = computed(() => types.value.includes('text'))
const hasGps = computed(() => types.value.includes('gps'))
const hasFiles = computed(() => types.value.some(t => t === 'photo' || t === 'video'))
const several = computed(() => Number(hasText.value) + Number(hasGps.value) + Number(hasFiles.value) > 1)
const auto = computed(() => props.mission.validation_mode === 'auto')
const accept = computed(() => [types.value.includes('photo') && 'image/*', types.value.includes('video') && 'video/*'].filter(Boolean).join(','))

const title = computed(() => (several.value ? 'Répondre' : hasGps.value ? 'Ta position' : 'Ta réponse'))
const hint = computed(() => {
  if (several.value) return 'Une seule réponse suffit, à toi de choisir. Tu peux aussi en joindre plusieurs.'
  if (hasGps.value) return 'Elle est envoyée une seule fois, à l’organisateur.'
  if (isNumber.value) return 'Un nombre, en chiffres.'
  return auto.value ? 'Majuscules et accents ne comptent pas.' : 'Un seul texte pour toute l’équipe.'
})

const sending = ref(false)
const error = ref<string | null>(null)

/* ---- Photos et vidéos (avec un autre type) ---- */
const files = ref<DraftFile[]>([])
const preparing = ref(false)
const excess = computed(() => Math.max(0, files.value.length - props.filesLeft))

async function pickFiles(picked: File[]) {
  error.value = null
  preparing.value = true
  try {
    for (const source of picked) {
      const known = [...props.sentHashes, ...files.value.flatMap(f => f.fileHash ?? [])]
      const result = await prepareAnswerFile(source, types.value, known)
      if (isFileProblem(result)) error.value = `${result.title}. ${result.text}`
      else files.value.push(result)
    }
  }
  finally {
    preparing.value = false
  }
}

function removeFile(id: string) {
  const file = files.value.find(f => f.id === id)
  if (file) URL.revokeObjectURL(file.previewUrl)
  files.value = files.value.filter(f => f.id !== id)
}
onBeforeUnmount(() => files.value.forEach(f => URL.revokeObjectURL(f.previewUrl)))

/* ---- Texte ---- */
const text = ref('')
watch(text, () => (error.value = null))

/* ---- Position ----
 * Le premier relevé d'un téléphone est souvent approximatif : on écoute le GPS jusqu'à
 * GPS_MAX_MS, en gardant le meilleur relevé, et on s'arrête dès qu'il atteint GPS_GOOD_M.
 */
const GPS_MAX_MS = 15000
const GPS_GOOD_M = 20

const position = ref<DraftPosition | null>(null)
const locating = ref(false)
const denied = ref(false)
const locateError = ref<string | null>(null)
let watchId: number | null = null
let watchTimer: ReturnType<typeof setTimeout> | undefined

function stopLocating() {
  if (watchId !== null) navigator.geolocation.clearWatch(watchId)
  watchId = null
  clearTimeout(watchTimer)
  locating.value = false
}

function locate() {
  stopLocating()
  error.value = null
  locateError.value = null
  denied.value = false
  position.value = null
  if (!('geolocation' in navigator) || !window.isSecureContext) {
    locateError.value = 'La localisation nécessite une connexion sécurisée (https).'
    return
  }
  locating.value = true
  watchId = navigator.geolocation.watchPosition(
    (pos) => {
      if (!position.value || pos.coords.accuracy < position.value.accuracy) {
        position.value = { lat: pos.coords.latitude, lng: pos.coords.longitude, accuracy: pos.coords.accuracy }
      }
      if (position.value.accuracy <= GPS_GOOD_M) stopLocating()
    },
    (err) => {
      // Une erreur après un premier relevé n'empêche pas d'utiliser le meilleur obtenu.
      if (!position.value) {
        denied.value = err.code === err.PERMISSION_DENIED
        locateError.value = denied.value
          ? 'Autorise la position pour ce site dans les réglages de ton téléphone, puis réessaie.'
          : 'Position introuvable pour le moment. Mets-toi à découvert, puis réessaie.'
      }
      stopLocating()
    },
    { enableHighAccuracy: true, maximumAge: 0, timeout: GPS_MAX_MS },
  )
  watchTimer = setTimeout(() => {
    if (!position.value) locateError.value = 'Position introuvable pour le moment. Mets-toi à découvert, puis réessaie.'
    stopLocating()
  }, GPS_MAX_MS)
}
onBeforeUnmount(stopLocating)

// La position n'est demandée qu'à l'ouverture de la feuille, jamais avant.
watch(() => props.open, (open) => {
  error.value = null
  if (open && hasGps.value && !several.value && !position.value) locate()
  if (!open) stopLocating()
})

const gpsTitle = computed(() => {
  if (locateError.value) return denied.value ? 'Localisation bloquée' : 'Position introuvable'
  return position.value ? 'Position trouvée' : 'Recherche en cours'
})
const gpsDetail = computed(() => {
  if (locateError.value) return locateError.value
  if (!position.value) return 'Quelques secondes'
  return `Précise à ${Math.round(position.value.accuracy)} m${locating.value ? ', on affine…' : ''}`
})

/* ---- Envoi ---- */
const hasAnswer = computed(() => files.value.length > 0 || (hasText.value && !!text.value.trim()) || !!position.value)

async function send() {
  if (sending.value || preparing.value || props.blocked || excess.value) return
  if (!hasAnswer.value) {
    error.value = several.value ? 'Ajoute au moins une réponse.' : 'Écris ta réponse.'
    return
  }
  if (isNumber.value && hasText.value && text.value.trim() && !/\d/.test(text.value)) {
    error.value = 'Écris un nombre, en chiffres.'
    return
  }
  stopLocating()
  sending.value = true
  error.value = null
  try {
    const result = await submit({
      mission: props.mission,
      gameId: props.gameId,
      teamId: props.teamId,
      text: hasText.value ? text.value : '',
      position: position.value,
      comment: '',
      files: [...files.value],
      onFileSent: removeFile,
    })
    emit('submitted', result)
    if (result.status === 'refused') {
      // On garde le texte pour le corriger ; une position est à reprendre.
      files.value.forEach(f => removeFile(f.id))
      position.value = null
      error.value = [
        result.wrong_text && 'Ce n’est pas ça.',
        result.too_far && 'Ce n’est pas le bon endroit.',
        props.attempts === null ? 'Tu peux réessayer.' : attemptsMessage(props.attempts - 1),
      ].filter(Boolean).join(' ')
      return
    }
    text.value = ''
    position.value = null
    files.value.forEach(f => removeFile(f.id))
    emit('close')
  }
  catch (e) {
    error.value = (e as Error).message
  }
  finally {
    sending.value = false
  }
}

const attemptsMessage = (left: number) =>
  left > 0 ? `Il te reste ${left} essai${left > 1 ? 's' : ''}.` : 'C’était le dernier essai.'
</script>

<template>
  <PlayerDialog :open="open" :label="title" :hint="hint" @close="emit('close')">
    <form class="sheet" @submit.prevent="send">
      <!-- Photo ou vidéo, avec un autre type -->
      <template v-if="several && hasFiles">
        <PlayerFilePicker
          v-if="files.length < filesLeft" :accept="accept" variant="row" :multiple="filesLeft > 1"
          :disabled="sending || preparing" @pick="pickFiles"
        >
          <span class="sheet__icon"><Camera :size="22" aria-hidden="true" /></span>
          <span class="sheet__way">
            <strong>{{ expectedAnswer(types.filter(t => t === 'photo' || t === 'video'), 1).replace('1 photo', 'Une photo') }}</strong>
            <span class="muted">{{ preparing ? 'Préparation…' : 'Prise sur place ou dans la galerie' }}</span>
          </span>
          <ChevronRight :size="20" aria-hidden="true" />
        </PlayerFilePicker>
        <ul v-if="files.length" class="thumbs">
          <li v-for="f in files" :key="f.id" class="thumb">
            <img v-if="f.kind === 'photo'" :src="f.previewUrl" alt="">
            <video v-else :src="f.previewUrl" muted playsinline preload="metadata" />
            <button type="button" class="thumb__remove" :aria-label="`Retirer ${f.name}`" :disabled="sending" @click="removeFile(f.id)">
              <X :size="16" aria-hidden="true" />
            </button>
          </li>
        </ul>
        <p v-if="excess" class="field__error" role="alert">
          Trop de fichiers : retires-en {{ excess }} pour pouvoir envoyer.
        </p>
      </template>

      <!-- Texte -->
      <div v-if="hasText" class="field">
        <label :class="several ? 'field__label' : 'visually-hidden'" for="answer-text">{{ several ? (isNumber ? 'Un nombre' : 'Un texte') : 'Ta réponse' }}</label>
        <input
          v-if="isNumber" id="answer-text" v-model="text" class="input" :class="{ 'input--number': !several, 'input--wrong': error && !several }"
          inputmode="decimal" autocomplete="off" enterkeyhint="send" maxlength="60" placeholder="0" :disabled="sending" :autofocus="!several"
        >
        <textarea
          v-else
          id="answer-text" v-model="text" class="input" :class="{ 'input--wrong': error && !several }"
          :rows="auto || several ? 2 : 5" :maxlength="TEXT_MAX" :disabled="sending" :autofocus="!several"
        />
        <p v-if="!isNumber && text.length > TEXT_MAX * 0.6" class="count">{{ text.length }} / {{ TEXT_MAX }}</p>
      </div>

      <!-- Position -->
      <template v-if="hasGps">
        <div v-if="!several && !locateError" class="radar" aria-hidden="true">
          <span class="radar__ring radar__ring--3" /><span class="radar__ring radar__ring--2" /><span class="radar__ring" />
          <span class="radar__pin" :class="{ 'is-searching': locating }"><MapPin :size="24" /></span>
        </div>
        <div v-if="!several || locating || position || locateError" class="gps" role="status">
          <div>
            <p class="gps__title">{{ gpsTitle }}</p>
            <p class="muted">{{ gpsDetail }}</p>
          </div>
          <AppButton v-if="position && !locating" variant="outline" :disabled="sending" @click="locate">Actualiser</AppButton>
        </div>
        <button v-else type="button" class="way press" @click="locate">
          <span class="sheet__icon"><MapPin :size="22" aria-hidden="true" /></span>
          <span class="sheet__way"><strong>Ta position</strong><span class="muted">À prendre sur place</span></span>
          <ChevronRight :size="20" aria-hidden="true" />
        </button>
        <p v-if="position && !locating && position.accuracy > 50" class="muted">
          Précision faible : si possible, mets-toi à découvert puis actualise. Sinon, l’organisateur vérifiera lui-même.
        </p>
      </template>

      <div v-if="progress && files.length" role="status">
        <p class="muted">{{ progress.label }}</p>
        <div class="gauge"><span class="gauge__done" :style="{ width: `${progress.percent ?? 40}%` }" /></div>
      </div>

      <p v-if="error" :key="error" class="field__error shake" role="alert">{{ error }}</p>
      <p v-if="blocked && !sending" class="note" role="alert">{{ blocked }}</p>

      <AppButton v-if="hasGps && !several && locateError" size="lg" block @click="locate">Réessayer</AppButton>
      <AppButton
        v-else type="submit" size="lg" block :loading="sending"
        :disabled="!!blocked || preparing || !!excess || (hasGps && !several && !position)"
      >
        {{ sending ? 'Envoi…' : hasGps && !several ? 'Envoyer ma position' : auto && !several ? 'Valider' : 'Envoyer' }}
      </AppButton>
    </form>
  </PlayerDialog>
</template>

<style scoped>
.sheet {
  display: flex;
  flex-direction: column;
  gap: 14px;
}

.way {
  display: flex;
  align-items: center;
  gap: 16px;
  min-height: 70px;
  padding: 12px 16px;
  border: 0;
  border-radius: var(--card-radius);
  background: var(--color-surface);
  box-shadow: var(--card-shadow);
  text-align: left;
}

.sheet__icon {
  display: grid;
  flex: none;
  place-items: center;
  width: 46px;
  height: 46px;
  border-radius: 14px;
  background: var(--color-bg);
}

.sheet__way {
  display: flex;
  flex: 1;
  flex-direction: column;
}

.sheet__way strong {
  font-size: 1.125rem;
  font-weight: 600;
}

.input--number.input--number {
  min-height: 76px;
  border-width: 2px;
  font-size: 2.375rem;
  font-weight: 700;
  letter-spacing: -.02em;
  text-align: center;
}

.count {
  color: var(--color-text-muted);
  text-align: right;
}

textarea.input {
  min-height: 0;
  line-height: 1.45;
  resize: none;
}

.thumbs {
  display: grid;
  grid-template-columns: repeat(4, 1fr);
  gap: 8px;
  margin: 0;
  padding: 0;
  list-style: none;
}

.thumb {
  position: relative;
  aspect-ratio: 1;
}

.thumb img,
.thumb video {
  width: 100%;
  height: 100%;
  object-fit: cover;
}

.thumb__remove {
  position: absolute;
  top: 4px;
  right: 4px;
  display: grid;
  place-items: center;
  width: 32px;
  height: 32px;
  padding: 0;
  border: 0;
  border-radius: 50%;
  background: var(--color-text);
  color: var(--color-bg);
}

.radar {
  position: relative;
  height: 170px;
  overflow: hidden;
  border-radius: 20px;
  background: var(--well);
  box-shadow: inset 0 1px 2px rgba(40, 36, 30, .12);
}

.radar__ring,
.radar__pin {
  position: absolute;
  top: 50%;
  left: 50%;
  border-radius: 50%;
  transform: translate(-50%, -50%);
}

.radar__ring {
  width: 110px;
  height: 110px;
  background: color-mix(in srgb, var(--color-surface) 75%, transparent);
}

.radar__ring--2,
.radar__ring--3 {
  width: 200px;
  height: 200px;
  border: 1px solid color-mix(in srgb, var(--color-text) 22%, var(--color-bg));
  background: none;
}

.radar__ring--3 {
  width: 290px;
  height: 290px;
}

.radar__pin {
  display: grid;
  place-items: center;
  width: 52px;
  height: 52px;
  background: var(--color-text);
  color: var(--color-bg);
}

.radar__pin.is-searching {
  animation: search 1.2s infinite;
}

@keyframes search {
  50% { opacity: .35; }
}

.gps {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
}

.gps .btn.btn.btn {
  flex: none;
  min-height: 46px;
}

.gps__title {
  font-size: 1.1875rem;
  font-weight: 700;
}
</style>
