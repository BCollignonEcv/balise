<script setup lang="ts">
import { ArrowRight, Check, Copy } from '@lucide/vue'

definePageMeta({ layout: 'partie', key: route => route.path })

const route = useRoute()
const gameId = route.params.id as string
const base = `/admin/parties/${gameId}`

const { game, teams, missions, submissions, loading, error, missionById, pendingCount, scoreOf } = useAdminReview(gameId)

useHead(() => ({ title: `${game.value?.name ?? 'Partie'} · Admin Balise` }))

/* ---- Lien joueurs ---- */
const shareUrl = computed(() => (game.value ? `${window.location.origin}/j/${game.value.code}` : ''))
const copied = ref(false)
const copyFailed = ref(false)

async function copyLink() {
  copied.value = await copyText(shareUrl.value)
  copyFailed.value = !copied.value
  if (copied.value) setTimeout(() => (copied.value = false), 2000)
}

/* ---- Classement ---- */
const ranking = computed(() => {
  const rows = teams.value
    .map(team => ({
      team,
      total: scoreOf(team.id).total,
      waiting: submissions.value.reduce((sum, s) => sum + (s.team_id === team.id ? pendingPoints(s, missionById.value.get(s.mission_id)) : 0), 0),
    }))
    .sort((a, b) => b.total - a.total)
  const best = Math.max(1, ...rows.map(r => r.total + r.waiting))
  return rows.map(row => ({
    ...row,
    rank: rows.findIndex(r => r.total === row.total) + 1, // ex æquo : même rang
    width: `${Math.max(0, (row.total / best) * 100)}%`,
    waitingWidth: `${(row.waiting / best) * 100}%`,
  }))
})

/* ---- À corriger ---- */
const toReview = computed(() =>
  missions.value
    .map(mission => ({ mission, count: submissions.value.filter(s => s.mission_id === mission.id).reduce((sum, s) => sum + itemsToReview(s), 0) }))
    .filter(row => row.count > 0)
    .sort((a, b) => b.count - a.count),
)

/** Première mission à corriger, dans l'ordre de la partie. */
const nextMission = computed(() => missions.value.find(m => toReview.value.some(r => r.mission.id === m.id)) ?? null)
const reviewLink = (missionId: string) => ({ path: `${base}/missions/${missionId}`, query: { onglet: 'correction' } })

/**
 * Correction d'une équipe : sa première mission à corriger. Si tout est corrigé, la première
 * à laquelle elle a répondu, ou la première de la partie.
 */
function teamLink(teamId: string) {
  const answered = (pendingOnly: boolean) => missions.value.find(m => submissions.value.some(s =>
    s.team_id === teamId && s.mission_id === m.id && (!pendingOnly || itemsToReview(s) > 0)))
  const mission = answered(true) ?? answered(false) ?? missions.value[0]
  if (!mission) return `${base}/validation/${teamId}`
  const { path, query } = reviewLink(mission.id)
  return { path, query: { ...query, equipe: teamId } }
}

/* ---- Points à vérifier avant (et pendant) la partie ---- */
const { state } = useAdminGame()
const players = ref<{ team_id: string | null }[]>([])
const supabase = useAdminSupabase()
onMounted(async () => {
  const { data } = await supabase.from('participants').select('team_id').eq('game_id', gameId)
  players.value = data ?? []
})

const alerts = computed(() => {
  if (!game.value || gameState(game.value, Date.now()) === 'finished') return []
  const list: { text: string; to: string }[] = []
  const { status, starts_at } = game.value
  // À la veille du départ, l'oubli à éviter
  if (status === 'draft' && starts_at && new Date(starts_at).getTime() - Date.now() < 24 * 60 * 60_000) {
    const past = new Date(starts_at).getTime() < Date.now()
    list.push({ text: `La partie ${past ? 'devait commencer' : 'commence'} ${formatDateTime(starts_at)}, mais elle n’est pas ouverte aux joueurs.`, to: `${base}/reglages` })
  }
  const bare = missions.value.filter(m => !m.image_path)
  if (bare.length === 1) list.push({ text: `« ${bare[0]!.title} » n’a pas d’image.`, to: `${base}/missions/${bare[0]!.id}` })
  else if (bare.length) list.push({ text: `${bare.length} missions n’ont pas d’image.`, to: `${base}/missions` })

  if (players.value.length) {
    const sizes = teams.value.map(team => ({ team, size: players.value.filter(p => p.team_id === team.id).length }))
    for (const { team, size } of sizes) {
      const others = sizes.filter(s => s.team !== team)
      const average = others.reduce((sum, s) => sum + s.size, 0) / Math.max(1, others.length)
      if (!size) list.push({ text: `${team.name} n’a aucun joueur.`, to: `${base}/equipes` })
      else if (average - size >= 2 && size <= average * 0.6) {
        list.push({ text: `${team.name} n’a ${size > 1 ? `que ${size} joueurs` : 'qu’un joueur'}, les autres environ ${Math.round(average)}.`, to: `${base}/equipes` })
      }
    }
    const alone = players.value.filter(p => !p.team_id).length
    if (alone) list.push({ text: `${alone} joueur${alone > 1 ? 's' : ''} sans équipe.`, to: `${base}/equipes` })
  }
  return list
})

