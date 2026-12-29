<script setup lang="ts">
import type { PlayerIdentity } from '~/types/database'

/** Carte noire en haut de la liste : équipe, rang, points validés, estimation et temps restant. */
const props = defineProps<{ me: PlayerIdentity }>()

const { game } = usePlayerSession()
const { data } = usePlayerGameData()
const { positionOf } = useLeaderboard()
const { now, deadlineMs, startsAtMs, remainingMs, gameOver, notStarted, urgent } = useGameClock()

const position = computed(() => positionOf(props.me.team_id))
const score = computed(() => teamScore(data.value.missions, data.value.submissions, data.value.adjustments))
const pending = computed(() => {
  const missions = new Map(data.value.missions.map(m => [m.id, m]))
  return data.value.submissions.reduce((sum, s) => sum + pendingPoints(s, missions.get(s.mission_id)), 0)
})

const at = (ms: number) => {
  const hour = formatHour(ms, now.value)
  return hour.includes(' à ') ? hour : `à ${hour}`
}
</script>

<template>
  <section v-if="game" class="score" aria-label="Score de l’équipe">
    <div class="score__row">
      <div>
        <p class="score__team">
          {{ me.team_name }}<template v-if="position">, {{ ordinal(position.rank) }} sur {{ position.total }}</template>
        </p>
        <p class="score__total">{{ score.total }} pts</p>
      </div>
      <p v-if="pending" class="score__pending">
        + {{ pending }} en attente
        <span class="score__estimate">{{ score.total + pending }} pts si tout est validé</span>
      </p>
    </div>
    <p class="score__time" :class="{ 'is-urgent': urgent }" role="timer" aria-live="off">
      <template v-if="gameOver">Partie terminée</template>
      <template v-else-if="notStarted">Début du jeu {{ at(startsAtMs!) }}</template>
      <template v-else>
        <span>Fin des réponses {{ at(deadlineMs) }}</span>
        <strong>{{ formatCountdown(remainingMs) }}</strong>
      </template>
    </p>
  </section>
</template>

<style scoped>
.score {
  overflow: hidden;
  border-radius: 24px;
  background: var(--color-text);
  box-shadow: var(--shadow-dark);
  color: var(--color-bg);
}

.score__row {
  display: flex;
  align-items: flex-end;
  justify-content: space-between;
  gap: 12px;
  padding: 16px 20px 14px;
}

.score__team {
  opacity: .85;
}

.score__total {
  font-size: 2.5rem;
  font-weight: 700;
  line-height: 1.05;
  letter-spacing: -.03em;
  white-space: nowrap;
}

.score__pending {
  padding-bottom: 3px;
  color: color-mix(in srgb, var(--color-secondary) 65%, #FFFFFF);
  font-weight: 600;
  text-align: right;
}

.score__estimate {
  display: block;
  color: var(--color-bg);
  font-size: 0.8125rem;
  font-weight: 400;
  opacity: .85;
}

.score__time {
  display: flex;
  justify-content: space-between;
  gap: 12px;
  padding: 9px 20px 10px;
  border-top: 1px solid color-mix(in srgb, var(--color-bg) 18%, transparent);
  font-size: 0.9375rem;
}

.score__time.is-urgent {
  border-color: transparent;
  background: var(--color-secondary);
  color: var(--color-on-secondary);
}
</style>
