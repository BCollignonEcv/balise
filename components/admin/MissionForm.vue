<script setup lang="ts">
import { AlignLeft, Camera, Crosshair, ImagePlus, MapPin, Save, Trash2, Video } from '@lucide/vue'
import { ANSWER_TYPE_LABELS, sortAnswerTypes, type AnswerType } from '~/types/game'
import type { GameSession, Mission, MissionSecret, ValidationMode } from '~/types/database'
import type { MissionFormValues, MissionImageChange } from '~/composables/useMissionAdmin'

const props = defineProps<{
  mission?: Mission | null
  secret?: MissionSecret | null
  /** Sessions de la partie, uniquement en partie splitée (sinon le champ est masqué). */
  sessions?: GameSession[]
  /** Session présélectionnée pour une nouvelle mission. */
  defaultSessionId?: string | null
  submitLabel: string
  saving?: boolean
  error?: string | null
}>()

const emit = defineEmits<{ submit: [values: MissionFormValues, image: MissionImageChange] }>()

// L'aperçu garde le thème des joueurs, au milieu du style du back-office.
const { game } = useAdminGame()
const { style: themeStyle } = useGameTheme(() => game.value?.theme)

const m = props.mission
const s = props.secret

const form = reactive({
  sessionId: (m ? m.session_id : props.defaultSessionId) ?? '',
  isKey: m?.is_key ?? false,
  title: m?.title ?? '',
  description: m?.description ?? '',
  notes: m?.notes ?? '',
  basePoints: m?.base_points ?? 50,
  answerTypes: [...(m?.answer_types ?? ['photo'])] as AnswerType[],
  answerRule: m?.answer_rule ?? 'any',
  answerFormat: m?.answer_format ?? 'text',
  validationMode: (m?.validation_mode ?? 'manual') as ValidationMode,
  repeatable: (m?.max_validations ?? 1) > 1,
  maxValidations: Math.max(2, m?.max_validations ?? 5),
  /** Vide : nombre automatique. */
  maxFiles: (m?.max_files ?? '') as number | '',
  hasBonus: !!m?.bonus_label,
  bonusLabel: m?.bonus_label ?? '',
  bonusPoints: m?.bonus_points ?? 10,
  bonusMax: m?.bonus_max ?? 1,
  expectedAnswer: s?.expected_answer ?? '',
  /** Une par ligne. */
  acceptedAnswers: (s?.accepted_answers ?? []).join('\n'),
  tolerance: (s?.tolerance ?? '') as number | '',
  limitAttempts: m?.max_attempts != null,
  maxAttempts: m?.max_attempts ?? 3,
  coordinates: s?.target_lat != null && s?.target_lng != null ? `${s.target_lat}, ${s.target_lng}` : '',
  radius: s?.radius_m ?? 50,
})

// Déplacée depuis le menu pendant qu'on la rédige : la session choisie suit.
const { state: menu } = useAdminGame()
const placed = computed(() => menu.value.missions.find(x => x.id === m?.id))
watch(() => placed.value?.session_id, (now, before) => {
  if (!placed.value || before === undefined) return
  form.sessionId = now ?? ''
  form.isKey = placed.value.is_key
})

/* ---- Image ---- */
const imageFile = ref<File | null>(null)
const removeImage = ref(false)
const localPreview = ref<string | null>(null)
const imageInput = ref<HTMLInputElement | null>(null)

const imagePreview = computed(() => localPreview.value ?? (removeImage.value ? null : assetUrl(m?.image_path)))

function onImagePicked(event: Event) {
  const file = (event.target as HTMLInputElement).files?.[0]
  if (!file) return
  if (localPreview.value) URL.revokeObjectURL(localPreview.value)
  imageFile.value = file
  removeImage.value = false
  localPreview.value = URL.createObjectURL(file)
}

function clearImage() {
  if (localPreview.value) URL.revokeObjectURL(localPreview.value)
  localPreview.value = null
  imageFile.value = null
  removeImage.value = true
  if (imageInput.value) imageInput.value.value = ''
}

