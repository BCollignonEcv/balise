<script setup lang="ts">
import { Check, ChevronLeft, ChevronRight, Copy, Minus, PackageCheck, Plus, Trash2, X } from '@lucide/vue'
import type { AnswerItem } from '~/types/database'
import type { MissionWithSecret } from '~/composables/useAdminReview'

/** Un envoi en grand, à corriger au clavier ou au doigt. Se ferme avec Échap. */
const props = defineProps<{
  mission: MissionWithSecret
  teamName: string
  teamColor: string
  items: AnswerItem[]
  urls: Record<string, string>
  /** Numéro de doublon des photos signalées. */
  duplicates: Map<string, number>
  /** Fois où un envoi peut compter (0 : une seule). */
  maxTimes: (item: AnswerItem) => number
  /** Bonus déjà donnés à l'équipe sur la mission, et maximum. */
  bonusCount: number
  bonusMax: number
  /** L'équipe a déjà une réponse validée : le bonus s'applique tout de suite. */
  hasValidated: boolean
}>()

const emit = defineEmits<{
  accept: [item: AnswerItem, times?: number, bonus?: number]
  bonus: [count: number]
  /** Plus de validations que la mission n'en permet. */
  limit: []
  /** Envoi déjà validé : change le nombre de fois qu'il compte. */
  times: [item: AnswerItem, times: number]
  refuse: [item: AnswerItem]
  remove: [item: AnswerItem]
  compare: [item: AnswerItem]
  /** Raison rapide au clavier, pour le dernier refus. */
  reason: [index: number]
  close: []
}>()

const currentId = defineModel<string | null>('current', { required: true })

const index = computed(() => props.items.findIndex(i => i.id === currentId.value))
const item = computed(() => props.items[index.value] ?? null)
const url = computed(() => (item.value?.media ? props.urls[item.value.media.path] : undefined))
const left = computed(() => props.items.filter(i => i.status === 'pending').length)

/* ---- Compter plusieurs fois : choisi avant de valider, ou changé après ---- */
const chosen = ref(1)
watch(currentId, () => (chosen.value = 1))
const limit = computed(() => (item.value ? props.maxTimes(item.value) : 0))
const times = computed(() => (item.value?.status === 'validated' ? item.value.weight : Math.min(chosen.value, Math.max(1, limit.value))))
function changeTimes(delta: number) {
  const next = times.value + delta
  if (!item.value || next < 1) return
  if (next > limit.value) return emit('limit')
  if (item.value.status === 'validated') emit('times', item.value, next)
  else chosen.value = next
}
function accept() {
  if (item.value) emit('accept', item.value, limit.value > 1 ? times.value : undefined, props.hasValidated ? undefined : wantedBonus.value || undefined)
}

/* ---- Bonus de l'équipe : donné tout de suite, ou avec la première validation ---- */
const wantedBonus = ref(0)
const bonus = computed(() => (props.hasValidated ? props.bonusCount : wantedBonus.value))
function changeBonus(count: number) {
  if (count < 0 || count > props.bonusMax) return
  if (props.hasValidated) emit('bonus', count)
  else wantedBonus.value = count
}
watch(() => props.hasValidated, () => (wantedBonus.value = 0))

const target = computed(() => {
  const s = props.mission.secret
  return s?.target_lat != null && s.target_lng != null && s.radius_m != null
    ? { lat: s.target_lat, lng: s.target_lng, radius: s.radius_m }
    : null
})

const STATUS_TEXT = { pending: 'à corriger', validated: 'validé', refused: 'refusé' }

const dialog = ref<HTMLDialogElement | null>(null)
onMounted(() => {
  dialog.value?.showModal()
  dialog.value?.focus() // et non le premier bouton, la corbeille
  // Sur la page entière : un bouton qui disparaît emporte le focus, et les touches avec lui.
  window.addEventListener('keydown', onKey)
})
onBeforeUnmount(() => window.removeEventListener('keydown', onKey))

