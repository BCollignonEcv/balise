<script setup lang="ts">
import { AlignLeft, Camera, Check, ChevronLeft, ChevronRight, Clock, Hash, Lock, MapPin, Video, X } from '@lucide/vue'
import type { AnswerItem } from '~/types/database'
import type { SubmitResult } from '~/composables/useSubmitAnswer'

const PlayerFilePicker = resolveComponent('PlayerFilePicker')
const route = useRoute()
const { game, me } = usePlayerSession()
const gameData = usePlayerGameData()
const { data } = gameData
const { removeItem } = useSubmitAnswer()
const { urgent, remainingMs } = useGameClock()

const missionId = computed(() => route.params.missionId as string)
const {
  mission, number, answer, items, session, state, isKey, progress, acceptsFiles, filesLeft, attempts, over, earned,
  closed, isSplit, stateOf, windowOf, sessionName, prefixed,
} = useMissionAnswer(() => missionId.value)

useHead(() => ({ title: mission.value ? `${mission.value.title} · Jeu de piste` : 'Mission' }))

const backUrl = computed(() => `/j/${game.value?.code}/missions`)
const backLabel = computed(() => {
  if (!isSplit.value) return 'Missions'
  return session.value ? sessionName(session.value) : 'Fil rouge'
})

/* ---- En-tête : points, réponse attendue, heure de fin ---- */
const types = computed(() => mission.value?.answer_types ?? [])
const onlyFiles = computed(() => types.value.length > 0 && types.value.every(t => t === 'photo' || t === 'video'))
const word = computed(() => fileWord(types.value))
const repeatable = computed(() => (mission.value?.max_validations ?? 1) > 1)

/** Une réponse de chaque type est demandée : elles s'envoient l'une après l'autre. */
const everyType = computed(() => mission.value?.answer_rule === 'all' && types.value.length > 1)

const facts = computed(() => {
  const m = mission.value
  const p = progress.value
  if (!m || !p) return []
  const list = [{
    value: `${m.base_points} pts`,
    label: repeatable.value ? (onlyFiles.value ? `la ${word.value === 'fichier' ? 'photo' : word.value} validée` : 'la bonne réponse') : 'à gagner',
  }]
  if (onlyFiles.value && p.fileLimit > 1 && !everyType.value) {
    list.push({ value: String(p.fileLimit), label: `${word.value === 'fichier' ? 'photos ou vidéos' : `${word.value}s`} maximum` })
  }
  else {
    const label = types.value.length > 1
      ? (m.answer_rule === 'all' ? 'tout est demandé' : 'une seule suffit')
      : { photo: 'à envoyer', video: `${MEDIA_LIMITS.maxVideoSeconds} secondes maximum`, text: 'à envoyer', gps: 'à envoyer sur place' }[types.value[0] ?? 'photo']
    list.push({ value: expectedAnswer(types.value, 1, m), label })
    if (repeatable.value) list.push({ value: `${p.validatedCount} / ${m.max_validations}`, label: 'réponses validées' })
  }
  const w = session.value && !isKey.value ? windowOf(session.value) : null
  if (w && state.value === 'open') list.push({ value: formatTime(w.closesAt).replace(':', 'h'), label: 'fin de l’étape' })
  return list
})

/* ---- Bonus ---- */
const bonus = computed(() => {
  const m = mission.value
  if (!m?.bonus_label) return null
  const max = m.bonus_max ?? 1
  const got = answer.value?.bonus_count ?? 0
  return {
    label: m.bonus_label,
    points: `+ ${m.bonus_points} pts${max > 1 ? ` × ${max}` : ''}`,
    state: got ? (max > 1 ? `Obtenu ${got} fois` : 'Obtenu') : answer.value?.bonus_state === 'pending' ? 'En attente de vérification' : null,
    got: got > 0,
  }
})

/* ---- Photos et vidéos ---- */
const files = computed(() => items.value.filter(i => i.media))
const { urls } = useSignedUrls(() => files.value.map(i => i.media!.path), 'player')
const queue = useAnswerQueue(() => missionId.value)
const queued = computed(() => queue.files.value.filter(f => f.status !== 'held'))
/** Places libres, sans compter ce qui part déjà de ce téléphone. */
const room = computed(() => Math.max(0, filesLeft.value - queue.busyCount.value))
const canSendFiles = computed(() => acceptsFiles.value && !closed.value && room.value > 0)
const accept = computed(() => [types.value.includes('photo') && 'image/*', types.value.includes('video') && 'video/*'].filter(Boolean).join(','))
/* Sur Android, la galerie ne propose pas toujours l'appareil photo : un bouton l'ouvre directement. */
const cameraButton = computed(() => types.value.includes('photo') && /android/i.test(navigator.userAgent))