onBeforeUnmount(() => {
  if (localPreview.value) URL.revokeObjectURL(localPreview.value)
})

/* ---- Types et validation ---- */
const answerTypes: { value: AnswerType; icon: typeof Camera }[] = [
  { value: 'photo', icon: Camera },
  { value: 'video', icon: Video },
  { value: 'text', icon: AlignLeft },
  { value: 'gps', icon: MapPin },
]

const acceptsFiles = computed(() => form.answerTypes.some(t => t === 'photo' || t === 'video'))
const hasType = (t: AnswerType) => form.answerTypes.includes(t)

const typesHint = computed(() => {
  const labels = sortAnswerTypes(form.answerTypes).map(t => ANSWER_TYPE_LABELS[t].toLowerCase())
  if (labels.length < 2) return 'Coche plusieurs types pour laisser le choix à l’équipe.'
  return null
})

const typeNames = (link: string) => sortAnswerTypes(form.answerTypes).map(t => TYPE_NAMES[t]).join(link)
const TYPE_NAMES: Record<AnswerType, string> = { photo: 'une photo', video: 'une vidéo', text: 'un texte', gps: 'une position' }

const validationHint = computed(() => {
  if (form.validationMode === 'manual') return ['La réponse reste en attente jusqu’à ta décision.']
  const hints: string[] = []
  if (hasType('text')) hints.push((form.sessionId && form.isKey) || (form.answerRule === 'all' && form.answerTypes.length > 1)
    ? 'Texte : validé s’il est juste, sans tenir compte des majuscules, accents, tirets et articles. Sinon refusé.'
    : 'Texte : validé s’il est juste, sans tenir compte des majuscules, accents, tirets et articles. Presque juste (une ou deux lettres d’écart), ou faux mais envoyé avec une photo : tu décides. Sinon refusé.')
  if (hasType('gps')) hints.push('Position : validée si elle est dans le rayon défini, sinon refusée.')
  if (hasType('photo') || hasType('video')) {
    hints.push(hints.length
      ? 'Une réponse ne contenant que des photos ou vidéos est validée dès l’envoi.'
      : 'La réponse est validée dès l’envoi.')
  }
  return hints
})

const needsExpectedText = computed(() => form.validationMode === 'auto' && hasType('text'))
/** La réponse attendue est un nombre seul : une marge d'erreur a un sens. */
const isNumeric = computed(() => /^\s*[+-]?\d[\d\s]*([.,]\d+)?\s*$/.test(form.expectedAnswer))
const acceptedList = computed(() => form.acceptedAnswers.split('\n').map(a => a.trim()).filter(Boolean))

/* ---- Tester une réponse ---- */
const { testAnswer } = useMissionAdmin(game.value?.id ?? '')
const trial = ref('')
const trialResult = ref<'ok' | 'near' | 'wrong' | null>(null)
const trialError = ref<string | null>(null)
const TRIAL_TEXT = { ok: 'Juste : validée tout de suite.', near: 'Presque juste : en attente de ta décision.', wrong: 'Fausse : refusée.' }
let trialTimer: ReturnType<typeof setTimeout> | undefined
watch(() => [trial.value, form.expectedAnswer, form.acceptedAnswers, form.tolerance], () => {
  clearTimeout(trialTimer)
  trialResult.value = null
  if (!trial.value.trim() || !form.expectedAnswer.trim()) return
  trialTimer = setTimeout(async () => {
    const tested = trial.value
    trialError.value = null
    try {
      const result = await testAnswer(tested, form.expectedAnswer, acceptedList.value, isNumeric.value && form.tolerance !== '' ? form.tolerance : null)
      // Une mission clé tranche toujours : pas de « presque »
      if (tested === trial.value) trialResult.value = result === 'near' && form.sessionId && form.isKey ? 'wrong' : result
    }
    catch (e) {
      trialError.value = friendlyError(e)
    }
  }, 350)
})
onBeforeUnmount(() => clearTimeout(trialTimer))

const needsTarget = computed(() => form.validationMode === 'auto' && hasType('gps'))

