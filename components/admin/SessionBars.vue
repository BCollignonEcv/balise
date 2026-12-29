<script setup lang="ts">
import { Pencil, Trash2 } from '@lucide/vue'
import type { GameSession } from '~/types/database'
import type { SessionFormValues } from '~/composables/useSessionAdmin'

/** Sessions sur la durée de la partie : glisser la barre la déplace, tirer un bord change sa durée. */
const props = defineProps<{
  sessions: GameSession[]
  startsAtMs: number
  deadlineMs: number
  /** Partie en cours : prévenir avant de fermer une session ouverte. */
  live: boolean
}>()

const emit = defineEmits<{ save: [session: GameSession, values: SessionFormValues]; remove: [session: GameSession] }>()

const MINUTE = 60_000
/** Pas du glissement et durée minimale, en minutes. */
const STEP = 5
const MIN = 15

const total = computed(() => Math.max(MIN, Math.floor((props.deadlineMs - props.startsAtMs) / MINUTE)))
/** Partie de plusieurs jours : l'heure seule ne suffit plus. */
const long = computed(() => total.value > 24 * 60)

/** Horaires en cours de changement, pas encore enregistrés. */
const draft = ref<{ id: string; start: number; end: number } | null>(null)
const startOf = (s: GameSession) => (draft.value?.id === s.id ? draft.value.start : s.start_offset_min)
const endOf = (s: GameSession) => (draft.value?.id === s.id ? draft.value.end : s.end_offset_min)
// Enregistré (ou refusé) : les horaires affichés redeviennent ceux de la base.
watch(() => props.sessions, () => {
  if (!drag) draft.value = null
})

const at = (minutes: number) => props.startsAtMs + minutes * MINUTE
const percent = (minutes: number) => Math.min(100, Math.max(0, (minutes / total.value) * 100))
const snap = (minutes: number) => Math.round(minutes / STEP) * STEP
const clamp = (value: number, min: number, max: number) => Math.min(Math.max(value, min), Math.max(min, max))

const valuesOf = (s: GameSession): SessionFormValues => ({ label: s.label, start_offset_min: s.start_offset_min, end_offset_min: s.end_offset_min })

type Edge = 'move' | 'start' | 'end'

function moved(edge: Edge, start: number, end: number, delta: number) {
  if (edge === 'move') {
    const from = clamp(snap(start + delta), 0, total.value - (end - start))
    return { start: from, end: from + end - start }
  }
  if (edge === 'start') return { start: clamp(snap(start + delta), 0, end - MIN), end }
  return { start, end: clamp(snap(end + delta), start + MIN, total.value) }
}

function commit(session: GameSession, start: number, end: number, label = session.label) {
  if (start === session.start_offset_min && end === session.end_offset_min && label === session.label) {
    draft.value = null
    return
  }
  const now = (Date.now() - props.startsAtMs) / MINUTE
  const closes = props.live
    && now >= session.start_offset_min && now < session.end_offset_min
    && !(now >= start && now < end)
  if (closes && !window.confirm(`« ${session.label} » est ouverte en ce moment. Avec ces horaires, elle se ferme tout de suite pour les équipes. Continuer ?`)) {
    draft.value = null
    return
  }
  draft.value = { id: session.id, start, end }
  emit('save', session, { label, start_offset_min: start, end_offset_min: end })
}

/* ---- Souris et doigt ---- */
let drag: { edge: Edge; x: number; start: number; end: number; width: number } | null = null

function onDown(event: PointerEvent, session: GameSession, edge: Edge) {
  if (event.button) return
  const track = (event.currentTarget as HTMLElement).closest<HTMLElement>('.track')!
  drag = { edge, x: event.clientX, start: session.start_offset_min, end: session.end_offset_min, width: track.clientWidth }
  draft.value = { id: session.id, start: drag.start, end: drag.end }
  ;(event.currentTarget as HTMLElement).setPointerCapture(event.pointerId)
}
function onMove(event: PointerEvent, session: GameSession) {
  if (!drag || draft.value?.id !== session.id) return
  const delta = ((event.clientX - drag.x) / drag.width) * total.value
  if (Math.abs(event.clientX - drag.x) < 3) return
  draft.value = { id: session.id, ...moved(drag.edge, drag.start, drag.end, delta) }
}
function onUp(session: GameSession) {
  if (!drag) return
  drag = null
  if (draft.value) commit(session, draft.value.start, draft.value.end)
}
function onCancel() {
  drag = null
  draft.value = null
}

