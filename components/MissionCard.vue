<script setup lang="ts">
import { AlignLeft, Camera, MapPin, Video } from '@lucide/vue'
import type { RouteLocationRaw } from 'vue-router'
import type { Mission } from '~/types/database'
import type { AnswerType } from '~/types/game'

/** Une mission dans la liste des joueurs. Sert aussi aux aperçus du back-office. */
const props = defineProps<{
  title: string
  /** Numéro de la mission, le même que dans le back-office. */
  number?: number
  basePoints: number
  answerTypes: AnswerType[]
  imageUrl?: string | null
  hasBonus?: boolean
  /** Nombre maximum de validations ; > 1 = mission répétable. */
  maxValidations?: number
  answerRule?: Mission['answer_rule']
  answerFormat?: Mission['answer_format']
  /** Avancement de l'équipe ; absent dans les aperçus : la mission est à faire. */
  progress?: MissionProgress | null
  to?: RouteLocationRaw
  /** Session terminée : plus rien à envoyer. */
  closed?: boolean
  /** Plus rien à faire pour l'instant. */
  done?: boolean
  /** Mission clé : sa validation débloque les autres missions de sa session. */
  isKey?: boolean
}>()

const ICONS = { photo: Camera, video: Video, text: AlignLeft, gps: MapPin }

const summary = computed(() => ({
  answerTypes: props.answerTypes,
  basePoints: props.basePoints,
  maxValidations: props.maxValidations ?? 1,
  isKey: !!props.isKey,
  rule: { answer_rule: props.answerRule, answer_format: props.answerFormat },
  progress: props.progress,
}))
const subtitle = computed(() => missionSubtitle(summary.value))
const state = computed(() => missionState({ ...summary.value, closed: !!props.closed, done: !!props.done }))
const tag = computed(() => (props.to ? resolveComponent('NuxtLink') : 'article'))
</script>

<template>
  <component :is="tag" :to="to" class="mission-card" :class="[{ press: to }, `mission-card--${state.tone}`]">
    <img v-if="imageUrl" class="mission-card__thumb" :src="imageUrl" alt="" loading="lazy">
    <span v-else class="mission-card__thumb mission-card__thumb--empty" :class="{ 'is-key': isKey }" aria-hidden="true">
      <template v-if="isKey">?</template>
      <component :is="ICONS[answerTypes[0] ?? 'photo']" v-else :size="30" :stroke-width="1.6" />
    </span>
    <span class="mission-card__text">
      <span class="mission-card__title"><span v-if="number" class="mission-card__number">{{ number }}.</span> {{ title }}</span>
      <span class="mission-card__sub">{{ subtitle }}<template v-if="hasBonus && !isKey"> + bonus</template></span>
      <span class="mission-card__state">{{ state.label }}</span>
    </span>
  </component>
</template>

<style scoped>
.mission-card {
  display: flex;
  align-items: center;
  gap: 14px;
  padding: 10px;
  border: var(--card-border-width) solid var(--card-border-color);
  border-radius: var(--card-radius);
  background-color: var(--card-bg);
  background-image: var(--card-bg-image);
  background-size: cover;
  background-position: center;
  box-shadow: var(--card-shadow);
  color: var(--color-text);
  text-align: left;
  text-decoration: none;
}

.mission-card__thumb {
  flex: none;
  width: 84px;
  height: 84px;
  object-fit: cover;
  border-radius: max(0px, calc(var(--card-radius) - 14px));
  box-shadow: 0 1px 3px rgba(40, 36, 30, .22);
}

.mission-card__thumb--empty {
  display: grid;
  place-items: center;
  background: color-mix(in srgb, var(--color-text) 8%, var(--color-bg));
  box-shadow: none;
  color: var(--color-text-muted);
}

.mission-card__thumb--empty.is-key {
  background: var(--color-text);
  color: var(--color-bg);
  font-family: var(--font-heading);
  font-size: 2.75rem;
  line-height: 1;
}

.mission-card__text {
  display: flex;
  flex: 1;
  flex-direction: column;
  gap: 3px;
  min-width: 0;
}

.mission-card__title {
  overflow-wrap: anywhere;
  font-family: var(--font-heading);
  font-size: 1.25rem;
  font-weight: 500;
  line-height: 1.15;
  letter-spacing: -.015em;
}

.mission-card__number {
  color: var(--color-text-muted);
}

.mission-card__sub {
  color: var(--color-text-muted);
  font-size: 0.9375rem;
}

.mission-card__state {
  color: var(--status-todo-fg);
  font-size: 0.9375rem;
  font-weight: 600;
}

.mission-card--pending .mission-card__state { color: var(--status-pending-fg); }
.mission-card--validated .mission-card__state { color: var(--status-validated-fg); }
.mission-card--refused .mission-card__state { color: var(--status-refused-fg); }
.mission-card--closed .mission-card__state { color: var(--color-text-muted); }
</style>