const limitsAttempts = computed(() => (needsExpectedText.value || needsTarget.value) && form.limitAttempts)

/* ---- Coordonnées GPS ---- */
function parseCoordinates(value: string): { lat: number; lng: number } | null {
  const parts = value.trim().split(/[\s,;]+/).filter(Boolean)
  if (parts.length !== 2) return null
  const [lat, lng] = parts.map(p => Number(p.replace(',', '.')))
  if (!Number.isFinite(lat) || !Number.isFinite(lng)) return null
  if (Math.abs(lat!) > 90 || Math.abs(lng!) > 180) return null
  return { lat: lat!, lng: lng! }
}

const parsedTarget = computed(() => parseCoordinates(form.coordinates))
const mapUrl = computed(() => {
  const t = parsedTarget.value
  return t ? `https://www.openstreetmap.org/?mlat=${t.lat}&mlon=${t.lng}#map=18/${t.lat}/${t.lng}` : null
})

const locating = ref(false)
const locateError = ref<string | null>(null)

function useCurrentPosition() {
  locateError.value = null
  if (!('geolocation' in navigator) || !window.isSecureContext) {
    locateError.value = 'La géolocalisation nécessite une connexion sécurisée (HTTPS).'
    return
  }
  locating.value = true
  navigator.geolocation.getCurrentPosition(
    (pos) => {
      form.coordinates = `${pos.coords.latitude.toFixed(6)}, ${pos.coords.longitude.toFixed(6)}`
      locating.value = false
    },
    (err) => {
      locateError.value = err.code === err.PERMISSION_DENIED
        ? 'Accès à la position refusé par le navigateur.'
        : 'Position introuvable pour le moment.'
      locating.value = false
    },
    { enableHighAccuracy: true, timeout: 15000 },
  )
}

/** Points au mieux pour une équipe, calculés pendant la saisie. */
const maxPoints = computed(() => {
  const times = form.repeatable ? form.maxValidations : 1
  if (!isInt(form.basePoints, 0) || !isInt(times, 1)) return null
  const bonus = form.hasBonus && isInt(form.bonusPoints, 1) && isInt(form.bonusMax, 1) ? form.bonusPoints * form.bonusMax : 0
  const parts = [times > 1 ? `${times} × ${form.basePoints}` : '', bonus ? `${bonus} de bonus` : ''].filter(Boolean)
  return { total: form.basePoints * times + bonus, detail: parts.length ? parts.join(' + ') : '' }
})

/* ---- Envoi ---- */
const validationError = ref<string | null>(null)

const isInt = (n: unknown, min: number) => Number.isInteger(n) && (n as number) >= min

