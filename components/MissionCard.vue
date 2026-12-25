<script setup lang="ts">
import { KeyRound, Lock } from '@lucide/vue'
import type { RouteLocationRaw } from 'vue-router'
import type { AnswerType, MissionStatus } from '~/types/game'

const props = defineProps<{
  title: string
  basePoints: number
  answerTypes: AnswerType[]
  status: MissionStatus
  imageUrl?: string | null
  hasBonus?: boolean
  /** Nombre de validations obtenues (missions répétables). */
  validatedCount?: number
  /** Nombre maximum de validations ; > 1 = mission répétable. */
  maxValidations?: number
  /** Dernière réponse refusée pendant la partie : la mission reste à faire. */
  lastRefused?: boolean
  to?: RouteLocationRaw
  /** « grid » : carte verticale ; « list » : ligne compacte (vignette à gauche). */
  layout?: 'grid' | 'list'
  /** Session pas encore ouverte : carte verrouillée avec ce libellé (ex. « Dès 15:00 »). */
  lockedLabel?: string
  /** Session terminée : carte atténuée, non cliquable. */
  closed?: boolean
  /** Mission clé : sa validation débloque les autres missions de sa session. */
  isKey?: boolean
}>()

const repeatable = computed(() => (props.maxValidations ?? 1) > 1)

const statusLabel = computed(() => {
  if (props.status === 'validated' && repeatable.value && (props.validatedCount ?? 0) > 1) {
    return `Validée ${props.validatedCount} fois`
  }
  if (props.closed && props.status === 'refused') return 'Fermée'
  return undefined
})

const tag = computed(() => (props.to && !props.lockedLabel && !props.closed ? resolveComponent('NuxtLink') : 'article'))
</script>

<template>
  <component
    :is="tag"
    :to="tag === 'article' ? undefined : to"
    class="mission-card"
    :class="[`mission-card--${status}`, {
      'mission-card--list': layout === 'list',
      'mission-card--locked': !!lockedLabel,
      'mission-card--closed': closed,
    }]"
  >
    <div class="mission-card__media" :class="{ placeholder: !imageUrl }">
      <img v-if="imageUrl" :src="imageUrl" alt="" loading="lazy">
      <Lock v-if="lockedLabel" class="mission-card__lock" :size="28" aria-hidden="true" />
      <AnswerTypeIcon class="mission-card__type" :types="answerTypes" />
      <PointsBadge v-if="layout !== 'list'" class="mission-card__points" :points="basePoints" />
    </div>

    <div class="mission-card__body">
      <div class="mission-card__heading">
        <h3 class="mission-card__title">{{ title }}</h3>
        <PointsBadge v-if="layout === 'list'" :points="basePoints" />
      </div>

      <div class="mission-card__meta">
        <span v-if="isKey" class="mission-card__key"><KeyRound :size="13" :stroke-width="2.5" aria-hidden="true" /> Mission clé</span>
        <BonusBadge v-if="hasBonus" />
        <span v-if="repeatable" class="mission-card__repeat">{{ validatedCount ?? 0 }} / {{ maxValidations }}</span>
      </div>

      <div class="mission-card__footer">
        <span v-if="lockedLabel" class="mission-card__locked">
          <Lock :size="13" :stroke-width="2.5" aria-hidden="true" /> {{ lockedLabel }}
        </span>
        <template v-else>
          <StatusBadge :status="status" :label="statusLabel" />
          <span v-if="lastRefused && status === 'todo' && !closed" class="mission-card__hint">Réponse refusée, réessaie</span>
        </template>
      </div>
    </div>
  </component>
</template>

<style scoped>
.mission-card {
  display: flex;
  flex-direction: column;
  overflow: hidden;
  border: var(--card-border-width) solid var(--card-border-color);
  border-radius: var(--card-radius);
  background-color: var(--card-bg);
  background-image: var(--card-bg-image);
  background-size: cover;
  background-position: center;
  box-shadow: var(--card-shadow);
  color: var(--color-text);
  text-decoration: none;
  transition: transform 0.1s;
}

a.mission-card:active {
  transform: scale(0.98);
}

/* Statut lisible d'un coup d'œil : bordure appuyée pour les missions validées */
.mission-card--validated {
  border-color: var(--status-validated-fg);
  border-width: max(2px, var(--card-border-width));
}

.mission-card--refused .mission-card__media {
  filter: grayscale(0.7);
  opacity: 0.8;
}

.mission-card--locked,
.mission-card--closed {
  box-shadow: none;
}

.mission-card--locked .mission-card__media,
.mission-card--closed .mission-card__media {
  filter: grayscale(0.8);
  opacity: 0.7;
}

.mission-card--locked .mission-card__body,
.mission-card--closed .mission-card__body {
  opacity: 0.75;
}

.mission-card__lock {
  position: absolute;
  top: 50%;
  left: 50%;
  color: var(--color-text-muted);
  transform: translate(-50%, -50%);
}

.mission-card__locked {
  display: inline-flex;
  align-items: center;
  gap: var(--space-1);
  padding: 3px 10px;
  border-radius: var(--radius-pill);
  background: var(--status-todo-bg);
  color: var(--status-todo-fg);
  font-size: 0.8125rem;
  font-weight: 600;
  white-space: nowrap;
}

.mission-card__media {
  position: relative;
  aspect-ratio: 16 / 9;
}

.mission-card__media img {
  width: 100%;
  height: 100%;
  object-fit: cover;
}

.mission-card__type {
  position: absolute;
  top: var(--space-2);
  left: var(--space-2);
}

.mission-card__points {
  position: absolute;
  top: var(--space-2);
  right: var(--space-2);
}

.mission-card__body {
  display: flex;
  flex: 1;
  flex-direction: column;
  gap: var(--space-2);
  padding: var(--space-3) var(--space-3) var(--space-4);
}

.mission-card__heading {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: var(--space-2);
}

/* ---- Disposition en liste : vignette à gauche, texte à droite ---- */
.mission-card--list {
  flex-direction: row;
}

.mission-card--list .mission-card__media {
  flex: none;
  width: 104px;
  aspect-ratio: auto;
  min-height: 104px;
}

.mission-card--list .mission-card__type {
  top: auto;
  bottom: var(--space-2);
}

.mission-card--list .mission-card__body {
  min-width: 0;
  padding: var(--space-3);
}

.mission-card--list .mission-card__footer {
  flex-direction: row;
  flex-wrap: wrap;
  align-items: center;
  gap: var(--space-2);
}

.mission-card__title {
  font-size: 1.0625rem;
  font-weight: 700;
}

.mission-card__meta {
  display: flex;
  flex-wrap: wrap;
  gap: var(--space-2);
}

.mission-card__meta:empty {
  display: none;
}

.mission-card__key {
  display: inline-flex;
  align-items: center;
  gap: var(--space-1);
  padding: 2px 8px;
  border-radius: 6px;
  background: var(--color-text);
  color: var(--color-surface);
  font-size: 0.8125rem;
  font-weight: 700;
}

.mission-card__repeat {
  padding: 2px 8px;
  border-radius: 6px;
  background: var(--status-todo-bg);
  color: var(--status-todo-fg);
  font-size: 0.8125rem;
  font-weight: 600;
}

.mission-card__footer {
  display: flex;
  flex-direction: column;
  align-items: flex-start;
  gap: var(--space-1);
  margin-top: auto;
}

.mission-card__hint {
  color: var(--status-refused-fg);
  font-size: 0.75rem;
  font-weight: 500;
}
</style>