// L'équipe a retiré l'envoi affiché, ou il vient d'être supprimé.
watch(item, (value) => {
  if (value) return
  const first = props.items.find(i => i.status === 'pending') ?? props.items[0]
  if (first) currentId.value = first.id
  else emit('close')
})

function go(delta: number) {
  const n = props.items.length
  if (n) currentId.value = props.items[(index.value + delta + n) % n]!.id
}

function onKey(event: KeyboardEvent) {
  if (event.ctrlKey || event.metaKey || event.altKey || !item.value) return
  const key = event.key.toLowerCase()
  if (key === 'v') accept()
  else if (key === '+' || key === '=') changeTimes(1)
  else if (key === '-') changeTimes(-1)
  else if (key === 'b' && props.mission.bonus_label) changeBonus(bonus.value < props.bonusMax ? bonus.value + 1 : 0)
  else if (key === 'r') emit('refuse', item.value)
  // Position de la touche : sur un clavier français, les chiffres demandent la touche Maj
  else if (/^(Digit|Numpad)[1-3]$/.test(event.code)) emit('reason', +event.code.slice(-1) - 1)
  else if (key === 'arrowleft') go(-1)
  else if (key === 'arrowright') go(1)
  else return
  event.preventDefault()
}

/** Photo suivante chargée d'avance, pour un passage immédiat. */
const preload = computed(() => {
  const following = props.items.slice(index.value + 1).find(i => i.kind === 'photo' && i.status === 'pending')
  return following?.media ? props.urls[following.media.path] : undefined
})
</script>

