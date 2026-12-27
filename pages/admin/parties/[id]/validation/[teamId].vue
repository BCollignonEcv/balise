<script setup lang="ts">
import { ChevronLeft, ChevronRight } from '@lucide/vue'

definePageMeta({ layout: 'partie' })

const route = useRoute()
const router = useRouter()
const gameId = route.params.id as string

const {
  game, teams, missions, submissions, adjustments, loading, error,
  teamById, pendingCount, scoreOf, addAdjustment, deleteAdjustment,
} = useAdminReview(gameId)

// Changer d'équipe ne recharge pas la page : les données de la partie restent en mémoire.
const teamId = computed(() => route.params.teamId as string)
const team = computed(() => teamById.value.get(teamId.value) ?? null)
const teamIndex = computed(() => teams.value.findIndex(t => t.id === teamId.value))

useHead(() => ({ title: `${team.value?.name ?? 'Équipe'} · Validation · Admin Balise` }))

function goToTeam(offset: number) {
  if (!teams.value.length) return
  const next = teams.value[(teamIndex.value + offset + teams.value.length) % teams.value.length]!
  router.replace(`/admin/parties/${gameId}/validation/${next.id}`)
}

const clock = ref(Date.now())
const timer = setInterval(() => (clock.value = Date.now()), 30000)
onBeforeUnmount(() => clearInterval(timer))
const gameOver = computed(() => !!game.value && (game.value.status === 'finished' || clock.value >= new Date(game.value.deadline_at).getTime()))

const subtitle = computed(() => {
  if (!game.value) return ''
  const deadline = new Date(game.value.deadline_at).getTime()
  return gameOver.value
    ? `Réponses closes depuis ${formatDeadline(game.value.deadline_at, clock.value)}`
    : `Fin des réponses ${formatDeadline(game.value.deadline_at, clock.value)} · dans ${formatCountdown(deadline - clock.value)}`
})

/* ---- Missions de l'équipe ---- */
const lines = computed(() => missions.value.map((mission) => {
  const submission = submissions.value.find(s => s.team_id === teamId.value && s.mission_id === mission.id) ?? null
  const pts = submission ? submissionPoints(submission, mission) : { base: 0, bonus: 0 }
  return {
    mission,
    items: submission?.items ?? [],
    pending: submission ? itemsToReview(submission) : 0,
    points: pts.base + pts.bonus,
    bonus: pts.bonus,
  }
}))
const answered = computed(() => lines.value.filter(l => l.items.length))
const unanswered = computed(() => lines.value.filter(l => !l.items.length))
const reviewLink = (missionId: string) =>
  ({ path: `/admin/parties/${gameId}/missions/${missionId}`, query: { onglet: 'correction', equipe: teamId.value } })
</script>

<template>
  <div class="page">
    <AdminTopBar
      :title="game?.name ?? 'Validation'"
      :subtitle="subtitle"
      :back="{ to: `/admin/parties/${gameId}`, label: 'Partie', phone: true }"
    >
      <template v-if="game" #aside>
        <AdminGameStatusPill :status="game.status" />
      </template>
    </AdminTopBar>

    <p v-if="error" class="form-error" role="alert">{{ error }}</p>
    <p v-if="loading" class="empty">Chargement…</p>
    <p v-else-if="!team" class="empty">Équipe introuvable.</p>

    <template v-else>
      <!-- Sélecteur d'équipe -->
      <nav class="switcher" aria-label="Changer d’équipe">
        <button type="button" class="switcher__btn" aria-label="Équipe précédente" :disabled="teams.length < 2" @click="goToTeam(-1)">
          <ChevronLeft :size="22" aria-hidden="true" />
        </button>
        <div class="switcher__current">
          <span class="switcher__name"><span class="dot" :style="{ background: team.color }" /> {{ team.name }}</span>
          <span class="switcher__pending" :class="{ 'is-zero': !pendingCount(team.id) }">
            {{ pendingCount(team.id) ? `${pendingCount(team.id)} à vérifier` : 'Tout est corrigé' }}
          </span>
        </div>
        <button type="button" class="switcher__btn" aria-label="Équipe suivante" :disabled="teams.length < 2" @click="goToTeam(1)">
          <ChevronRight :size="22" aria-hidden="true" />
        </button>
      </nav>

      <div class="team-chips">
        <NuxtLink
          v-for="t in teams"
          :key="t.id"
          :to="`/admin/parties/${gameId}/validation/${t.id}`"
          replace
          class="team-chip"
          :class="{ 'is-active': t.id === teamId }"
        >
          <span class="dot" :style="{ background: t.color }" /> {{ t.name }}
          <span v-if="pendingCount(t.id)" class="team-chip__count">{{ pendingCount(t.id) }}</span>
        </NuxtLink>
      </div>

      <div class="split">
      <div class="split__main">
      <section class="panel">
        <h2 class="panel__title">Réponses</h2>
        <p v-if="!answered.length" class="empty">Aucune réponse pour l’instant.</p>
        <ul class="lines">
          <li v-for="l in answered" :key="l.mission.id">
            <NuxtLink :to="reviewLink(l.mission.id)" class="line">
              <span class="line__title">{{ l.mission.title }}</span>
              <span class="line__detail">
                <strong v-if="l.pending" class="line__pending">{{ l.pending }} à vérifier</strong>
                <template v-else>{{ l.items.length }} envoi{{ l.items.length > 1 ? 's' : '' }}</template>
              </span>
              <span class="line__points">{{ l.points }} pts<small v-if="l.bonus"> dont {{ l.bonus }} de bonus</small></span>
            </NuxtLink>
          </li>
        </ul>
      </section>
      </div>

      <aside class="split__side" aria-label="Score et missions sans réponse">
      <AdminTeamScorePanel
        :score="scoreOf(team.id)"
        :adjustments="adjustments.filter(a => a.team_id === team!.id)"
        :add="(points, reason) => addAdjustment(team!.id, points, reason)"
        :remove="deleteAdjustment"
      />
      <section v-if="unanswered.length" class="panel">
        <h2 class="panel__title">Sans réponse</h2>
        <ul class="no-answer">
          <li v-for="l in unanswered" :key="l.mission.id">
            <NuxtLink :to="reviewLink(l.mission.id)">{{ l.mission.title }}</NuxtLink>
          </li>
        </ul>
      </section>
      </aside>
      </div>
    </template>
  </div>