function submit() {
  validationError.value = null
  const fail = (msg: string) => (validationError.value = msg)

  if (!form.title.trim()) return fail('Le titre est obligatoire.')
  if (!isInt(form.basePoints, 0)) return fail('Les points de base doivent être un nombre entier positif.')
  if (!form.answerTypes.length) return fail('Coche au moins un type de réponse.')
  if (acceptsFiles.value && form.maxFiles !== '' && (!isInt(form.maxFiles, 1) || form.maxFiles > 200)) {
    return fail('Le nombre maximum de photos doit être compris entre 1 et 200.')
  }
  if (form.repeatable && !isInt(form.maxValidations, 2)) return fail('Le nombre maximum de validations doit être d’au moins 2.')
  if (form.hasBonus) {
    if (!form.bonusLabel.trim()) return fail('Décris le bonus.')
    if (!isInt(form.bonusPoints, 1)) return fail('Les points par bonus doivent être un entier supérieur à 0.')
    if (!isInt(form.bonusMax, 1)) return fail('Le nombre maximum de bonus doit être d’au moins 1.')
  }
  if (needsExpectedText.value && !form.expectedAnswer.trim()) return fail('Indique la réponse attendue.')
  if (needsExpectedText.value && form.answerFormat === 'number' && !isNumeric.value) return fail('La réponse attendue doit être un nombre, écrit en chiffres.')
  if (needsExpectedText.value && isNumeric.value && form.tolerance !== '' && !(form.tolerance >= 0)) return fail('La marge d’erreur doit être un nombre positif.')
  if (limitsAttempts.value && !isInt(form.maxAttempts, 1)) return fail('Le nombre d’essais doit être d’au moins 1.')
  if (needsTarget.value) {
    if (!parsedTarget.value) return fail('Coordonnées cibles invalides. Format attendu : 48.858370, 2.294481')
    if (!isInt(form.radius, 1)) return fail('Le rayon de tolérance doit être un nombre entier de mètres.')
  }

  emit(
    'submit',
    {
      // Champ masqué (partie classique) : la session existante est conservée telle quelle.
      session_id: props.sessions?.length ? form.sessionId || null : (m?.session_id ?? null),
      is_key: props.sessions?.length ? !!form.sessionId && form.isKey : (m?.is_key ?? false),
      title: form.title.trim(),
      description: form.description.trim(),
      notes: form.notes.trim(),
      base_points: form.basePoints,
      answer_types: sortAnswerTypes(form.answerTypes),
      validation_mode: form.validationMode,
      max_validations: form.repeatable ? form.maxValidations : 1,
      max_files: acceptsFiles.value && form.maxFiles !== '' ? form.maxFiles : null,
      bonus_label: form.hasBonus ? form.bonusLabel.trim() : null,
      bonus_points: form.hasBonus ? form.bonusPoints : null,
      bonus_max: form.hasBonus ? form.bonusMax : null,
      max_attempts: limitsAttempts.value ? form.maxAttempts : null,
      answer_rule: form.answerTypes.length > 1 ? form.answerRule : 'any',
      answer_format: hasType('text') ? form.answerFormat : 'text',
      expected_answer: needsExpectedText.value ? form.expectedAnswer.trim() : null,
      accepted_answers: needsExpectedText.value ? acceptedList.value : [],
      tolerance: needsExpectedText.value && isNumeric.value && form.tolerance !== '' ? form.tolerance : null,
      target_lat: needsTarget.value ? parsedTarget.value!.lat : null,
      target_lng: needsTarget.value ? parsedTarget.value!.lng : null,
      radius_m: needsTarget.value ? form.radius : null,
    },
    { file: imageFile.value, remove: removeImage.value },
  )
}
</script>