/* ---- Clavier : flèches, enregistré après une courte pause ---- */
let timer: ReturnType<typeof setTimeout> | undefined
function onKey(event: KeyboardEvent, session: GameSession, edge: Edge) {
  const sign = event.key === 'ArrowLeft' ? -1 : event.key === 'ArrowRight' ? 1 : 0
  if (!sign) return
  event.preventDefault()
  draft.value = { id: session.id, ...moved(edge, startOf(session), endOf(session), sign * (event.shiftKey ? 60 : STEP)) }
  clearTimeout(timer)
  timer = setTimeout(() => draft.value && commit(session, draft.value.start, draft.value.end), 700)
}
onBeforeUnmount(() => clearTimeout(timer))

/* ---- Heures à la main ---- */
/** Session dont les heures sont dépliées. */
const openId = ref<string | null>(null)
watch(openId, () => (error.value = null))
const error = ref<string | null>(null)
const inputValue = (minutes: number) => {
  const local = isoToLocalInput(new Date(at(minutes)).toISOString())
  return long.value ? local : local.slice(11)
}

function onTime(event: Event, session: GameSession, edge: 'start' | 'end') {
  const input = event.target as HTMLInputElement
  error.value = null
  const reject = (message: string) => {
    error.value = message
    input.value = inputValue(edge === 'start' ? session.start_offset_min : session.end_offset_min)
  }
  if (!input.value) return reject('Indique une heure.')
  const day = isoToLocalInput(new Date(props.startsAtMs).toISOString()).slice(0, 10)
  let ms = new Date(long.value ? input.value : `${day}T${input.value}`).getTime()
  // Le champ est à la minute près, alors qu'une partie lancée à la main démarre à 14:30:45
  const from = Math.floor(props.startsAtMs / MINUTE) * MINUTE
  // Partie qui passe minuit : 00:30 est le lendemain du début
  if (!long.value && ms < from) ms += 24 * 60 * MINUTE
  const minutes = Math.max(0, Math.round((ms - from) / MINUTE))
  const start = edge === 'start' ? minutes : session.start_offset_min
  const end = edge === 'end' ? minutes : session.end_offset_min
  if (ms < from || minutes > total.value) {
    return reject(`Une session reste dans la partie : de ${label(0)} à ${label(total.value)}.`)
  }
  if (end - start < MIN) return reject(`Une session dure au moins ${MIN} minutes, et se ferme après son ouverture.`)
  commit(session, start, end)
}

function onRename(event: Event, session: GameSession) {
  const input = event.target as HTMLInputElement
  const value = input.value.trim()
  if (value) commit(session, session.start_offset_min, session.end_offset_min, value)
  else input.value = session.label
}

const label = (minutes: number) => (long.value ? formatDateTime(new Date(at(minutes)).toISOString()) : formatTime(at(minutes)))
const dayLabel = new Intl.DateTimeFormat('fr-FR', { day: 'numeric', month: 'short' })
const ticks = computed(() => [0, 1, 2, 3, 4].map((i) => {
  const ms = at((total.value / 4) * i)
  return long.value ? dayLabel.format(ms) : formatTime(ms)
}))
</script>

