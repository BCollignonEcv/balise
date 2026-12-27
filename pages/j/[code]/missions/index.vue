<script setup lang="ts">
import { LayoutGrid, List, X } from '@lucide/vue'
import type { GameSession, Mission, UpcomingMission } from '~/types/database'
import type { TeamSessionState } from '~/composables/usePlayerSessions'

const { game, me } = usePlayerSession()

/* Affichage grille ou liste : mémorisé sur ce téléphone (confort, sans garantie de stockage). */
const LAYOUT_KEY = 'balise-missions-layout'
const layout = ref<'grid' | 'list'>('grid')
onMounted(() => {
  try {
    if (localStorage.getItem(LAYOUT_KEY) === 'list') layout.value = 'list'
  }
  catch { /* stockage indisponible (navigation privée…) */ }
})
function setLayout(value: 'grid' | 'list') {
  layout.value = value
  try {
    localStorage.setItem(LAYOUT_KEY, value)
  }
  catch { /* idem */ }
}
const { data } = usePlayerGameData()
const clock = useGameClock()
const { gameOver, notStarted, now } = clock
const { isSplit, sessionOf, keyOf, stateOf, windowOf } = usePlayerSessions(clock)
const sessionNotice = useSessionOpenedNotice()

type Filter = 'all' | 'todo' | 'validated'
// useState : le filtre est conservé en revenant d'une mission
const filter = useState<Filter>('missions-filter', () => 'all')

const cards = computed(() =>
  data.value.missions.map((mission) => {
    const session = sessionOf(mission)
    // Session terminée : comme en fin de partie, la mission ne peut plus être réussie.
    // La mission clé, elle, reste disponible pendant toute la partie.
    const closed = !!session && !mission.is_key && stateOf(session) === 'closed'
    return {
      mission,
      session,
      closed,
      progress: missionProgress(mission, data.value.submissions, gameOver.value || closed, data.value.teamSize),
    }
  }),
)
type Card = (typeof cards.value)[number]

const counts = computed(() => ({
  all: cards.value.length + upcomingCount.value,
  todo: cards.value.filter(c => c.progress.status === 'todo').length,
  validated: cards.value.filter(c => c.progress.status === 'validated').length,
}))

const visible = computed(() =>
  filter.value === 'all' ? cards.value : cards.value.filter(c => c.progress.status === filter.value),
)

/* ---- Partie splitée : sections par session ---- */
interface Section {
  key: string
  title: string
  subtitle: string
  tone: TeamSessionState | 'all'
  cards: Card[]
  upcoming: UpcomingMission[]
}

const timeLabel = (ms: number) => formatDeadline(new Date(ms).toISOString(), now.value)

function sessionSection(session: GameSession): Section {
  const state = stateOf(session)
  const w = windowOf(session)
  const key = keyOf(session)
  let subtitle: string
  if (state === 'open') subtitle = `En cours · jusqu’à ${timeLabel(w!.closesAt)}`
  else if (state === 'locked') subtitle = `Réussis la mission clé « ${key!.title} » pour la débloquer · jusqu’à ${timeLabel(w!.closesAt)}`
  else if (state === 'upcoming') {
    subtitle = w ? `Ouvre ${timeLabel(w.opensAt).includes(' à ') ? 'le ' : 'à '}${timeLabel(w.opensAt)}` : 'À venir'
    if (key && !data.value.submissions.some(s => s.mission_id === key.id && validationsOf(s) > 0)) {
      subtitle += ' · mission clé à réussir dès maintenant'
    }
  }
  else subtitle = `Terminée${w ? ` depuis ${timeLabel(w.closesAt)}` : ''}`
  return {
    key: session.id,
    title: session.label,
    subtitle,
    tone: state,
    // La mission clé en tête de sa session
    cards: visible.value
      .filter(c => c.session?.id === session.id)
      .sort((a, b) => Number(b.mission.is_key) - Number(a.mission.is_key)),
    // Les aperçus ne sont montrés que sans filtre (ils ne sont ni à faire ni validés).
    upcoming: filter.value === 'all' ? data.value.upcoming.filter(m => m.session_id === session.id) : [],
  }
}

/**
 * En cours d'abord, puis à débloquer, toute la partie, à venir, et enfin terminées
 * (la plus récente en premier).
 */
