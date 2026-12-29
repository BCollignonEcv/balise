<script setup lang="ts">
const { game, me } = usePlayerSession()
const { state } = useLeaderboard()
const { gameOver, deadlineMs, now } = useGameClock()

useHead({ title: 'Classement · Jeu de piste' })

/** Longueur des barres : par rapport au plus gros total, points en attente compris. */
const scale = computed(() => Math.max(1, ...state.value.rows.map(r => r.total_points + r.pending_points)))
const width = (points: number) => `${(Math.max(0, points) / scale.value) * 100}%`
const anyPending = computed(() => state.value.rows.some(r => r.pending_points > 0))

const subtitle = computed(() => {
  if (gameOver.value) return anyPending.value ? 'Partie terminée, correction en cours' : 'Classement final'
  const hour = formatHour(deadlineMs.value, now.value)
  return `Fin des réponses ${hour.includes(' à ') ? hour : `à ${hour}`}`
})
</script>

<template>
  <main v-if="game && me" class="page">
    <div class="page__in page__in--nav arrive ranking">
      <header>
        <h1 class="ranking__title">Classement</h1>
        <p class="muted">{{ subtitle }}</p>
      </header>

      <p v-if="state.error" class="form-error" role="alert">{{ state.error }}</p>
      <p v-else-if="!state.loaded" class="muted">Chargement…</p>
      <p v-else-if="!state.rows.length" class="note">Le classement est caché pour l’instant, pour garder le suspense. Il reviendra bientôt !</p>

      <template v-else>
        <ol class="card board">
          <li
            v-for="row in state.rows" :key="row.team_id" class="row" :class="{ 'row--mine': row.team_id === me.team_id }"
            :aria-current="row.team_id === me.team_id ? 'true' : undefined"
          >
            <div class="row__line">
              <span class="row__rank">{{ row.rank }}</span>
              <span class="row__name">{{ row.name }}<template v-if="row.team_id === me.team_id">, toi</template></span>
              <span v-if="row.pending_points" class="row__pending">+ {{ row.pending_points }}<span class="visually-hidden"> en attente</span></span>
              <strong class="row__total">{{ row.total_points }}</strong>
            </div>
            <div class="gauge row__gauge" aria-hidden="true">
              <span class="gauge__done" :style="{ width: width(row.total_points) }" />
              <span class="gauge__wait" :style="{ width: width(row.pending_points) }" />
            </div>
          </li>
        </ol>
        <p v-if="anyPending" class="muted">En orange, les points des réponses pas encore corrigées. Le rang ne suit que les points validés.</p>
      </template>
    </div>
  </main>
</template>

<style scoped>
.ranking {
  padding-top: calc(22px + env(safe-area-inset-top, 0px));
}

.ranking__title {
  font-size: 2.125rem;
}

.board {
  margin: 0;
  padding: 4px 16px;
  list-style: none;
}

.row {
  padding: 14px 0;
}

.row + .row {
  border-top: 1px solid var(--color-border);
}

.row__line {
  display: flex;
  align-items: baseline;
  gap: 12px;
}

.row__rank {
  min-width: 18px;
  color: var(--color-text-muted);
}

.row__name {
  flex: 1;
  min-width: 0;
  overflow-wrap: anywhere;
  font-weight: 500;
}

.row--mine .row__name {
  font-weight: 700;
}

.row__pending {
  color: var(--status-pending-fg);
  font-size: 0.9375rem;
  white-space: nowrap;
}

.row__total {
  min-width: 48px;
  font-size: 1.375rem;
  letter-spacing: -.02em;
  text-align: right;
}

.row__gauge {
  height: 11px;
  margin: 8px 0 0 30px;
}

.row:not(.row--mine) .gauge__done {
  background: color-mix(in srgb, var(--color-text) 38%, var(--color-surface));
}
</style>