<template>
  <div class="bars">
    <div class="row row--head" aria-hidden="true">
      <span class="row__name">Session</span>
      <span class="ticks"><span v-for="(t, i) in ticks" :key="i">{{ t }}</span></span>
      <span />
    </div>

    <div class="row row--all">
      <span class="row__name">Fil rouge</span>
      <span class="all">Toute la partie</span>
      <span />
    </div>

    <div v-for="s in sessions" :key="s.id" class="row" role="group" :aria-label="s.label">
      <input class="input row__name" type="text" :value="s.label" aria-label="Nom de la session" @change="onRename($event, s)">
      <div class="track">
        <div
          class="bar"
          :class="{ 'is-dragging': draft?.id === s.id }"
          :style="{ left: `min(${percent(startOf(s))}%, 100% - 44px)`, width: `${percent(endOf(s)) - percent(startOf(s))}%` }"
          tabindex="0"
          role="slider"
          :title="`${label(startOf(s))} à ${label(endOf(s))}`"
          :aria-label="`Déplacer ${s.label}`"
          :aria-valuemin="0"
          :aria-valuemax="total"
          :aria-valuenow="startOf(s)"
          :aria-valuetext="`de ${label(startOf(s))} à ${label(endOf(s))}`"
          @pointerdown.self="onDown($event, s, 'move')"
          @pointermove="onMove($event, s)"
          @pointerup="onUp(s)"
          @pointercancel="onCancel"
          @keydown.self="onKey($event, s, 'move')"
        >
          <span
            v-for="edge in (['start', 'end'] as const)"
            :key="edge"
            class="bar__edge"
            :class="`bar__edge--${edge}`"
            tabindex="0"
            role="slider"
            :aria-label="edge === 'start' ? `Ouverture de ${s.label}` : `Fermeture de ${s.label}`"
            :aria-valuemin="0"
            :aria-valuemax="total"
            :aria-valuenow="edge === 'start' ? startOf(s) : endOf(s)"
            :aria-valuetext="label(edge === 'start' ? startOf(s) : endOf(s))"
            @pointerdown.stop="onDown($event, s, edge)"
            @keydown.stop="onKey($event, s, edge)"
          />
          <span class="bar__text">
            <span class="bar__hours">{{ long ? formatOffset(endOf(s) - startOf(s)) : `${label(startOf(s))} à ${label(endOf(s))}` }}</span>
            <span class="bar__length">{{ formatOffset(endOf(s) - startOf(s)) }}</span>
          </span>
        </div>
      </div>
      <button
        type="button"
        class="row__edit"
        :class="{ 'is-open': openId === s.id }"
        title="Modifier les heures"
        :aria-label="`Modifier les heures de ${s.label}`"
        :aria-expanded="openId === s.id"
        @click="openId = openId === s.id ? null : s.id"
      >
        <Pencil :size="17" aria-hidden="true" />
      </button>

      <div v-if="openId === s.id" class="hours">
        <label class="hours__field">
          <span>Ouverture</span>
          <input class="input" :type="long ? 'datetime-local' : 'time'" :value="inputValue(startOf(s))" @change="onTime($event, s, 'start')">
        </label>
        <label class="hours__field">
          <span>Fermeture</span>
          <input class="input" :type="long ? 'datetime-local' : 'time'" :value="inputValue(endOf(s))" @change="onTime($event, s, 'end')">
        </label>
        <label v-if="s.show_name !== undefined" class="hours__show" title="Sinon, les équipes voient « Étape 1 », « Étape 2 »…">
          <input type="checkbox" :checked="s.show_name" @change="emit('save', s, { ...valuesOf(s), show_name: ($event.target as HTMLInputElement).checked })">
          <span>Montrer son nom avant l’ouverture</span>
        </label>
        <button type="button" class="hours__delete" title="Supprimer la session" :aria-label="`Supprimer ${s.label}`" @click="emit('remove', s)"><Trash2 :size="18" aria-hidden="true" /></button>
        <p v-if="error" class="form-error hours__error" role="alert">{{ error }}</p>
      </div>
    </div>
  </div>
</template>

<style scoped>
.bars {
  container-type: inline-size;
  display: grid;
  gap: 10px;
}

.row {
  display: grid;
  grid-template-columns: 150px minmax(0, 1fr) 44px;
  align-items: center;
  gap: 10px;
}

.row--head,
.ticks {
  color: var(--color-text-muted);
  font-size: 0.8125rem;
}

.ticks {
  display: flex;
  justify-content: space-between;
}

.row .input {
  min-width: 0;
  padding: 0 8px;
}