<template>
  <form class="mission-form split" novalidate @submit.prevent="submit">
    <div class="split__main mission-form__main"><div class="mission-form__blocks"><div class="mission-form__column">
    <!-- Image -->
    <section class="block block--image">
      <h2 class="block__title">Image <span class="optional">(facultative)</span></h2>
      <!-- Le champ, transparent, recouvre le cadre : on peut cliquer ou y déposer un fichier -->
      <div class="image" :class="{ 'is-empty': !imagePreview }">
        <img v-if="imagePreview" class="image__img" :src="imagePreview" alt="">
        <span class="image__label">
          <ImagePlus :size="imagePreview ? 18 : 28" aria-hidden="true" />
          {{ imagePreview ? 'Changer l’image' : 'Choisir une image ou la déposer ici' }}
        </span>
        <input ref="imageInput" class="image__input" type="file" accept="image/*" :aria-label="imagePreview ? 'Changer l’image' : 'Choisir une image'" @change="onImagePicked">
      </div>
      <div v-if="imagePreview">
        <AppButton variant="danger" @click="clearImage">
          <Trash2 :size="16" aria-hidden="true" /> Retirer l’image
        </AppButton>
      </div>
    </section>

    <!-- Contenu -->
    <section class="block">
      <h2 class="block__title">Contenu</h2>
      <div class="field">
        <label class="field__label" for="m-title">Titre</label>
        <input id="m-title" v-model="form.title" class="input" type="text" placeholder="Ex. : Pyramide humaine">
      </div>
      <div class="field">
        <label class="field__label" for="m-desc">Description</label>
        <textarea id="m-desc" v-model="form.description" class="input" rows="4" placeholder="Ce que l’équipe doit faire, et comment le prouver." />
      </div>
      <div class="field">
        <label class="field__label" for="m-notes">Notes <span class="optional">(optionnelles)</span></label>
        <textarea
          id="m-notes"
          v-model="form.notes"
          class="input"
          rows="3"
          placeholder="Ex. : Tous les membres de l’équipe doivent apparaître sur la photo. Interdit de demander aux passants."
        />
        <span class="field__hint">Règles supplémentaires ou complément d’information, affichés aux équipes dans un encadré « À savoir », sous la description.</span>
      </div>
      <div class="field">
        <label class="field__label" for="m-points">Points de base</label>
        <input id="m-points" v-model.number="form.basePoints" class="input input--short" type="number" inputmode="numeric" min="0" step="1">
      </div>
    </section>

    </div><div class="mission-form__column">
    <!-- Réponse -->
    <section class="block">
      <h2 class="block__title">Réponse attendue</h2>
      <fieldset class="field bare">
        <legend class="field__label">Types de réponse acceptés</legend>
        <div class="choice choice--4">
          <label v-for="t in answerTypes" :key="t.value" class="choice__option" :class="{ 'is-active': hasType(t.value) }">
            <input v-model="form.answerTypes" class="visually-hidden" type="checkbox" :value="t.value">
            <component :is="t.icon" :size="20" aria-hidden="true" />
            {{ ANSWER_TYPE_LABELS[t.value] }}
          </label>
        </div>
        <span v-if="typesHint" class="field__hint">{{ typesHint }}</span>
      </fieldset>

      <fieldset v-if="form.answerTypes.length > 1" class="field bare">
        <legend class="field__label">L’équipe envoie</legend>
        <div class="choice choice--2">
          <label class="choice__option" :class="{ 'is-active': form.answerRule === 'any' }">
            <input v-model="form.answerRule" class="visually-hidden" type="radio" name="rule" value="any">
            Une réponse au choix
          </label>
          <label class="choice__option" :class="{ 'is-active': form.answerRule === 'all' }">
            <input v-model="form.answerRule" class="visually-hidden" type="radio" name="rule" value="all">
            Toutes les réponses
          </label>
        </div>
        <span class="field__hint">
          {{ form.answerRule === 'all'
            ? `Il faut ${typeNames(' et ')}. Les points viennent quand chaque réponse est validée.`
            : `L’équipe choisit : ${typeNames(' ou ')}.` }}
        </span>
      </fieldset>

      <fieldset v-if="hasType('text')" class="field bare">
        <legend class="field__label">Le texte à écrire est</legend>
        <div class="choice choice--2">
          <label class="choice__option" :class="{ 'is-active': form.answerFormat === 'text' }">
            <input v-model="form.answerFormat" class="visually-hidden" type="radio" name="format" value="text">
            Un mot ou un texte
          </label>
          <label class="choice__option" :class="{ 'is-active': form.answerFormat === 'number' }">
            <input v-model="form.answerFormat" class="visually-hidden" type="radio" name="format" value="number">
            Un nombre
          </label>
        </div>
        <span v-if="form.answerFormat === 'number'" class="field__hint">Les joueurs auront le clavier à chiffres.</span>
      </fieldset>

      <fieldset class="field bare">
        <legend class="field__label">Validation</legend>
        <div class="choice choice--2">
          <label class="choice__option" :class="{ 'is-active': form.validationMode === 'manual' }">
            <input v-model="form.validationMode" class="visually-hidden" type="radio" name="validation" value="manual">
            Manuelle
          </label>
          <label class="choice__option" :class="{ 'is-active': form.validationMode === 'auto' }">
            <input v-model="form.validationMode" class="visually-hidden" type="radio" name="validation" value="auto">
            Automatique
          </label>
        </div>
        <span v-for="hint in validationHint" :key="hint" class="field__hint">{{ hint }}</span>
      </fieldset>

      <div v-if="needsExpectedText" class="field">
        <label class="field__label" for="m-expected">Réponse attendue</label>
        <input id="m-expected" v-model="form.expectedAnswer" class="input" type="text" autocomplete="off" placeholder="Ex. : Phare de Kermorvan">
        <span class="field__hint">Jamais visible par les participants. Pour un nombre, écris-le seul : « 6159 jours » sera accepté aussi.</span>
      </div>
      <template v-if="needsExpectedText">
        <div v-if="isNumeric" class="field">
          <label class="field__label" for="m-tolerance">Marge d’erreur <span class="optional">(facultative)</span></label>
          <input id="m-tolerance" v-model.number="form.tolerance" class="input input--short" type="number" inputmode="decimal" min="0" step="any" placeholder="0">
          <span class="field__hint">Avec 2, une réponse juste à 2 près est acceptée.</span>
        </div>
        <div class="field">
          <label class="field__label" for="m-accepted">Autres réponses acceptées <span class="optional">(facultatif)</span></label>
          <textarea id="m-accepted" v-model="form.acceptedAnswers" class="input" rows="2" placeholder="Une par ligne" />
        </div>
        <div class="field">
          <label class="field__label" for="m-trial">Tester une réponse</label>
          <input id="m-trial" v-model="trial" class="input" type="text" autocomplete="off" placeholder="Écris ce qu’une équipe pourrait répondre">
          <span class="trial" role="status" :class="trialResult && `trial--${trialResult}`">{{ trialResult ? TRIAL_TEXT[trialResult] : trialError }}</span>
        </div>
      </template>

      <template v-if="needsTarget">
        <div class="field">
          <label class="field__label" for="m-coords">Coordonnées cibles</label>
          <input id="m-coords" v-model="form.coordinates" class="input" type="text" inputmode="decimal" autocomplete="off" placeholder="48.858370, 2.294481">
          <span class="field__hint">
            Latitude, longitude. Astuce : dans Google Maps, un appui long sur un lieu affiche ses coordonnées.
          </span>
          <div class="coords-actions">
            <AppButton variant="outline" :loading="locating" @click="useCurrentPosition">
              <Crosshair :size="16" aria-hidden="true" /> {{ locating ? 'Localisation…' : 'Ma position actuelle' }}
            </AppButton>
            <a v-if="mapUrl" :href="mapUrl" target="_blank" rel="noopener" class="link">Vérifier sur la carte</a>
          </div>
          <span v-if="locateError" class="field__error">{{ locateError }}</span>
        </div>
        <div class="field">
          <label class="field__label" for="m-radius">Rayon de tolérance (mètres)</label>
          <input id="m-radius" v-model.number="form.radius" class="input input--short" type="number" inputmode="numeric" min="1" step="1">
          <span class="field__hint">Tiens compte de l’imprécision du GPS des téléphones : 30 à 50 m minimum conseillés.</span>
        </div>
      </template>

      <div v-if="needsExpectedText || needsTarget" class="field">
        <AppSwitch v-model="form.limitAttempts" label="Limiter le nombre d’essais" hint="Illimité par défaut. Une fois les essais épuisés, toi seul peux encore valider la mission." />
        <template v-if="form.limitAttempts">
          <label class="field__label" for="m-attempts">Essais par équipe</label>
          <input id="m-attempts" v-model.number="form.maxAttempts" class="input input--short" type="number" inputmode="numeric" min="1" step="1">
        </template>
      </div>
    </section>

    <!-- Répétition et bonus -->
    <section class="block">
      <h2 class="block__title">Répétition et bonus</h2>
      <div v-if="acceptsFiles" class="field">
        <label class="field__label" for="m-files">Photos maximum par équipe <span class="optional">(facultatif)</span></label>
        <input id="m-files" v-model.number="form.maxFiles" class="input input--short" type="number" inputmode="numeric" min="1" max="200" step="1" placeholder="Auto">
        <span class="field__hint">
          Vide : {{ form.repeatable ? 'le nombre maximum de validations' : 'une par joueur de l’équipe' }}. Une photo refusée ne compte pas.
        </span>
      </div>
      <AppSwitch v-model="form.repeatable" label="Mission répétable" hint="L’équipe peut la réussir plusieurs fois." />
      <div v-if="form.repeatable" class="field">
        <label class="field__label" for="m-max">Nombre maximum de validations par équipe</label>
        <input id="m-max" v-model.number="form.maxValidations" class="input input--short" type="number" inputmode="numeric" min="2" step="1">
      </div>

      <AppSwitch v-model="form.hasBonus" label="Bonus possible" hint="Toujours validé manuellement par toi." />
      <template v-if="form.hasBonus">
        <div class="field">
          <label class="field__label" for="m-bonus-label">Description du bonus</label>
          <input id="m-bonus-label" v-model="form.bonusLabel" class="input" type="text" placeholder="Ex. : Par personne au-delà de 5">
        </div>
        <div class="bonus-numbers">
          <div class="field">
            <label class="field__label" for="m-bonus-points">Points par bonus</label>
            <input id="m-bonus-points" v-model.number="form.bonusPoints" class="input" type="number" inputmode="numeric" min="1" step="1">
          </div>
          <div class="field">
            <label class="field__label" for="m-bonus-max">Nombre maximum</label>
            <input id="m-bonus-max" v-model.number="form.bonusMax" class="input" type="number" inputmode="numeric" min="1" step="1">
          </div>
        </div>
        <p class="field__hint">
          Jusqu’à +{{ (form.bonusPoints || 0) * (form.bonusMax || 0) }} pts en plus des {{ form.basePoints || 0 }} pts de base.
        </p>
      </template>
    </section>
    </div>
    </div></div>

    <div class="split__side"><div class="panel side-card">
    <!-- Aperçu -->
    <h2 class="panel__title">Aperçu</h2>
    <div class="mission-form__preview themed" :style="themeStyle">
      <MissionCard
        :title="form.title || 'Titre de la mission'"
        :base-points="Number.isInteger(form.basePoints) ? form.basePoints : 0"
        :answer-types="form.answerTypes.length ? form.answerTypes : ['photo']"
        :image-url="imagePreview"
        :has-bonus="form.hasBonus"
        :max-validations="form.repeatable ? form.maxValidations : 1"
        :answer-rule="form.answerRule"
        :answer-format="form.answerFormat"
      />
    </div>
    <p v-if="maxPoints" class="max">Maximum par équipe : <strong>{{ maxPoints.total }} pts</strong><span>{{ maxPoints.detail }}</span></p>
    </div>

    <div class="panel side-card">
    <h2 class="panel__title">Actions</h2>
    <p v-if="validationError || error" class="form-error" role="alert">{{ validationError || error }}</p>

    <AdminActionButton type="submit" variant="dark" :icon="Save" :loading="saving">
      {{ saving ? 'Enregistrement…' : submitLabel }}
    </AdminActionButton>
    <slot name="actions" />
    </div>

    <!-- Disponibilité (partie avec sessions) -->
    <section v-if="sessions?.length" class="panel side-card availability">
      <h2 class="panel__title">Disponibilité</h2>
      <div class="field">
        <label class="field__label" for="m-session">Session</label>
        <select id="m-session" v-model="form.sessionId" class="input">
          <option value="">Fil rouge (toute la partie)</option>
          <option v-for="session in sessions" :key="session.id" :value="session.id">
            {{ session.label }} · {{ formatOffset(session.start_offset_min) }} → {{ formatOffset(session.end_offset_min) }}
          </option>
        </select>
        <span class="field__hint">
          Une mission rattachée à une session n’accepte des réponses que pendant celle-ci. Avant l’ouverture, les équipes ne voient ni son titre ni son contenu.
        </span>
      </div>
      <AppSwitch
        v-if="form.sessionId"
        v-model="form.isKey"
        label="Mission clé de la session"
        hint="Disponible pendant toute la partie, sans contrainte horaire. Les autres missions de la session ne s’ouvrent pour une équipe qu’une fois celle-ci validée. Astuce : une réponse texte en validation automatique débloque immédiatement."
      />
    </section>
    </div>
  </form>