</template>

<style scoped>
.page {
  display: flex;
  flex-direction: column;
  gap: var(--space-4);
  padding: 0 var(--space-4) var(--space-8);
}

/* Écran étroit : score au-dessus des réponses, missions sans réponse en dessous */
@media (max-width: 1159px) {
  .page .split__side {
    display: contents;
  }

  .split__side > :first-child {
    order: -1;
  }
}

.empty {
  padding: var(--space-6) var(--space-4);
  color: var(--color-text-muted);
  text-align: center;
}

.dot {
  display: inline-block;
  flex: none;
  width: 12px;
  height: 12px;
  border-radius: 50%;
}

.switcher {
  display: flex;
  align-items: center;
  gap: var(--space-3);
  padding: var(--space-3);
  border: 1px solid var(--color-border);
  border-radius: var(--radius-lg);
  background: var(--color-surface);
}

.switcher__btn {
  display: grid;
  flex: none;
  place-items: center;
  width: var(--tap-min);
  height: var(--tap-min);
  border: 1px solid var(--color-border);
  border-radius: var(--radius-md);
  background: var(--color-surface);
}

.switcher__current {
  display: flex;
  flex: 1;
  flex-direction: column;
  align-items: center;
  min-width: 0;
}

.switcher__name {
  display: flex;
  align-items: center;
  gap: var(--space-2);
  font-size: 1.25rem;
  font-weight: 700;
}

.switcher__pending {
  color: var(--status-pending-fg);
  font-size: 0.875rem;
  font-weight: 600;
}

.switcher__pending.is-zero {
  color: var(--admin-ok);
}

.team-chips {
  display: flex;
  gap: var(--space-2);
  overflow-x: auto;
  scrollbar-width: none;
}

.team-chip {
  display: inline-flex;
  flex: none;
  align-items: center;
  gap: var(--space-2);
  min-height: 36px;
  padding: 0 var(--space-3);
  border: 1px solid var(--color-border);
  border-radius: var(--radius-pill);
  background: var(--color-surface);
  color: var(--color-text);
  font-size: 0.875rem;
  font-weight: 600;
  text-decoration: none;
}

.team-chip.is-active {
  border-color: var(--color-text);
}

.team-chip__count {
  padding: 0 6px;
  border-radius: var(--radius-pill);
  background: var(--status-pending-bg);
  color: var(--status-pending-fg);
  font-size: 0.75rem;
}

.lines {
  margin: 0;
  padding: 0;
  list-style: none;
}

.lines li + li {
  border-top: 1px solid var(--color-border);
}

.line {
  display: flex;
  align-items: center;
  gap: 14px;
  min-height: 50px;
  color: var(--color-text);
  text-decoration: none;
}

.line:hover .line__title {
  text-decoration: underline;
}

.line__title {
  flex: 1;
  min-width: 0;
  font-weight: 600;
  overflow-wrap: anywhere;
}

.line__detail {
  color: var(--color-text-muted);
}

.line__pending {
  color: var(--admin-todo-text);
}

.line__points {
  min-width: 70px;
  text-align: right;
}

.line__points small {
  display: block;
  color: var(--color-text-muted);
}

.no-answer a {
  color: var(--color-text);
}

.panel {
  display: flex;
  flex-direction: column;
  gap: var(--space-3);
  padding: var(--space-4);
  border: 1px solid var(--color-border);
  border-radius: var(--radius-lg);
  background: var(--color-surface);
}

.panel__title {
  font-family: var(--font-body);
  font-size: 1rem;
  font-weight: 700;
}

.no-answer {
  display: flex;
  flex-direction: column;
  gap: var(--space-2);
  margin: 0;
  padding: 0;
  list-style: none;
}

.no-answer li {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: var(--space-2);
}
</style>