const answers = (n: number) => `${n} envoi${n > 1 ? 's' : ''}`
</script>

<template>
  <div class="page">
    <p v-if="loading" class="empty">Chargement…</p>
    <p v-else-if="!game" class="form-error" role="alert">{{ error }}</p>

    <template v-else>
      <header class="head">
        <div class="head__text">
          <h1 class="head__title">{{ game.name }}</h1>
          <p class="head__meta">
            <AdminGameStatusPill :game="game" />
            <span>Fin des réponses {{ formatDateTime(game.deadline_at) }}</span>
          </p>
        </div>
      </header>

      <p v-if="error" class="form-error" role="alert">{{ error }}</p>
      <p v-if="game.status === 'draft'" class="draft">
        La partie est en préparation : les joueurs ne peuvent pas encore la rejoindre.
        <NuxtLink :to="`${base}/reglages`">L’ouvrir aux joueurs</NuxtLink>
      </p>

      <div class="split">
      <div class="split__main cards">
        <AdminGameTimeline v-if="missions.length" class="cards__wide" :game="game" :sessions="state.sessions" :missions="missions" :submissions="submissions" />
        <section class="panel">
          <div class="panel__head">
            <h2 class="panel__title">Classement</h2>
            <span class="muted">Points validés, <span class="waiting">en attente</span></span>
          </div>
          <p v-if="!teams.length" class="muted">
            Aucune équipe pour l’instant. <NuxtLink :to="`${base}/equipes`">Créer les équipes</NuxtLink>
          </p>
          <ol v-else class="rows">
            <li v-for="row in ranking" :key="row.team.id">
              <NuxtLink :to="teamLink(row.team.id)" class="row row--team">
                <span class="row__rank">{{ row.rank }}</span>
                <AdminTeamDot :color="row.team.color" />
                <span class="row__name">{{ row.team.name }}</span>
                <span class="row__bar" aria-hidden="true"><span :style="{ width: row.width }" /><span class="row__waiting" :style="{ width: row.waitingWidth }" /></span>
                <strong class="row__points">{{ row.total }}<span class="visually-hidden"> points</span></strong>
                <span class="row__pending">
                  <template v-if="row.waiting">+{{ row.waiting }}<span class="visually-hidden"> points en attente</span></template>
                </span>
              </NuxtLink>
            </li>
          </ol>
        </section>

        <section class="panel">
          <div class="panel__head">
            <h2 class="panel__title">À corriger</h2>
            <span v-if="pendingCount()" class="muted">{{ answers(pendingCount()) }}</span>
          </div>
          <p v-if="!toReview.length" class="muted">Tout est corrigé.</p>
          <ul v-else class="rows">
            <li v-for="row in toReview" :key="row.mission.id">
              <NuxtLink :to="reviewLink(row.mission.id)" class="row">
                <span class="row__name">{{ row.mission.title }}</span>
                <strong>{{ row.count }}<span class="visually-hidden"> {{ row.count > 1 ? 'envois' : 'envoi' }}</span></strong>
              </NuxtLink>
            </li>
          </ul>
        </section>
      </div>

      <aside class="split__side" aria-label="Actions">
        <section class="panel side-card">
          <h2 class="panel__title">Correction</h2>
          <p class="muted">{{ pendingCount() ? `${answers(pendingCount())} à corriger` : 'Tout est corrigé.' }}</p>
          <AdminActionButton v-if="nextMission" variant="dark" :icon="ArrowRight" :to="reviewLink(nextMission.id)">Reprendre la correction</AdminActionButton>
        </section>
        <section class="panel side-card">
          <h2 class="panel__title">Lien joueurs</h2>
          <p class="link">{{ shareUrl }}</p>
          <p class="muted">Code de la partie : <strong class="code">{{ game.code }}</strong></p>
          <AdminActionButton :icon="copied ? Check : Copy" @click="copyLink">{{ copied ? 'Lien copié' : 'Copier le lien' }}</AdminActionButton>
          <p v-if="copyFailed" role="status">Copie impossible : sélectionne le lien ci-dessus.</p>
        </section>
        <section v-if="alerts.length" class="panel side-card">
          <h2 class="panel__title">Points à vérifier</h2>
          <ul class="alerts">
            <li v-for="a in alerts" :key="a.text"><NuxtLink :to="a.to">{{ a.text }}</NuxtLink></li>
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
  gap: 18px;
  padding: var(--space-4);
}