const pickLabel = computed(() => {
  if (word.value === 'fichier') return 'Ajouter une photo ou une vidéo'
  if (word.value === 'vidéo') return 'Ajouter une vidéo'
  return room.value > 1 ? 'Ajouter des photos' : 'Ajouter une photo'
})

const recap = computed(() => {
  const count = (status: AnswerItem['status']) => files.value.filter(i => i.status === status).length
  const [ok, wait, no] = [count('validated'), count('pending'), count('refused')]
  const f = word.value === 'fichier' ? '' : 'e'
  return [
    ok && countOf(ok, `validé${f}`), wait && `${wait} en attente`, no && countOf(no, `refusé${f}`),
    queue.busyCount.value && `${queue.busyCount.value} en cours d’envoi`,
  ].filter(Boolean).join(', ')
})
const share = (status: AnswerItem['status']) =>
  `${(files.value.filter(i => i.status === status).length / (progress.value?.fileLimit || 1)) * 100}%`

const note = ref<string | null>(null)
const nothingReceived = ref(false)

async function pick(picked: File[]) {
  nothingReceived.value = false
  note.value = null
  opened.value = null
  if (!mission.value || !game.value || !me.value) return
  const before = new Set(queue.files.value.map(f => f.id))
  const adding = queue.add(picked, { mission: mission.value, gameId: game.value.id, teamId: me.value.team_id }, () => filesLeft.value)
  // Une vidéo met du temps à partir : on montre tout de suite où elle en est.
  const added = queue.files.value.filter(f => !before.has(f.id))
  if (added.length === 1 && added[0]!.kind === 'video') opened.value = added[0]!.id
  await adding
}

// Une photo écartée ou coupée s'ouvre d'elle-même, sauf si le joueur regarde déjà autre chose.
watch(() => queue.files.value.filter(f => f.status === 'problem').map(f => f.id), (now, before) => {
  const fresh = now.find(id => !before.includes(id))
  if (fresh && !opened.value) opened.value = fresh
})

/* ---- Photo en grand ---- */
const opened = ref<string | null>(null)
const openItem = computed(() => files.value.find(i => i.id === opened.value) ?? null)
const openQueued = computed(() => queued.value.find(f => f.id === opened.value) ?? null)
const openUrl = computed(() => (openItem.value ? urls.value[openItem.value.media!.path] ?? null : openQueued.value?.previewUrl ?? null))
// Envoi terminé (ou photo supprimée par un coéquipier) : on revient à la mission.
watch([openItem, openQueued], ([item, file]) => {
  if (opened.value && !item && !file) opened.value = null
})

function dropOpened() {
  if (opened.value) queue.drop(opened.value)
  opened.value = null
}

/* ---- Suppression ---- */
const removable = computed(() => !over.value)
const removing = ref<AnswerItem | null>(null)
const removeBusy = ref(false)
const removeError = ref<string | null>(null)
watch(opened, () => (removeError.value = null))

const REMOVE_WORDS = {
  photo: { title: 'Supprimer cette photo ?', hint: 'Elle ne comptera plus pour ton équipe.', done: 'Photo supprimée.' },
  video: { title: 'Supprimer la vidéo ?', hint: 'Tu pourras en envoyer une autre.', done: 'Vidéo supprimée.' },
  text: { title: 'Supprimer le texte ?', hint: 'Tu pourras en envoyer un autre.', done: 'Texte supprimé.' },
  gps: { title: 'Supprimer la position ?', hint: 'Tu pourras en envoyer une autre.', done: 'Position supprimée.' },
}
const removeWords = computed(() => REMOVE_WORDS[(removing.value?.kind ?? 'photo') as keyof typeof REMOVE_WORDS] ?? REMOVE_WORDS.photo)
/** Gardés pendant que la feuille se referme. */
const shownWords = ref(REMOVE_WORDS.photo)
watch(removing, item => item && (shownWords.value = removeWords.value))