<template>
  <dialog ref="dialog" class="viewer" tabindex="-1" :aria-label="`Correction, ${mission.title}, ${teamName}`" @close="emit('close')">
    <div class="viewer__stage">
      <img v-if="item?.kind === 'photo' && url" :key="item.id" class="viewer__media viewer__media--photo" :src="url" :alt="`Envoi ${index + 1} de ${teamName}`" @click="dialog?.close()">
      <video v-else-if="item?.kind === 'video' && url" :key="item.id" class="viewer__media" :src="url" controls playsinline autoplay muted />
      <p v-else-if="item?.kind === 'text'" class="viewer__text">« {{ item.text_answer }} »</p>
      <div v-else-if="item?.kind === 'gps'" :key="item.id" class="viewer__map">
        <AdminGpsMap :lat="item.lat!" :lng="item.lng!" :accuracy="item.accuracy_m" :target="target" :distance="item.distance_m" />
      </div>
      <p v-else-if="item?.kind === 'manual'" class="viewer__text"><PackageCheck :size="32" aria-hidden="true" /> Validée sans envoi</p>
      <p v-else>Chargement…</p>
    </div>
    <img v-if="preload" class="viewer__preload" :src="preload" alt="" aria-hidden="true">

    <!-- Colonne fixe : les boutons restent au même endroit d'une photo à l'autre -->
    <aside class="viewer__side" aria-label="Correction">
      <header class="viewer__head">
        <div class="viewer__info">
          <strong role="status">{{ left ? `${left} à corriger` : 'Tout est corrigé' }}</strong>
          <p v-if="item" class="viewer__meta"><AdminTeamDot :color="teamColor" /> <span>{{ teamName }}, {{ index + 1 }} sur {{ items.length }}</span></p>
        </div>
        <button type="button" class="square" title="Fermer" aria-label="Fermer" @click="dialog?.close()"><X :size="19" aria-hidden="true" /></button>
      </header>

      <div v-if="item" class="viewer__actions">
        <button type="button" class="big big--yes" :class="{ 'is-set': item.status === 'validated' }" :aria-pressed="item.status === 'validated'" title="Touche V" @click="accept">
          <span>{{ item.status === 'validated' ? 'Validée' : 'Valider' }}<template v-if="times > 1"> ×{{ times }}</template></span>
          <span class="big__icon"><Check :size="21" :stroke-width="2.6" aria-hidden="true" /></span>
        </button>
        <div v-if="mission.max_validations > 1" class="times" role="group" aria-label="Nombre de fois que la photo compte">
          <span>Compte pour</span>
          <button type="button" class="times__btn" title="Touche −" aria-label="Une fois de moins" :disabled="times <= 1" @click="changeTimes(-1)"><Minus :size="19" aria-hidden="true" /></button>
          <strong role="status">{{ times }}</strong>
          <button type="button" class="times__btn" title="Touche +" aria-label="Une fois de plus" @click="changeTimes(1)"><Plus :size="19" aria-hidden="true" /></button>
        </div>
        <button type="button" class="big big--no" :class="{ 'is-set': item.status === 'refused' }" :aria-pressed="item.status === 'refused'" :title="duplicates.has(item.id) ? 'Refuser, c’est un doublon (touche R)' : 'Touche R'" @click="emit('refuse', item)">
          <span>{{ item.status === 'refused' ? refusalLabel(item) : 'Refuser' }}</span>
          <span class="big__icon"><X :size="21" :stroke-width="2.6" aria-hidden="true" /></span>
        </button>
        <div v-if="mission.bonus_label" class="times" role="group" :aria-label="`Bonus : ${mission.bonus_label}`" :title="mission.bonus_label">
          <span>Bonus <strong class="times__points">+{{ mission.bonus_points }}</strong></span>
          <button v-if="bonusMax === 1" type="button" class="times__btn times__btn--check" :class="{ 'is-on': bonus > 0 }" role="switch" :aria-checked="bonus > 0" title="Touche B" aria-label="Donner le bonus" @click="changeBonus(bonus ? 0 : 1)"><Check v-if="bonus" :size="21" :stroke-width="2.6" aria-hidden="true" /></button>
          <template v-else>
            <button type="button" class="times__btn" aria-label="Un bonus de moins" :disabled="!bonus" @click="changeBonus(bonus - 1)"><Minus :size="19" aria-hidden="true" /></button>
            <strong role="status">{{ bonus }}</strong>
            <button type="button" class="times__btn" title="Touche B" aria-label="Un bonus de plus" :disabled="bonus >= bonusMax" @click="changeBonus(bonus + 1)"><Plus :size="19" aria-hidden="true" /></button>
          </template>
        </div>
        <button type="button" class="small viewer__prev" :disabled="items.length < 2" title="Flèche gauche" aria-label="Précédente" @click="go(-1)"><ChevronLeft :size="21" aria-hidden="true" /></button>
        <button type="button" class="small viewer__next" :disabled="items.length < 2" title="Flèche droite" aria-label="Suivante" @click="go(1)"><ChevronRight :size="21" aria-hidden="true" /></button>
        <button type="button" class="small small--danger viewer__delete" aria-label="Supprimer cet envoi" title="Supprimer" @click="emit('remove', item)"><Trash2 :size="19" aria-hidden="true" /></button>
      </div>

      <!-- Tout ce qui varie est en dessous, pour ne rien pousser -->
      <div v-if="item" class="viewer__more">
        <slot />
        <button v-if="duplicates.has(item.id)" type="button" class="viewer__tag" @click="emit('compare', item)">
          <Copy :size="17" aria-hidden="true" /> Doublon {{ duplicates.get(item.id) }}, comparer
        </button>
        <div class="viewer__notes">
          <p v-if="mission.bonus_label">Bonus : {{ mission.bonus_label }}</p>
          <p v-if="item.participant">Envoyé par {{ item.participant.name }} à {{ formatTime(item.created_at) }}</p>
          <p v-if="item.kind === 'text' && mission.secret?.expected_answer">Réponse attendue : « {{ mission.secret.expected_answer }} »</p>
          <p v-if="item.team_comment">Équipe : « {{ item.team_comment }} »</p>
          <p v-if="item.admin_comment">Ton message : « {{ item.admin_comment }} »</p>
        </div>
      </div>
    </aside>
  </dialog>
