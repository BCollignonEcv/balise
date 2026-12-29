<script setup lang="ts">
import { Lock, X } from '@lucide/vue'
import type { GameSession } from '~/types/database'

const { game, me } = usePlayerSession()
const { data } = usePlayerGameData()
const clock = useGameClock()
const { gameOver, notStarted, now, deadlineMs, startsAtMs } = clock
const { isSplit, sessionOf, keyOf, keyValidated, stateOf, windowOf, stepLabel, sessionName, numbers } = usePlayerSessions(clock)
const sessionNotice = useSessionOpenedNotice()

const cards = computed(() => data.value.missions.map((mission) => {
  const session = sessionOf(mission)
  // Étape terminée : la mission ne peut plus être réussie. La mission clé, elle, reste ouverte.
  const closed = !!session && !mission.is_key && stateOf(session) === 'closed'
  const progress = missionProgress(mission, data.value.submissions, gameOver.value || closed, data.value.teamSize)
  const done = closed || progress.status === 'refused'
    || (mission.max_validations > 1 ? !progress.open.length : progress.status !== 'todo' && !progress.missing.length)
  return { mission, session, closed, progress, done, number: numbers.value.get(mission.id)! }
}))

/* ---- Onglets : « Fil rouge », puis « Étape 1 », « Étape 2 »… ---- */
interface Step {
  id: string
  label: string
  session: GameSession | null
  locked: boolean
}

const steps = computed<Step[]>(() => {
  if (!isSplit.value) return []
  const list: Step[] = data.value.sessions.map(session => ({
    id: session.id, label: stepLabel(session), session, locked: ['locked', 'upcoming'].includes(stateOf(session)),
  }))
  if (cards.value.some(c => !c.session)) list.unshift({ id: 'all', label: 'Fil rouge', session: null, locked: false })
  return list
})

// useState : l'onglet est retrouvé en revenant d'une mission
const picked = useState<string | null>('missions-step', () => null)
const step = computed<Step | null>(() => {
  const all = steps.value
  const find = (test: (s: Step) => boolean) => all.find(test)
  const is = (...states: string[]) => (s: Step) => !!s.session && states.includes(stateOf(s.session))
  return find(s => s.id === picked.value) ?? find(is('open')) ?? find(is('locked')) ?? find(s => !s.session) ?? find(is('upcoming')) ?? all.at(-1) ?? null
})
// L'onglet choisi tout seul au départ ne change plus sous les doigts du joueur.
watch(() => step.value?.id, id => id && data.value.loaded && (picked.value = id), { immediate: true })

/** Le contenu arrive du côté de l'onglet choisi. */
const move = ref<Record<string, string>>({})
function pickStep(id: string) {
  const at = (s: string | undefined) => steps.value.findIndex(x => x.id === s)
  move.value = { '--from-x': at(id) > at(step.value?.id) ? '28px' : '-28px', '--from-y': '0px' }
  picked.value = id
}

const stepState = computed(() => (step.value?.session ? stateOf(step.value.session) : 'open'))
const key = computed(() => (step.value?.session ? keyOf(step.value.session) : null))
const covered = computed(() => !gameOver.value && !!step.value?.locked)
const keyToSolve = computed(() => (key.value && !keyValidated(step.value!.session!) ? key.value : null))

const title = computed(() => (step.value ? (step.value.session ? sessionName(step.value.session) : 'Fil rouge') : 'Missions'))
const at = (ms: number) => {
  const hour = formatHour(ms, now.value)
  return hour.includes(' à ') ? hour : `à ${hour}`
}
const time = computed(() => {
  const session = step.value?.session
  const w = session ? windowOf(session) : null
  if (!session) return gameOver.value ? 'terminé' : `jusqu’${at(deadlineMs.value)}`
  if (stepState.value === 'closed' || gameOver.value) return 'terminée'
  if (stepState.value === 'locked') return 'à débloquer'
  if (!w) return ''
  return stepState.value === 'upcoming' ? `ouvre ${at(w.opensAt)}` : `jusqu’${at(w.closesAt)}`
})
const opensIn = computed(() => {
  const w = step.value?.session && stepState.value === 'upcoming' ? windowOf(step.value.session) : null
  return w ? { at: at(w.opensAt), in: formatCountdown(w.opensAt - now.value) } : null
})