async function confirmRemove() {
  const item = removing.value
  if (!item) return
  removeBusy.value = true
  removeError.value = null
  try {
    await removeItem(item.id)
    say(shownWords.value.done)
    opened.value = null
  }
  catch (e) {
    removeError.value = (e as Error).message
  }
  finally {
    removing.value = null
    await gameData.refresh()
    removeBusy.value = false
  }
}

/* ---- Texte, position, réponse à plusieurs types ---- */
const answering = ref(false)
/** Tout est demandé : la liste des réponses à donner, puis la feuille de l'une d'elles. */
const choosing = ref(false)
const part = ref<'text' | 'gps' | null>(null)

function answerNow() {
  part.value = null
  if (everyType.value) choosing.value = true
  else answering.value = true
}
function answerPart(type: 'text' | 'gps') {
  part.value = type
  choosing.value = false
  answering.value = true
}
function pickFromList(picked: File[]) {
  choosing.value = false
  pick(picked)
}

const ways = computed(() => types.value.map((type) => {
  const sent = items.value.filter(i => i.kind === type && i.status !== 'refused')
  const state = sent.some(i => i.status === 'pending') ? 'Envoyé, en attente' : sent.length ? 'Validé' : null
  return {
    type,
    icon: { photo: Camera, video: Video, text: mission.value?.answer_format === 'number' ? Hash : AlignLeft, gps: MapPin }[type],
    name: { photo: 'Une photo', video: 'Une vidéo', text: mission.value?.answer_format === 'number' ? 'Un nombre' : 'Un texte', gps: 'Ta position' }[type],
    state: state ?? { photo: 'Prise sur place ou dans la galerie', video: 'À filmer ou dans la galerie', text: 'À écrire', gps: 'À prendre sur place' }[type],
    sent: !!state,
    open: !!progress.value?.open.includes(type) && (type === 'text' || type === 'gps' || room.value > 0),
  }
}))
const hasDraftSheet = computed(() => !onlyFiles.value || everyType.value)
const others = computed(() => items.value.filter(i => !i.media && !(i.status === 'refused' && i.auto_validated)))
/** Essais refusés automatiquement : juste la liste, pour ne pas retenter la même chose. */
const tried = computed(() => [...new Set(items.value.filter(i => i.kind === 'text' && i.status === 'refused' && i.auto_validated).map(i => i.text_answer!))])

function otherTitle(i: AnswerItem) {
  if (i.status === 'refused') return 'Réponse refusée'
  if (i.status === 'validated') return i.kind === 'manual' ? 'Validée par l’organisateur' : i.kind === 'gps' ? 'Bon endroit' : 'Bonne réponse'
  return i.kind === 'gps' ? 'Position envoyée' : 'Texte envoyé'
}
function otherText(i: AnswerItem) {
  if (i.status === 'pending') return 'En attente de correction'
  if (i.status === 'refused') return i.kind === 'gps' ? 'Ce n’était pas le bon endroit.' : 'L’organisateur ne l’a pas retenue.'
  if (everyType.value) return progress.value?.validatedCount ? '' : 'Les points viendront quand tout sera validé.'
  return i.weight && mission.value ? `${mission.value.base_points * i.weight} points gagnés` : ''
}

/** L'état général ne répète pas ce que dit déjà la carte de la réponse. */
const closedCard = computed(() => {
  const c = closed.value
  if (!c) return null
  if (c.kind === 'done' && others.value.some(i => i.status === 'validated' && i.weight) && !repeatable.value) return null
  if (c.kind === 'sent' && others.value.some(i => i.status === 'pending')) return null
  return c
})

/* ---- Petits messages au-dessus du bouton ---- */
let noteTimer: ReturnType<typeof setTimeout> | undefined
function say(message: string) {
  note.value = message
  clearTimeout(noteTimer)
  noteTimer = setTimeout(() => (note.value = null), 5000)
}
onBeforeUnmount(() => clearTimeout(noteTimer))

/** Suite d'une réponse : étape débloquée, position trop imprécise… reste affichée sur la page. */
const followUp = ref<string | null>(null)

function onSubmitted(r: SubmitResult) {
  followUp.value = null
  if (r.status === 'validated') {
    if (isKey.value && session.value) {
      const w = windowOf(session.value)
      const time = stateOf(session.value) // encore « locked » ici : les données ne sont pas rechargées
      if (time === 'upcoming' && w) followUp.value = `Étape débloquée : ses missions ouvriront ${prefixed(w.opensAt)}.`
      else if (time !== 'closed') followUp.value = 'Étape débloquée : ses missions sont ouvertes !'
    }
    say('Bonne réponse !')
  }
  else if (r.status === 'pending') {
    say('Réponse envoyée.')
    if (r.imprecise) followUp.value = 'Ta position était trop imprécise pour être vérifiée tout de suite : l’organisateur va la contrôler.'
    else if (isKey.value) followUp.value = 'L’étape sera débloquée dès que l’organisateur aura validé ta réponse.'
  }
  gameData.refresh()
}
</script>

