<script setup lang="ts">
import { Check, Copy, Maximize2, Minus, PackageCheck, Play, Plus, Trash2 } from '@lucide/vue'
import type { AnswerItem } from '~/types/database'

/** Un envoi dans la grille de correction. */
const props = defineProps<{
  item: AnswerItem
  url?: string
  /** Numéro lu par les lecteurs d'écran : il n'est pas affiché. */
  position: number
  mode: 'single' | 'batch'
  selected: boolean
  /** Bonne réponse, rappelée sur un texte. */
  expected?: string | null
  /** Numéro du doublon possible. */
  duplicate?: number
  /** Fois où l'envoi peut compter (0 : une seule, rien à régler). */
  maxTimes: number
}>()

const emit = defineEmits<{
  open: []
  toggle: []
  accept: []
  refuse: []
  remove: []
  compare: []
  times: [times: number]
}>()

const KIND = { photo: 'photo', video: 'vidéo', text: 'texte', gps: 'position', manual: 'validation sans envoi' }
const STATUS = { pending: 'à corriger', validated: 'validé', refused: 'refusé' }

const name = computed(() => `${KIND[props.item.kind]} ${props.position}`)
const label = computed(() =>
  `${props.mode === 'batch' ? 'Sélectionner' : 'Agrandir'} ${name.value}, ${STATUS[props.item.status]}${props.duplicate ? ', doublon possible' : ''}`)

function onClick() {
  if (props.mode === 'batch') emit('toggle')
  else emit('open')
}
</script>

<template>
  <li class="tile" :class="[`tile--${item.status}`, { 'is-selected': selected, 'tile--single': mode === 'single' }]">
    <button
      type="button"
      class="tile__open"
      :aria-label="label"
      :aria-pressed="mode === 'batch' ? selected : undefined"
      @click="onClick"
      @dblclick="mode === 'batch' && emit('open')"
    >
      <span class="tile__pic">
        <img v-if="item.kind === 'photo' && url" :src="url" alt="" loading="lazy">
        <template v-else-if="item.kind === 'video' && url">
          <video :src="`${url}#t=0.1`" muted playsinline preload="metadata" />
          <Play class="tile__play" :size="34" aria-hidden="true" />
        </template>
        <span v-else-if="item.kind === 'text'" class="tile__text">« {{ item.text_answer }} »<small v-if="expected">Attendu : {{ expected }}</small></span>
        <span v-else-if="item.kind === 'gps'" class="tile__text">
          Position
          <small v-if="item.distance_m != null">à {{ Math.round(item.distance_m) }} m de la cible</small>
          <small v-else-if="item.accuracy_m">précise à {{ Math.round(item.accuracy_m) }} m</small>
        </span>
        <span v-else-if="item.kind === 'manual'" class="tile__text"><PackageCheck :size="26" aria-hidden="true" /> Sans envoi</span>
      </span>
    </button>

    <span v-if="mode === 'batch'" class="tile__check" aria-hidden="true"><Check v-if="selected" :size="16" :stroke-width="3" /></span>
    <button v-if="duplicate" type="button" class="tile__tag" title="Comparer" :aria-label="`Doublon ${duplicate}, comparer ${name}`" @click="emit('compare')">
      <Copy :size="15" aria-hidden="true" /> Doublon {{ duplicate }}
    </button>

    <button v-if="mode === 'single'" type="button" class="tile__bin" title="Supprimer" :aria-label="`Supprimer ${name}`" @click="emit('remove')">
      <Trash2 :size="19" aria-hidden="true" />
    </button>
    <button v-else type="button" class="tile__bin tile__zoom" title="Agrandir" :aria-label="`Agrandir ${name}`" @click="emit('open')">
      <Maximize2 :size="18" aria-hidden="true" />
    </button>
    <div class="tile__stack">
    <!-- Mission répétable : une même photo peut valoir plusieurs validations -->
    <div v-if="mode === 'single' && maxTimes > 0 && item.status === 'validated'" class="tile__times" role="group" :aria-label="`${name} compte ${item.weight} fois`">
      <button type="button" title="Compter une fois de moins" aria-label="Compter une fois de moins" :disabled="item.weight <= 1" @click="emit('times', item.weight - 1)"><Minus :size="17" aria-hidden="true" /></button>
      <span role="status">×{{ item.weight }}</span>
      <button type="button" title="Compter une fois de plus" aria-label="Compter une fois de plus" @click="emit('times', item.weight + 1)"><Plus :size="17" aria-hidden="true" /></button>
    </div>
    <AdminReviewDecision
      class="tile__decision"
      :item="item"
      :duplicate="!!duplicate"
      :readonly="mode === 'batch'"
      @accept="emit('accept')"
      @refuse="emit('refuse')"
    />
    </div>
  </li>