const sections = computed<Section[]>(() => {
  if (!isSplit.value) return []
  const byState = (state: TeamSessionState) => data.value.sessions.filter(s => stateOf(s) === state)
  const closesAt = (s: GameSession) => s.end_offset_min
  const result: Section[] = [
    ...[...byState('open')].sort((a, b) => closesAt(a) - closesAt(b)).map(sessionSection),
    ...(gameOver.value ? [] : [...byState('locked')].sort((a, b) => closesAt(a) - closesAt(b)).map(sessionSection)),
    {
      key: 'all',
      title: 'Fil rouge',
      subtitle: 'Disponibles jusqu’à la fin du jeu',
      tone: 'all',
      cards: visible.value.filter(c => !c.session),
      upcoming: [],
    },
    // Partie terminée : les sessions jamais ouvertes n'ont plus d'intérêt.
    ...(gameOver.value ? [] : byState('upcoming').map(sessionSection)),
    ...[...byState('closed')].sort((a, b) => closesAt(b) - closesAt(a)).map(sessionSection),
  ]
  return result.filter(section => section.cards.length || section.upcoming.length)
})

const upcomingCount = computed(() => (isSplit.value && !gameOver.value ? data.value.upcoming.length : 0))

function lockedLabel(mission: UpcomingMission) {
  const session = data.value.sessions.find(s => s.id === mission.session_id)
  if (session && stateOf(session) === 'locked') return 'Mission clé requise'
  if (session && stateOf(session) === 'closed') return 'Fermée'
  const w = session ? windowOf(session) : null
  return w ? `Dès ${timeLabel(w.opensAt)}` : 'Bientôt'
}

function cardProps(c: Card) {
  const m: Mission = c.mission
  return {
    to: `/j/${game.value!.code}/missions/${m.id}`,
    title: m.title,
    basePoints: m.base_points,
    answerTypes: m.answer_types,
    status: c.progress.status,
    imageUrl: assetUrl(m.image_path),
    hasBonus: !!m.bonus_label,
    validatedCount: c.progress.validatedCount,
    maxValidations: m.max_validations,
    lastRefused: c.progress.lastRefused,
    closed: c.closed,
    isKey: isSplit.value && m.is_key && !!c.session,
  }
}

const score = computed(() => teamScore(data.value.missions, data.value.submissions, data.value.adjustments))

const filters: { value: Filter; label: string }[] = [
  { value: 'all', label: 'Toutes' },
  { value: 'todo', label: 'À faire' },
  { value: 'validated', label: 'Validées' },
]
</script>

<template>
  <main v-if="game && me" class="player-page">
    <PlayerHeader :me="me">
      <template #aside>
        <PlayerRankPill :team-id="me.team_id" :to="`/j/${game.code}/classement`" />
      </template>
    </PlayerHeader>

    <PlayerCountdown />

    <p v-if="gameOver" class="notice">
      La partie est terminée : les missions et le classement restent consultables, mais plus aucune réponse ne peut être envoyée.
    </p>
    <p v-else-if="notStarted" class="notice">Le jeu n’a pas encore commencé : découvre les missions en attendant !</p>

    <PlayerScoreCard :score="score" />

    <div class="toolbar">
      <div class="filters" role="tablist" aria-label="Filtrer les missions">
        <button
          v-for="f in filters"
          :key="f.value"
          type="button"
          role="tab"
          class="filter"
          :class="{ 'is-active': filter === f.value }"
          :aria-selected="filter === f.value"
          @click="filter = f.value"
        >
          {{ f.label }} · {{ counts[f.value] }}
        </button>
      </div>
      <div class="layout-toggle" role="group" aria-label="Affichage des missions">
        <button type="button" :class="{ 'is-active': layout === 'grid' }" :aria-pressed="layout === 'grid'" aria-label="Grille" @click="setLayout('grid')">
          <LayoutGrid :size="18" aria-hidden="true" />
        </button>
        <button type="button" :class="{ 'is-active': layout === 'list' }" :aria-pressed="layout === 'list'" aria-label="Liste" @click="setLayout('list')">
          <List :size="18" aria-hidden="true" />
        </button>
      </div>
    </div>

    <div v-if="sessionNotice" class="session-notice" role="status">
      <span>{{ sessionNotice }}</span>
      <button type="button" class="session-notice__close" aria-label="Fermer" @click="sessionNotice = null">
        <X :size="18" aria-hidden="true" />
      </button>
    </div>

    <p v-if="data.error" class="form-error" role="alert">{{ data.error }}</p>
    <p v-else-if="!data.loaded" class="muted">Chargement des missions…</p>
    <p v-else-if="!cards.length && !upcomingCount" class="muted">Aucune mission pour l’instant.</p>

    <!-- Partie splitée : une section par session -->
    <template v-else-if="isSplit">
      <p v-if="!sections.length" class="muted">
        {{ filter === 'todo' ? 'Plus aucune mission à faire pour l’instant. Bravo !' : 'Aucune mission validée pour l’instant.' }}
      </p>
      <section v-for="section in sections" :key="section.key" class="session" :class="`session--${section.tone}`">
        <header class="session__head">
          <h2 class="session__title">{{ section.title }}</h2>
          <p class="session__subtitle">{{ section.subtitle }}</p>
        </header>
        <div :class="layout === 'list' ? 'list' : 'grid'">
          <MissionCard v-for="c in section.cards" :key="c.mission.id" :layout="layout" v-bind="cardProps(c)" />
          <MissionCard
            v-for="m in section.upcoming"
            :key="m.id"
            :layout="layout"
            :title="m.title"
            :base-points="m.base_points"
            :answer-types="m.answer_types"
            status="todo"
            :locked-label="lockedLabel(m)"
          />
        </div>
      </section>
    </template>

    <p v-else-if="!visible.length" class="muted">
      {{ filter === 'todo' ? 'Plus aucune mission à faire. Bravo !' : 'Aucune mission validée pour l’instant.' }}
    </p>

    <div v-else :class="layout === 'list' ? 'list' : 'grid'">
      <MissionCard v-for="c in visible" :key="c.mission.id" :layout="layout" v-bind="cardProps(c)" />
    </div>

    <PlayerTabBar :code="game.code" />
  </main>