.empty {
  padding: var(--space-8) var(--space-4);
  color: var(--color-text-muted);
  text-align: center;
}

.muted {
  color: var(--color-text-muted);
}

.head {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: space-between;
  gap: var(--space-4);
  padding: 0 0 4px;
}

.head__text {
  min-width: 0;
}

.head__title {
  overflow-wrap: anywhere;
  font-size: clamp(1.75rem, 5vw, 2.125rem);
  line-height: 1.1;
}

.head__meta {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 6px 14px;
  margin-top: 8px;
  color: var(--color-text-muted);
}

.code {
  color: var(--color-text);
  letter-spacing: 0.04em;
}

.link {
  overflow-wrap: anywhere;
  user-select: all;
}

.draft {
  padding: var(--space-3) var(--space-4);
  border-radius: var(--radius-md);
  background: var(--status-pending-bg);
  color: var(--status-pending-fg);
}

.draft a {
  color: inherit;
  font-weight: 600;
}

@media (min-width: 1500px) {
  .page .cards.split__main {
    grid-template-columns: minmax(0, 3fr) minmax(0, 2fr);
  }

  .cards__wide {
    grid-column: 1 / -1;
  }
}

.panel {
  min-width: 0;
  padding: 22px 24px 14px;
  background: var(--color-surface);
}

.panel__head {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  gap: var(--space-3);
  margin-bottom: 8px;
}

.rows {
  margin: 0;
  padding: 0;
  list-style: none;
}

.rows li + li {
  border-top: 1px solid var(--color-border);
}

.row {
  display: flex;
  align-items: center;
  gap: 12px;
  min-height: 48px;
  color: var(--color-text);
  text-decoration: none;
}

.row:hover .row__name {
  text-decoration: underline;
}

.row__rank {
  flex: none;
  width: 16px;
  color: var(--color-text-muted);
}

.row__name {
  flex: 1;
  min-width: 0;
  overflow-wrap: anywhere;
}

.row--team .row__name {
  flex: 0 1 130px;
  font-weight: 600;
}

.row__bar {
  flex: 1;
  height: 8px;
  overflow: hidden;
  border-radius: 4px;
  background: var(--color-border);
}

.row__bar span {
  display: block;
  height: 100%;
  border-radius: 4px;
  background: var(--color-text);
}

.row__bar {
  display: flex;
}

.row__bar .row__waiting {
  border-radius: 0 4px 4px 0;
  background: var(--admin-todo);
}

.waiting {
  color: var(--admin-todo-text);
}

.alerts {
  display: grid;
  gap: 10px;
  margin: 0;
  padding: 0;
  list-style: none;
}

.alerts a {
  color: var(--color-text);
}

.row__points {
  flex: none;
  min-width: 44px;
  font-size: 1.125rem;
  text-align: right;
}

.row__pending {
  flex: none;
  width: 54px;
  color: var(--admin-todo-text);
  text-align: right;
}

/* Écran étroit : les actions passent au-dessus */
@media (max-width: 1159px) {
  .split__side {
    order: -1;
  }
}

@media (max-width: 480px) {
  .panel {
    padding: 18px 16px 10px;
  }

  .row__bar {
    display: none;
  }

  .row--team .row__name {
    flex: 1;
  }
}
</style>