</template>

<style scoped>
.viewer {
  display: grid;
  grid-template: minmax(0, 1fr) / minmax(0, 1fr) 280px;
  gap: 24px;
  width: 100%;
  max-width: none;
  height: 100dvh;
  max-height: none;
  margin: 0;
  padding: 24px;
  overflow: hidden;
  border: none;
  background: #1C1B19;
  color: #FFFFFF;
  font-family: var(--font-body);
  outline: none;
}

.viewer__stage {
  position: relative;
  display: grid;
  grid-template: minmax(0, 1fr) / minmax(0, 1fr);
  place-items: center;
  min-width: 0;
  min-height: 0;
}

.viewer__media {
  position: absolute;
  inset: 0;
  max-width: 100%;
  max-height: 100%;
  margin: auto;
  border-radius: 16px;
}

.viewer__media--photo {
  cursor: zoom-out;
}

.viewer__text {
  max-width: 800px;
  max-height: 100%;
  overflow-y: auto;
  font-family: var(--font-heading);
  font-size: clamp(1.5rem, 4vw, 2.5rem);
  overflow-wrap: anywhere;
  text-align: center;
}

.viewer__map {
  width: min(100%, 900px);
  padding: 12px;
  border-radius: var(--radius-lg);
  background: var(--color-surface);
  color: var(--color-text);
}

.viewer__preload {
  position: absolute;
  width: 1px;
  height: 1px;
  opacity: 0;
}

.viewer__side {
  display: flex;
  flex-direction: column;
  gap: 24px;
  min-height: 0;
}

/* Hauteur fixe : un nom d'équipe long ne déplace pas les boutons */
.viewer__head {
  display: flex;
  flex: none;
  gap: 10px;
  height: 50px;
}

.viewer__info {
  flex: 1;
  min-width: 0;
}

.viewer__meta {
  display: flex;
  align-items: center;
  gap: 8px;
  color: #D3CFC6;
}