</template>

<style scoped>
.player-page {
  display: flex;
  flex-direction: column;
  gap: var(--space-4);
  max-width: 720px;
  margin: 0 auto;
  padding: var(--space-5) var(--space-4) calc(96px + env(safe-area-inset-bottom, 0px));
}

.notice {
  padding: var(--space-3) var(--space-4);
  border-radius: var(--radius-md);
  background: var(--status-pending-bg);
  color: var(--status-pending-fg);
  font-weight: 600;
}

.muted {
  padding: var(--space-6) 0;
  color: var(--color-text-muted);
  text-align: center;
}

.toolbar {
  display: flex;
  align-items: center;
  gap: var(--space-2);
}

.filters {
  display: flex;
  flex: 1;
  gap: var(--space-2);
  min-width: 0;
  overflow-x: auto;
  scrollbar-width: none;
}

.layout-toggle {
  display: flex;
  flex: none;
  padding: 3px;
  border: 1px solid var(--color-border);
  border-radius: var(--radius-pill);
  background: var(--color-surface);
}

.layout-toggle button {
  display: grid;
  place-items: center;
  width: 38px;
  height: 36px;
  border: none;
  border-radius: var(--radius-pill);
  background: none;
  color: var(--color-text-muted);
}

.layout-toggle button.is-active {
  background: var(--color-text);
  color: var(--color-surface);
}

.list {
  display: flex;
  flex-direction: column;
  gap: var(--space-3);
}

.filter {
  flex: none;
  min-height: var(--tap-min);
  padding: 0 var(--space-4);
  border: 1px solid var(--color-border);
  border-radius: var(--radius-pill);
  background: var(--color-surface);
  color: var(--color-text);
  font-weight: 600;
}

.filter.is-active {
  border-color: var(--color-primary);
  background: var(--color-primary);
  color: var(--color-on-primary);
}

.session-notice {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: var(--space-3);
  padding: var(--space-3) var(--space-4);
  border-radius: var(--radius-md);
  background: var(--status-validated-bg);
  color: var(--status-validated-fg);
  font-weight: 700;
}

.session-notice__close {
  display: grid;
  flex: none;
  place-items: center;
  width: var(--tap-min);
  height: var(--tap-min);
  margin: calc(-1 * var(--space-2));
  border: none;
  background: none;
  color: inherit;
}

.session {
  display: flex;
  flex-direction: column;
  gap: var(--space-3);
}

.session__head {
  display: flex;
  flex-direction: column;
  padding-left: var(--space-3);
  border-left: 4px solid var(--color-border);
}

.session--open .session__head {
  border-left-color: var(--color-primary);
}

.session--closed .session__head {
  opacity: 0.7;
}

.session__title {
  font-size: 1.375rem;
  font-weight: 800;
}

.session__subtitle {
  color: var(--color-text-muted);
  font-size: 0.9375rem;
  font-weight: 600;
}

.session--open .session__subtitle {
  color: var(--color-primary);
}

.grid {
  display: grid;
  grid-template-columns: repeat(2, minmax(0, 1fr));
  gap: var(--space-3);
}

@media (min-width: 640px) {
  .grid {
    grid-template-columns: repeat(3, minmax(0, 1fr));
  }
}
</style>