/** Ce qui reste à faire d'abord ; ce qui est envoyé, réussi ou terminé descend. */
const visible = computed(() =>
  cards.value
    .filter(c => !step.value || (c.session?.id ?? null) === (step.value.session?.id ?? null))
    .sort((a, b) => Number(a.done) - Number(b.done) || a.number - b.number),
)

/** Cartes neutres derrière le voile : rien de vrai n'y est écrit. */
const veiled = computed(() => Math.min(6, Math.max(4, data.value.upcoming.filter(m => m.session_id === step.value?.session?.id).length)))

/* Beaucoup d'étapes : la barre défile, l'onglet choisi reste visible. */
const bar = ref<HTMLElement | null>(null)
watch([() => step.value?.id, bar], async () => {
  await nextTick()
  const tab = bar.value?.querySelector<HTMLElement>('[aria-pressed="true"]')
  if (tab && bar.value) bar.value.scrollLeft = tab.offsetLeft - (bar.value.clientWidth - tab.clientWidth) / 2
}, { flush: 'post' })
</script>

<template>
  <main v-if="game && me" class="page" :style="move">
    <div class="page__in head">
      <PlayerScoreCard :me="me" />
      <div v-if="steps.length > 1" ref="bar" class="steps" role="group" aria-label="Étapes">
        <button
          v-for="s in steps" :key="s.id" type="button" class="steps__tab swell" :aria-pressed="s.id === step?.id"
          :aria-label="s.locked ? `${s.label}, à débloquer` : s.label" @click="pickStep(s.id)"
        >
          {{ s.label }}<Lock v-if="s.locked && !gameOver" :size="14" :stroke-width="2.2" aria-hidden="true" />
        </button>
      </div>
      <div v-if="sessionNotice" class="note opened" role="status">
        <span>{{ sessionNotice }}</span>
        <button type="button" aria-label="Fermer" @click="sessionNotice = null"><X :size="18" aria-hidden="true" /></button>
      </div>
    </div>

    <!-- Étape pas encore révélée -->
    <div v-if="covered && data.loaded" class="covered">
      <div class="covered__cards" aria-hidden="true">
        <span v-for="n in veiled" :key="n" class="covered__card"><i /><span><b /><b /><b /></span></span>
      </div>
      <div :key="step?.id" class="page__in page__in--nav covered__in arrive">
        <div class="step-title"><h1>{{ title }}</h1><span>{{ time }}</span></div>
        <PlayerKeyCard v-if="keyToSolve" :key="keyToSolve.id" :mission="keyToSolve" />
        <p v-if="keyToSolve && opensIn" class="covered__text">Ses missions ouvriront {{ opensIn.at }}, une fois la mission clé réussie.</p>
        <section v-else-if="opensIn" class="card opening">
          <span class="dot"><Lock :size="20" :stroke-width="2.2" aria-hidden="true" /></span>
          <div>
            <h2>{{ key ? 'Étape débloquée' : 'Pas encore ouverte' }}</h2>
            <p class="muted">Ses missions ouvrent {{ opensIn.at }}, dans {{ opensIn.in }}.</p>
          </div>
        </section>
        <p v-else-if="!keyToSolve" class="covered__text">Ses missions ouvriront pendant le jeu.</p>
      </div>
    </div>

    <div v-else :key="step?.id" class="page__in page__in--nav arrive">
      <div class="step-title"><h1>{{ title }}</h1><span class="muted">{{ time }}</span></div>

      <p v-if="notStarted && startsAtMs" class="note">Le jeu commence {{ at(startsAtMs) }} : découvre les missions en attendant !</p>
      <p v-else-if="gameOver" class="muted">Tu peux encore consulter les missions et le classement, mais plus aucune réponse ne peut être envoyée.</p>

      <p v-if="data.error" class="form-error" role="alert">{{ data.error }}</p>
      <p v-else-if="!data.loaded" class="muted">Chargement des missions…</p>
      <p v-else-if="!visible.length" class="muted">Aucune mission ici pour l’instant.</p>

      <div v-else class="list cascade">
        <MissionCard
          v-for="c in visible" :key="c.mission.id" :to="`/j/${game.code}/missions/${c.mission.id}`"
          :number="c.number" :title="c.mission.title" :base-points="c.mission.base_points" :answer-types="c.mission.answer_types"
          :image-url="assetUrl(c.mission.image_path)" :has-bonus="!!c.mission.bonus_label" :max-validations="c.mission.max_validations"
          :answer-rule="c.mission.answer_rule" :answer-format="c.mission.answer_format"
          :progress="c.progress" :closed="c.closed" :done="c.done" :is-key="isSplit && c.mission.is_key && !!c.session"
        />
      </div>
    </div>
  </main>