.viewer__meta span:last-child {
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.square {
  display: grid;
  flex: none;
  place-items: center;
  width: 44px;
  height: 44px;
  padding: 0;
  border: none;
  border-radius: 14px;
  background: #FBFAF8;
  color: #1C1B19;
}

.viewer__actions {
  display: grid;
  flex: none;
  grid-template-columns: repeat(3, 1fr);
  gap: 10px;
}

.big {
  display: flex;
  grid-column: 1 / -1;
  align-items: center;
  justify-content: space-between;
  gap: 10px;
  height: 64px;
  padding: 0 9px 0 22px;
  border: none;
  border-radius: 20px;
  font-size: 1.0625rem;
  font-weight: 600;
  white-space: nowrap;
  transition: background 0.2s;
}

.big__icon {
  display: grid;
  flex: none;
  place-items: center;
  width: 46px;
  height: 46px;
  border-radius: 14px;
  transition: background 0.2s, color 0.2s;
}

.times {
  display: flex;
  grid-column: 1 / -1;
  align-items: center;
  height: 54px;
  padding: 0 5px 0 22px;
  border-radius: 18px;
  background: #35322D;
}

.times > span {
  flex: 1;
  color: #D3CFC6;
}

.times strong {
  min-width: 34px;
  font-size: 1.125rem;
  text-align: center;
}

.times__btn {
  display: grid;
  place-items: center;
  width: 44px;
  height: 44px;
  padding: 0;
  border: none;
  border-radius: 13px;
  background: #4B473F;
  color: #FFFFFF;
}

.times .times__points {
  min-width: 0;
  color: #FFFFFF;
  font-size: 1rem;
}

.times__btn--check {
  border: 2px solid #A29D92;
  background: none;
}

.times__btn--check.is-on {
  border-color: #177A42;
  background: #177A42;
}

.times__btn:disabled {
  opacity: 0.35;
}

.big--yes {
  background: #FBFAF8;
  color: #1C1B19;
}

.big--yes .big__icon {
  background: #E7E4DD;
}

.big--no {
  background: #35322D;
  color: #FFFFFF;
}

.big--no .big__icon {
  background: #4B473F;
}

.big--yes.is-set .big__icon {
  background: #177A42;
  color: #FFFFFF;
}

.big--no.is-set .big__icon {
  background: #C0301C;
  color: #FFFFFF;
}

/* Souris seulement : au doigt, le survol resterait affiché sur la photo suivante */
@media (hover: hover) {
  .big--yes:hover .big__icon {
    background: #177A42;
    color: #FFFFFF;
  }

  .big--no:hover .big__icon {
    background: #C0301C;
    color: #FFFFFF;
  }
}

.small {
  display: grid;
  place-items: center;
  height: 52px;
  padding: 0;
  border: none;
  border-radius: 16px;
  background: #35322D;
  color: #FFFFFF;
  transition: background 0.2s;
}

.small--danger {
  color: #FF9A8A;
}

@media (hover: hover) {
  .small:hover:not(:disabled) {
    background: #4B473F;
  }

  .small--danger:hover:not(:disabled) {
    background: #C0301C;
    color: #FFFFFF;
  }
}

.small:disabled {
  opacity: 0.35;
}

.viewer__more {
  display: grid;
  align-content: start;
  gap: 16px;
  min-height: 0;
  overflow-y: auto;
}

.viewer__more :deep(.dock) {
  gap: 12px;
  width: 100%;
  margin: 0;
  padding: 16px;
  border-radius: 20px;
  background: #35322D;
  box-shadow: none;
  animation: none;
}

.viewer__more :deep(.dock__text) {
  padding: 0;
}

.viewer__more :deep(.dock__chip) {
  background: #1C1B19;
}

.viewer__more :deep(.dock__chip--none) {
  background: transparent;
}

.viewer__tag {
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 8px;
  min-height: 48px;
  margin: 1px;
  border: 1.5px solid #FFFFFF;
  border-radius: 16px;
  background: none;
  color: #FFFFFF;
  font-weight: 600;
}

.viewer__tag:hover {
  background: #45413A;
}

.viewer__notes {
  display: grid;
  gap: 6px;
  color: #D3CFC6;
  overflow-wrap: anywhere;
}

.square:focus-visible,
.big:focus-visible,
.small:focus-visible,
.times__btn:focus-visible,
.viewer__tag:focus-visible {
  outline: 3px solid var(--admin-todo);
  outline-offset: 2px;
}

.viewer__more :focus-visible {
  outline-offset: -3px;
}

/* Écran étroit : la photo sur toute la largeur, les boutons en bas, sous le pouce */
@media (max-width: 800px) {
  .viewer {
    display: flex;
    flex-direction: column;
    gap: 12px;
    padding: 12px 14px calc(14px + env(safe-area-inset-bottom, 0px));
  }

  .viewer__side {
    display: contents;
  }

  .viewer__head {
    order: 1;
  }

  .viewer__stage {
    flex: 1;
    order: 2;
    width: 100%;
  }

  .viewer__more {
    flex: none;
    order: 3;
    max-height: 34dvh;
    gap: 10px;
  }

  .viewer__more :deep(.dock) {
    padding: 12px;
  }

  .viewer__notes {
    font-size: 0.9375rem;
  }

  .viewer__actions {
    order: 4;
    grid-template-columns: repeat(6, 1fr);
    gap: 8px;
  }


  .big {
    grid-column: auto;
    order: 3;
    height: 58px;
    padding: 0 7px 0 16px;
    border-radius: 18px;
  }

  .big--no,
  .big--yes {
    grid-column: span 3;
  }

  .big--yes {
    order: 4;
  }

  .small {
    order: 2;
    grid-column: span 2;
    height: 44px;
  }
}
</style>