<template>
  <main v-if="game && me" class="page">
    <div class="back">
      <NuxtLink :to="backUrl" class="pill press" :aria-label="`Retour, ${backLabel}`">
        <ChevronLeft :size="20" :stroke-width="2.2" aria-hidden="true" /> <span>{{ backLabel }}</span>
      </NuxtLink>
      <span v-if="urgent" class="back__time" role="timer">{{ formatCountdown(remainingMs) }}</span>
    </div>

    <div v-if="!data.loaded || !mission" class="page__in missing">
      <p v-if="!data.loaded" class="muted">Chargement…</p>
      <template v-else>
        <h1>Mission introuvable</h1>
        <p class="muted">Elle n’existe plus, ou elle n’est pas encore ouverte.</p>
      </template>
    </div>

    <template v-else-if="progress">
      <img v-if="mission.image_path" class="hero arrive" :src="assetUrl(mission.image_path)!" alt="">

      <div class="page__in body arrive" :class="{ 'body--plain': !mission.image_path }">
        <h1 class="title"><span v-if="number" class="muted">{{ number }}.</span> {{ mission.title }}</h1>
        <p v-if="isKey" class="lead">
          <strong>Mission clé.</strong> La réussir ouvre les autres missions de l’étape.
        </p>
        <p v-if="mission.description" class="description">{{ mission.description }}</p>

        <aside v-if="mission.notes" class="know">
          <strong>À savoir</strong>
          <p>{{ mission.notes }}</p>
        </aside>

        <dl class="facts">
          <div v-for="f in facts" :key="f.label">
            <dd>{{ f.value }}</dd>
            <dt class="muted">{{ f.label }}</dt>
          </div>
        </dl>

        <section v-if="bonus" class="card bonus">
          <div class="bonus__head"><h2>Bonus</h2><strong>{{ bonus.points }}</strong></div>
          <p>{{ bonus.label }}</p>
          <p v-if="bonus.state" class="bonus__state" :class="{ 'is-got': bonus.got }">
            <component :is="bonus.got ? Check : Clock" :size="16" :stroke-width="2.4" aria-hidden="true" /> {{ bonus.state }}
          </p>
        </section>

        <p v-if="followUp" class="note" role="status">{{ followUp }}</p>

        <section v-if="closedCard" class="card state" role="status">
          <span class="dot pop" :class="{ 'dot--wait': closedCard.kind === 'sent' }">
            <component :is="{ done: Check, sent: Clock, wait: Lock, over: Lock }[closedCard.kind]" :size="20" :stroke-width="2.4" aria-hidden="true" />
          </span>
          <div><h2>{{ closedCard.title }}</h2><p class="muted">{{ closedCard.text }}</p></div>
        </section>

        <section v-for="i in others" :key="i.id" class="card state" :class="`state--${i.status}`">
          <span :key="i.status" class="dot pop" :class="{ 'dot--no': i.status === 'refused', 'dot--wait': i.status === 'pending' }">
            <component :is="{ pending: Clock, validated: Check, refused: X }[i.status]" :size="20" :stroke-width="2.4" aria-hidden="true" />
          </span>
          <div>
            <h2>{{ otherTitle(i) }}</h2>
            <p class="muted">{{ otherText(i) }}</p>
            <p v-if="i.text_answer" class="state__quote">{{ i.text_answer }}</p>
            <p v-if="i.admin_comment" class="state__quote"><strong>Organisateur :</strong> « {{ i.admin_comment }} »</p>
            <button v-if="removable && i.status === 'pending'" type="button" class="state__remove" @click="removing = i">
              {{ i.kind === 'gps' ? 'Supprimer la position' : 'Supprimer le texte' }}
            </button>
          </div>
        </section>

        <p v-if="progress.missing.length && !closed" class="missing-part">{{ missingText(progress.missing, mission) }}.</p>
        <p v-if="tried.length && !progress.completed" class="muted">
          Déjà essayé : {{ tried.join(', ') }}.<template v-if="attempts"> Il te reste {{ countOf(attempts, 'essai') }}.</template>
        </p>
        <p v-if="removeError && !opened" class="form-error" role="alert">{{ removeError }}</p>

        <section v-if="acceptsFiles && (files.length || queued.length || onlyFiles)" class="photos">
          <div class="photos__head">
            <h2>{{ word === 'vidéo' ? 'Vidéos' : word === 'photo' ? 'Photos' : 'Envois' }} de l’équipe</h2>
            <strong v-if="progress.fileLimit > 1" class="counter">{{ progress.filesUsed }} / {{ progress.fileLimit }}</strong>
          </div>
          <div v-if="progress.fileLimit > 1" class="gauge" aria-hidden="true">
            <span class="gauge__done" :style="{ width: share('validated') }" /><span class="gauge__wait" :style="{ width: share('pending') }" />
          </div>
          <p class="muted">
            {{ recap || 'Rien d’envoyé pour le moment.' }}<template v-if="recap && earned">, {{ earned }} pts gagnés</template>
          </p>
          <PlayerPhotoGrid v-if="files.length || queued.length" :items="files" :queued="queued" :urls="urls" @open="opened = $event" />
        </section>

        <PlayerBrowserNotice v-if="acceptsFiles && !closed" :code="game.code" joined />
      </div>

      <!-- Bouton fixe : le contenu défile derrière -->
      <div class="dock">
        <div class="dock__in">
          <div v-if="nothingReceived" class="dock__help" role="status">
            <p>
              <strong>Aucun fichier reçu pour l’instant.</strong> Une photo stockée sur iCloud peut mettre du temps à arriver :
              ouvre-la d’abord dans l’appli Photos. Si rien ne s’ouvre, essaie un autre navigateur (Safari sur iPhone).
            </p>
            <button type="button" aria-label="Fermer" @click="nothingReceived = false"><X :size="18" aria-hidden="true" /></button>
          </div>
          <p v-else-if="note" class="dock__note pop" role="status">{{ note }}</p>
          <div class="dock__row">
            <template v-if="onlyFiles && !everyType && canSendFiles">
              <PlayerFilePicker
                :accept="accept" :multiple="room > 1"
                @pick="pick" @cancel="nothingReceived = true" @noresponse="nothingReceived = true"
              >
                {{ pickLabel }}
              </PlayerFilePicker>
              <PlayerFilePicker
                v-if="cameraButton" accept="image/*" variant="icon" camera
                @pick="pick" @cancel="nothingReceived = true" @noresponse="nothingReceived = true"
              >
                <Camera :size="24" aria-hidden="true" /><span class="visually-hidden">Prendre une photo</span>
              </PlayerFilePicker>
            </template>
            <AppButton v-else-if="hasDraftSheet && !closed" size="lg" block @click="answerNow">
              {{ progress.missing.length ? 'Continuer la réponse' : 'Répondre' }}
            </AppButton>
            <AppButton v-else :to="backUrl" size="lg" block>Retour aux missions</AppButton>
          </div>
        </div>
      </div>

      <!-- Trop de fichiers choisis : tous affichés, rien ne part tant que le compte n'est pas bon -->
      <PlayerDialog
        :open="queue.held.value.length > 0"
        :label="queue.held.value.length > room ? 'Trop de fichiers' : 'Le compte est bon'"
        :hint="`Tu en as choisi ${queue.held.value.length}, il reste ${countOf(room, 'place')} pour ton équipe.`"
        @close="queue.held.value.forEach(f => queue.drop(f.id))"
      >
        <ul class="held">
          <li v-for="f in queue.held.value" :key="f.id">
            <img v-if="f.kind === 'photo'" :src="f.previewUrl" alt="">
            <video v-else :src="`${f.previewUrl}#t=0.1`" muted playsinline preload="metadata" />
            <button type="button" aria-label="Retirer" @click="queue.drop(f.id)"><X :size="18" aria-hidden="true" /></button>
          </li>
        </ul>
        <AppButton size="lg" block :disabled="queue.held.value.length > room" @click="queue.release()">
          {{ queue.held.value.length > room ? `Retires-en ${queue.held.value.length - room}` : 'Envoyer' }}
        </AppButton>
      </PlayerDialog>

      <PlayerMediaView
        :open="!!(openItem || openQueued)" :mission="mission" :item="openItem" :queued="openQueued" :url="openUrl"
        :accept="accept" :multiple="room > 1" :can-send="canSendFiles && (onlyFiles || everyType)" :removable="removable" :removing="removeBusy"
        :error="removeError"
        @close="opened = null" @pick="pick" @retry="queue.retry(opened!)" @drop="dropOpened" @remove="removing = openItem"
      />

      <PlayerAnswerSheet
        v-if="hasDraftSheet || everyType" :open="answering" :only="part" :mission="mission" :game-id="game.id" :team-id="me.team_id"
        :blocked="closed && `${closed.title}. ${closed.text}`" :files-left="filesLeft"
        :sent-hashes="files.flatMap(i => i.media?.file_hash ?? [])" :attempts="attempts"
        @close="answering = false" @submitted="onSubmitted"
      />

      <PlayerDialog
        v-if="everyType" :open="choosing" label="Répondre"
        :hint="`Il faut ${types.length === 2 ? 'les deux' : `les ${types.length}`} réponses pour cette mission.`" @close="choosing = false"
      >
        <ul class="ways">
          <li v-for="w in ways" :key="w.type">
            <component
              :is="w.open && (w.type === 'photo' || w.type === 'video') ? PlayerFilePicker : w.open ? 'button' : 'div'"
              v-bind="w.open && (w.type === 'photo' || w.type === 'video')
                ? { accept: `${w.type === 'photo' ? 'image' : 'video'}/*`, multiple: room > 1 && repeatable, variant: 'row', onPick: pickFromList }
                : w.open ? { type: 'button', onClick: () => answerPart(w.type as 'text' | 'gps') } : {}"
              class="way press"
            >
              <span class="way__icon"><component :is="w.icon" :size="22" aria-hidden="true" /></span>
              <span class="way__text"><strong>{{ w.name }}</strong><span class="muted">{{ w.state }}</span></span>
              <Check v-if="w.sent" :size="22" :stroke-width="2.6" aria-label="Envoyé" />
              <ChevronRight v-else-if="w.open" :size="20" aria-hidden="true" />
            </component>
          </li>
        </ul>
      </PlayerDialog>

      <PlayerDialog :open="!!removing" :label="shownWords.title" :hint="shownWords.hint" @close="removing = null">
        <div class="confirm">
          <AppButton size="lg" block class="btn--stop" :loading="removeBusy" @click="confirmRemove">Supprimer</AppButton>
          <AppButton variant="outline" block :disabled="removeBusy" @click="removing = null">Garder</AppButton>
        </div>
      </PlayerDialog>
    </template>
  </main>