</template>

<style scoped>
.tile {
  position: relative;
  container: vignette / inline-size;
  aspect-ratio: 4 / 3;
  overflow: hidden; /* cache les boutons qui attendent à droite */
  border-radius: 14px;
  background: #FBFAF8;
  box-shadow: 0 1px 3px rgba(40, 36, 30, .2);
}

.tile--pending {
  box-shadow: 0 0 0 3px var(--admin-todo);
}

.tile.is-selected {
  box-shadow: 0 0 0 4px #1C1B19;
}

.tile__open {
  position: absolute;
  inset: 0;
  width: 100%;
  padding: 0;
  overflow: hidden;
  border: none;
  background: none;
  color: var(--color-text);
  cursor: pointer;
}

.tile--single .tile__open {
  cursor: zoom-in;
}

.tile__open:focus-visible {
  outline: none;
}

.tile:has(.tile__open:focus-visible) {
  outline: 3px solid var(--color-text);
  outline-offset: 5px;
}

.tile__pic {
  position: absolute;
  inset: 0;
  display: grid;
  place-items: center;
  overflow: hidden;
  transition: transform 0.25s cubic-bezier(.2, .8, .2, 1);
}

.is-selected .tile__pic {
  border-radius: 10px;
  transform: scale(.92);
}

.tile__pic img,
.tile__pic video {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  object-fit: cover;
  transition: transform 0.45s cubic-bezier(.2, .8, .2, 1);
}

.tile--single:hover .tile__pic img {
  transform: scale(1.03);
}

.tile__play {
  position: absolute;
  padding: 7px;
  border-radius: 50%;
  background: #1C1B19;
  color: #FFFFFF;
}

.tile__text {
  display: grid;
  justify-items: center;
  gap: 6px;
  max-height: 100%;
  padding: 12px 12px 56px;
  overflow: hidden;
  font-family: var(--font-heading);
  font-size: 1.25rem;
  overflow-wrap: anywhere;
}

.tile__text small {
  color: var(--color-text-muted);
  font-family: var(--font-body);
  font-size: 0.875rem;
}

.tile__check {
  position: absolute;
  top: 16px;
  left: 16px;
  display: grid;
  place-items: center;
  width: 28px;
  height: 28px;
  border: 2px solid #FFFFFF;
  border-radius: 50%;
  background: rgba(28, 27, 25, .3);
  box-shadow: 0 1px 4px rgba(0, 0, 0, .45);
  color: #FFFFFF;
  pointer-events: none;
}

.is-selected .tile__check {
  background: #1C1B19;
}

.tile__tag {
  position: absolute;
  top: 12px;
  left: 12px;
  display: flex;
  align-items: center;
  gap: 6px;
  height: 34px;
  padding: 0 12px 0 9px;
  border: none;
  border-radius: 11px;
  background: #1C1B19;
  box-shadow: 0 0 0 1.5px #FFFFFF;
  color: #FFFFFF;
  font-size: 0.875rem;
  font-weight: 600;
  white-space: nowrap;
}

.tile__check + .tile__tag {
  left: 52px;
}