</template>

<style scoped>
.head {
  flex: none;
  padding-top: calc(16px + env(safe-area-inset-top, 0px));
  padding-right: 16px;
  padding-bottom: 16px;
  padding-left: 16px;
}

.steps {
  position: relative;
  display: flex;
  gap: 2px;
  overflow-x: auto;
  padding: 5px;
  border-radius: 16px;
  background: var(--well);
  box-shadow: inset 0 1px 2px rgba(40, 36, 30, .12);
  scrollbar-width: none;
}

.steps::-webkit-scrollbar {
  display: none;
}

.steps__tab {
  display: flex;
  flex: 1 0 auto;
  align-items: center;
  justify-content: center;
  gap: 4px;
  min-height: 44px;
  padding: 0 10px;
  border: 0;
  border-radius: 11px;
  background: none;
  color: var(--color-text-muted);
  transition: color .2s;
  font-size: 0.875rem;
  font-weight: 600;
  white-space: nowrap;
}

.steps__tab[aria-pressed="true"] {
  color: var(--color-text);
}

.opened {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  padding-right: 6px;
  font-weight: 600;
}

.opened button {
  display: grid;
  flex: none;
  place-items: center;
  width: 44px;
  height: 44px;
  margin: -8px 0;
  padding: 0;
  border: 0;
  background: none;
}

.step-title {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  gap: 12px;
}

.step-title h1 {
  overflow-wrap: anywhere;
  font-size: 1.6875rem;
}

.step-title span {
  flex: none;
  max-width: 55%;
  text-align: right;
}

.list {
  display: flex;
  flex-direction: column;
  gap: 10px;
}

/* ---- Étape cachée ---- */
.covered {
  position: relative;
  display: flex;
  flex: 1;
  overflow: hidden;
  background: #56534D;
  color: #FFFFFF;
}

.covered__in {
  position: relative;
  padding-top: 16px;
}

.covered__text {
  color: #E4E1DA;
}

.covered__cards {
  position: absolute;
  inset: 0;
  display: flex;
  flex-direction: column;
  justify-content: flex-end;
  gap: 10px;
  max-width: 600px;
  margin: 0 auto;
  padding: 0 12px 16px;
  filter: blur(5px);
  opacity: .32;
}

.covered__card {
  display: flex;
  gap: 14px;
  padding: 10px;
  border-radius: 20px;
  background: #FBFAF8;
}

.covered__card i {
  width: 84px;
  height: 84px;
  background: #8E8A81;
}

.covered__card span {
  display: flex;
  flex: 1;
  flex-direction: column;
  justify-content: center;
  gap: 12px;
}

.covered__card b {
  width: 70%;
  height: 12px;
  background: #6B675F;
}

.covered__card b + b {
  width: 50%;
}

.opening {
  display: flex;
  gap: 14px;
  padding: 16px 18px;
  color: var(--color-text);
}

.opening h2 {
  font-size: 1.3125rem;
}
</style>