</template>

<style scoped>
.back {
  position: fixed;
  top: calc(16px + env(safe-area-inset-top, 0px));
  right: 0;
  left: 0;
  z-index: 20;
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  max-width: 600px;
  margin: 0 auto;
  padding: 0 16px;
  pointer-events: none;
}

.back .pill {
  pointer-events: auto;
}

.back__time {
  flex: none;
  padding: 11px 16px;
  border-radius: 22px;
  background: var(--color-secondary);
  box-shadow: var(--shadow-float);
  color: var(--color-on-secondary);
  font-size: 0.9375rem;
  font-weight: 700;
}

.missing {
  padding-top: 96px;
}

.hero {
  display: block;
  width: 100%;
  max-width: 600px;
  margin: 0 auto;
  aspect-ratio: 3 / 2;
  object-fit: cover;
}

.body {
  position: relative;
  flex: 1;
  margin-top: -26px;
  padding-top: 26px;
  padding-bottom: calc(110px + env(safe-area-inset-bottom, 0px));
  border-radius: 26px 26px 0 0;
  background: var(--color-bg);
}

.body--plain {
  margin-top: 0;
  padding-top: calc(80px + env(safe-area-inset-top, 0px));
  background: none;
}

.title {
  overflow-wrap: anywhere;
  font-size: 1.9375rem;
  line-height: 1.1;
}