.tile__bin {
  position: absolute;
  top: 12px;
  right: 12px;
  display: grid;
  place-items: center;
  width: 44px;
  height: 44px;
  padding: 0;
  border: none;
  border-radius: 14px;
  background: #FBFAF8;
  box-shadow: 0 4px 12px -4px rgba(0, 0, 0, .5);
  color: #A3271B;
}

/* Le compteur prend la largeur des deux boutons du dessous, sans jamais l'agrandir */
.tile__stack {
  position: absolute;
  right: 12px;
  bottom: 12px;
  display: grid;
  gap: 8px;
  pointer-events: none;
}

.tile__times {
  display: flex;
  align-items: center;
  width: 0;
  min-width: 100%;
  border-radius: 14px;
  background: #FBFAF8;
  box-shadow: 0 6px 16px -6px rgba(0, 0, 0, .6);
  color: #1C1B19;
  font-weight: 700;
}

.tile__times span {
  flex: 1;
  text-align: center;
}

.tile__times button {
  display: grid;
  place-items: center;
  flex: 0 1 38px;
  min-width: 0;
  height: 42px;
  padding: 0;
  border: none;
  border-radius: 14px;
  background: none;
  color: inherit;
  transition: background 0.15s, color 0.15s;
}

.tile__times button:hover:not(:disabled) {
  background: #1C1B19;
  color: #FFFFFF;
}

.tile__times button:disabled {
  opacity: 0.3;
}

.tile__bin svg {
  transition: scale 0.25s cubic-bezier(.2, .8, .2, 1);
}

.tile__bin:hover {
  background: #C0301C;
  color: #FFFFFF;
}

.tile__zoom {
  color: #1C1B19;
}

.tile__zoom:hover {
  background: #1C1B19;
}

.tile__bin:hover svg {
  scale: 1.2;
}

.tile__decision {
  justify-content: flex-end;
}

/* Les boutons glissent depuis la droite, au survol ou au clavier ; l'état, lui, reste visible */
.tile__bin,
.tile__times,
.tile__decision :deep(button) {
  translate: 240px 0;
  pointer-events: none;
  transition: translate 0.28s cubic-bezier(.2, .8, .2, 1), background 0.2s, color 0.2s;
}

/* « Refuser » suit « Valider » de peu */
.tile:hover .tile__decision :deep(button:first-child) {
  transition-delay: 0.04s, 0s, 0s;
}

.tile:hover .tile__bin,
.tile:hover .tile__times,
.tile:hover .tile__decision :deep(button),
.tile:has(:focus-visible) .tile__bin,
.tile:has(:focus-visible) .tile__times,
.tile:has(:focus-visible) .tile__decision :deep(button) {
  translate: 0 0;
  pointer-events: auto;
}

.tile__tag:focus-visible,
.tile__bin:focus-visible,
.tile__times button:focus-visible {
  outline: 3px solid var(--admin-todo);
  outline-offset: 2px;
}

@container vignette (max-width: 200px) {
  .tile__tag {
    top: 8px;
    left: 8px;
    padding: 0 9px 0 7px;
  }

  .tile__check {
    top: 10px;
    left: 10px;
  }

  .tile__bin {
    top: 6px;
    right: 6px;
    width: 36px;
    height: 36px;
    border-radius: 11px;
  }

  /* L'étiquette passe sous le rond et le bouton, faute de largeur */
  .tile__check ~ .tile__tag {
    top: 48px;
    left: 8px;
  }

  .tile__stack {
    right: 8px;
    bottom: 8px;
  }
}

/* Écran tactile : pas de survol, un appui ouvre la photo en grand */
@media (hover: none) {
  .tile__times,
  .tile__bin:not(.tile__zoom),
  .tile__decision :deep(button) {
    display: none;
  }

  /* Le double appui est peu pratique : l'agrandissement reste affiché */
  .tile__zoom {
    translate: 0 0;
    pointer-events: auto;
  }
}

@media (prefers-reduced-motion: reduce) {
  .tile__pic,
  .tile__pic img,
  .tile__bin,
  .tile__times,
  .tile__decision :deep(button) {
    transition: none;
  }
}
</style>