</template>

<style scoped>
.max {
  display: grid;
  color: var(--color-text-muted);
}

.max strong {
  color: var(--color-text);
  font-size: 1.25rem;
}

.trial {
  min-height: 1.5em;
  color: var(--color-text-muted);
  font-size: 0.9375rem;
  font-weight: 600;
}

.trial--ok {
  color: #177A42;
}

.trial--near {
  color: var(--admin-todo-text);
}

.trial--wrong {
  color: var(--status-refused-fg);
}

.mission-form__preview {
  display: flex;
  flex-direction: column;
  gap: var(--space-2);
}

/* La disposition dépend de la place laissée par le menu et la colonne d'actions */
.mission-form__main {
  container-type: inline-size;
}

.mission-form__blocks,
.mission-form__column {
  display: grid;
  grid-template-columns: minmax(0, 1fr);
  align-content: start;
  gap: 18px;
}

/* Deux colonnes indépendantes : l'image a la hauteur de « Réponse attendue » au repos,
   et la garde quand cette section s'agrandit */
@container (min-width: 900px) {
  .mission-form__blocks {
    grid-template-columns: repeat(2, minmax(0, 1fr));
  }

  .block--image {
    height: 297px;
  }

  .block.block--image .image {
    flex: 1;
    height: auto;
  }
}