.lead {
  color: var(--color-text-muted);
}

.description,
.know p,
.state__quote {
  overflow-wrap: anywhere;
  white-space: pre-line;
}

.description {
  font-size: 1.0625rem;
}

.know {
  padding: 13px 16px;
  border-radius: 16px;
  background: var(--well-soft);
  box-shadow: inset 0 1px 2px rgba(40, 36, 30, .12);
}

.know strong {
  font-weight: 600;
}

.facts {
  display: flex;
  flex-wrap: wrap;
  gap: 12px 32px;
  margin: 0;
}

.facts dd {
  margin: 0;
  font-size: 1.1875rem;
  font-weight: 700;
}

.facts dt {
  font-size: 0.875rem;
}

.facts div {
  display: flex;
  flex-direction: column;
}

.bonus {
  display: flex;
  flex-direction: column;
  gap: 4px;
  padding: 14px 18px;
}

.bonus__head {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  gap: 12px;
}

.bonus h2,
.state h2 {
  font-size: 1.3125rem;
}

.bonus__head strong {
  font-size: 1.1875rem;
  white-space: nowrap;
}

.bonus__state {
  display: flex;
  align-items: center;
  gap: 6px;
  margin-top: 4px;
  color: var(--status-pending-fg);
  font-weight: 600;
}