.track {
  position: relative;
  height: 44px;
  border-radius: 11px;
  background: var(--color-border);
}

.bar {
  position: absolute;
  top: 0;
  bottom: 0;
  min-width: 44px;
  container-type: inline-size;
  border-radius: 11px;
  background: #1C1B19;
  color: #FFFFFF;
  cursor: grab;
  touch-action: none;
  user-select: none;
}

.bar.is-dragging {
  cursor: grabbing;
}

.bar__text {
  position: absolute;
  inset: 0;
  display: grid;
  place-items: center;
  overflow: hidden;
  font-weight: 600;
  white-space: nowrap;
  pointer-events: none;
}

.bar__length {
  display: none;
}

/* Barre plus courte : la durée à la place des heures, puis rien */
@container (max-width: 140px) {
  .bar__hours {
    display: none;
  }

  .bar__length {
    display: inline;
  }
}

.bar__edge {
  position: absolute;
  top: 0;
  bottom: 0;
  z-index: 1;
  width: 16px;
  cursor: ew-resize;
  touch-action: none;
}

.bar__edge--start {
  left: 0;
}

.bar__edge--end {
  right: 0;
}

.bar__edge::after {
  position: absolute;
  top: 14px;
  bottom: 14px;
  left: 7px;
  width: 3px;
  border-radius: 2px;
  background: #FFFFFF;
  content: '';
}

@container (max-width: 84px) {
  .bar__text {
    display: none;
  }

  .bar__edge {
    width: 12px;
  }

  .bar__edge::after {
    left: 5px;
    width: 2px;
  }
}

.bar:focus-visible,
.bar__edge:focus-visible {
  outline: 3px solid var(--admin-todo);
  outline-offset: 2px;
}

.row__edit {
  display: grid;
  place-items: center;
  width: 44px;
  height: 44px;
  padding: 0;
  border: none;
  border-radius: 11px;
  background: #EFECE5;
  color: var(--color-text);
  transition: background 0.15s, color 0.15s;
}

.row__edit:hover,
.row__edit.is-open {
  background: #1C1B19;
  color: #FFFFFF;
}

.hours {
  display: grid;
  grid-template-columns: minmax(0, 1fr) minmax(0, 1fr) 44px;
  grid-column: 2 / -1;
  align-items: end;
  gap: 10px;
  padding-bottom: 8px;
}

.hours__field {
  display: grid;
  gap: 4px;
  color: var(--color-text-muted);
  font-size: 0.875rem;
}

.hours__field .input {
  width: 100%;
  color: var(--color-text);
}

.hours__show {
  display: flex;
  grid-column: 1 / -1;
  order: 1;
  align-items: center;
  gap: 10px;
  min-height: 36px;
  font-size: 0.9375rem;
  cursor: pointer;
}

.hours__show input {
  width: 20px;
  height: 20px;
  margin: 0;
  accent-color: #1C1B19;
}

.hours__delete {
  display: grid;
  place-items: center;
  height: 44px;
  padding: 0;
  border: none;
  border-radius: 11px;
  background: #EFECE5;
  color: var(--status-refused-fg);
}

.hours__delete:hover {
  background: var(--status-refused-fg);
  color: #FFFFFF;
}

.hours__error {
  grid-column: 1 / -1;
}

.row--all .row__name {
  padding-left: 9px;
  font-weight: 600;
}

.all {
  padding: 4px;
  border: 1px solid var(--control-border);
  border-radius: 9px;
  text-align: center;
}

/* Téléphone : le nom et le crayon au-dessus, la barre sur toute la largeur */
@container (max-width: 480px) {
  .row {
    grid-template-columns: minmax(0, 1fr) 44px;
    gap: 8px 10px;
  }

  .row__name {
    grid-row: 1;
  }

  .row__edit {
    grid-row: 1;
    grid-column: 2;
  }

  .track,
  .ticks,
  .all,
  .hours {
    grid-column: 1 / -1;
  }

  .row--head .row__name {
    display: none;
  }

  .row:not(.row--head) + .row {
    padding-top: 10px;
    border-top: 1px solid var(--color-border);
  }
}
</style>