.block {
  display: flex;
  flex-direction: column;
  gap: var(--space-4);
  padding: var(--space-5) var(--space-4);
  border: 1px solid var(--color-border);
  border-radius: var(--radius-lg);
  background: var(--color-surface);
}

.block__title {
  font-family: var(--font-body);
  font-size: 1.125rem;
  font-weight: 700;
}

.bare {
  margin: 0;
  padding: 0;
  border: none;
}

.optional {
  color: var(--color-text-muted);
  font-weight: 400;
}

.input--short {
  max-width: 140px;
}

/* Bandeau recadré : l'aperçu, à droite, montre la carte telle que la voient les joueurs */
.image {
  position: relative;
  display: grid;
  place-items: center;
  width: 100%;
  height: clamp(130px, 28cqw, 250px);
  min-height: 130px;
  overflow: hidden;
  border-radius: var(--radius-md);
}

.image.is-empty {
  border: 2px dashed var(--control-border);
}

.image:hover.is-empty {
  background: var(--admin-bg);
}

.image:focus-within {
  outline: 2px solid var(--color-text);
  outline-offset: 2px;
}

.image__img {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  object-fit: cover;
}

.image__label {
  display: grid;
  justify-items: center;
  gap: 8px;
  padding: 0 16px;
  font-weight: 600;
  text-align: center;
}