.bonus__state.is-got {
  color: var(--status-validated-fg);
}

.state {
  display: flex;
  gap: 14px;
  padding: 16px 18px;
}

.state > div {
  flex: 1;
  min-width: 0;
}

.state__quote {
  margin-top: 10px;
}

.state__remove {
  min-height: 44px;
  margin: 2px 0 -10px -4px;
  padding: 0 4px;
  border: 0;
  background: none;
  color: var(--status-refused-fg);
  font-weight: 600;
}

.photos {
  display: flex;
  flex-direction: column;
  gap: 10px;
  padding-top: 16px;
  border-top: 1px solid color-mix(in srgb, var(--color-text) 15%, var(--color-bg));
}

.photos__head {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
}

.photos__head h2 {
  font-size: 1.4375rem;
}

.counter {
  font-size: 1.1875rem;
}

.dock {
  position: fixed;
  right: 0;
  bottom: 0;
  left: 0;
  z-index: 10;
  padding: 0 20px calc(22px + env(safe-area-inset-bottom, 0px));
  pointer-events: none;
}

.dock__in {
  display: flex;
  flex-direction: column;
  gap: 10px;
  max-width: 560px;
  margin: 0 auto;
}

.dock__row {
  display: flex;
  gap: 10px;
  pointer-events: auto;
}

.dock__note {
  align-self: center;
  padding: 9px 16px;
  border-radius: 20px;
  background: var(--color-surface);
  box-shadow: var(--shadow-float);
  font-size: 0.9375rem;
  font-weight: 600;
}

.dock__help {
  display: flex;
  gap: 6px;
  padding: 14px 8px 14px 16px;
  border-radius: 20px;
  background: var(--color-surface);
  box-shadow: var(--shadow-float);
  font-size: 0.9375rem;
  pointer-events: auto;
}

.dock__help button {
  display: grid;
  flex: none;
  place-items: center;
  width: 44px;
  height: 44px;
  margin-top: -10px;
  padding: 0;
  border: 0;
  background: none;
}

.held {
  display: grid;
  grid-template-columns: repeat(3, 1fr);
  gap: 10px;
  margin: 0;
  padding: 0;
  list-style: none;
}

.held li {
  position: relative;
  aspect-ratio: 1;
}

.held img,
.held video {
  width: 100%;
  height: 100%;
  object-fit: cover;
}

.held button {
  position: absolute;
  top: 4px;
  right: 4px;
  display: grid;
  place-items: center;
  width: 40px;
  height: 40px;
  padding: 0;
  border: 0;
  border-radius: 50%;
  background: var(--color-text);
  color: var(--color-bg);
}

.missing-part {
  color: var(--status-todo-fg);
  font-weight: 600;
}

.ways {
  display: flex;
  flex-direction: column;
  gap: 10px;
  margin: 0;
  padding: 0;
  list-style: none;
}

.way {
  display: flex;
  align-items: center;
  justify-content: flex-start;
  gap: 16px;
  width: 100%;
  min-height: 70px;
  padding: 12px 16px;
  border: 0;
  border-radius: var(--card-radius);
  background: var(--color-surface);
  box-shadow: var(--card-shadow);
  text-align: left;
}

.way__icon {
  display: grid;
  flex: none;
  place-items: center;
  width: 46px;
  height: 46px;
  border-radius: 14px;
  background: var(--color-bg);
}

.way__text {
  display: flex;
  flex: 1;
  flex-direction: column;
}

.way__text strong {
  font-size: 1.125rem;
  font-weight: 600;
}

.confirm {
  display: flex;
  flex-direction: column;
  gap: 10px;
}
</style>