.image:not(.is-empty) .image__label {
  position: absolute;
  right: 12px;
  bottom: 12px;
  display: inline-flex;
  align-items: center;
  min-height: 40px;
  border-radius: var(--radius-md);
  background: #1C1B19;
  color: #FFFFFF;
}

.image__input {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  opacity: 0;
  cursor: pointer;
}

/* Écran étroit : la session se choisit avant d'enregistrer */
@media (max-width: 1159px) {
  .availability {
    order: -1;
  }
}

.choice {
  display: grid;
  gap: var(--space-2);
}

.choice--4 {
  grid-template-columns: repeat(4, minmax(0, 1fr));
}

.choice--2 {
  grid-template-columns: repeat(2, minmax(0, 1fr));
}

.choice__option {
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: var(--space-1);
  min-height: 52px;
  padding: var(--space-2);
  border: 1px solid var(--color-border);
  border-radius: var(--radius-md);
  background: var(--color-surface);
  font-size: 0.875rem;
  font-weight: 600;
  text-align: center;
  cursor: pointer;
}

.choice__option.is-active {
  border-color: var(--color-text);
  background: var(--color-text);
  color: var(--color-surface);
}

.choice__option:has(:focus-visible) {
  outline: 2px solid var(--color-secondary);
  outline-offset: 2px;
}

.coords-actions {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: var(--space-3);
  margin-top: var(--space-1);
}

.link {
  color: var(--color-secondary);
  font-weight: 600;
}

.bonus-numbers {
  display: grid;
  grid-template-columns: 1fr 1fr;
  gap: var(--space-3);
}
</style>
