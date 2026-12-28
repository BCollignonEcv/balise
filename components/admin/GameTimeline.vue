<script setup lang="ts">
import type { Game, GameSession, Mission, TeamSubmission } from '~/types/database'

/** Déroulé de la partie : une barre par session, à ses horaires, remplie selon les missions corrigées. */
const props = defineProps<{
  game: Game
  sessions: GameSession[]
  missions: Mission[]
  submissions: TeamSubmission[]
}>()

const now = ref(Date.now())
let timer: ReturnType<typeof setInterval> | undefined
onMounted(() => (timer = setInterval(() => (now.value = Date.now()), 30_000)))
onBeforeUnmount(() => clearInterval(timer))

const MINUTE = 60_000
const split = computed(() => hasSessions(props.game, props.sessions))
/** Début connu : l'axe montre les heures ; sinon, la durée depuis le lancement. */
const start = computed(() => (props.game.starts_at ? new Date(props.game.starts_at).getTime() : null))
const total = computed(() => (start.value !== null
  ? Math.max(1, (new Date(props.game.deadline_at).getTime() - start.value) / MINUTE)
  : Math.max(60, ...props.sessions.map(s => s.end_offset_min))))
const over = computed(() => props.game.status === 'finished' || now.value >= new Date(props.game.deadline_at).getTime())

type State = 'todo' | 'done' | 'none'
const states = computed(() => new Map(props.missions.map((m): [string, State] => {
  const own = props.submissions.filter(s => s.mission_id === m.id)
  if (own.some(s => itemsToReview(s))) return [m.id, 'todo']
  // Sans réponse, il n'y a rien à corriger, mais ce n'est définitif qu'une fois la partie finie.
  return [m.id, own.length || over.value ? 'done' : 'none']
})))
const count = (list: Mission[], state: State) => list.filter(m => states.value.get(m.id) === state).length

const percent = (minutes: number) => Math.min(100, Math.max(0, (minutes / total.value) * 100))

const rows = computed(() => groupMissions(props.missions, props.sessions, split.value)
  .filter(g => g.session || g.missions.length)
  .map((g) => {
    const left = percent(g.session?.start_offset_min ?? 0)
    const done = count(g.missions, 'done')
    const todo = count(g.missions, 'todo')
    return {
      key: g.key,
      label: g.session?.label ?? (split.value ? 'Fil rouge' : 'Toute la partie'),
      left,
      width: Math.max(2, percent(g.session?.end_offset_min ?? total.value) - left),
      fill: g.missions.length ? (done / g.missions.length) * 100 : 0,
      todo,
      text: todo ? `${todo} à corriger`
        : !g.missions.length ? 'Aucune mission'
            : done === g.missions.length ? 'Corrigée' : done ? `${done} sur ${g.missions.length}` : 'Pas de réponse',
    }
  }))

const longDay = new Intl.DateTimeFormat('fr-FR', { day: 'numeric', month: 'short' })
const ticks = computed(() => [0, 1, 2, 3, 4].map((i) => {
  const minutes = (total.value / 4) * i
  if (start.value === null) return formatOffset(Math.round(minutes))
  const at = start.value + minutes * MINUTE
  return total.value > 26 * 60 ? longDay.format(at) : formatTime(at)
}))
const nowAt = computed(() => {
  if (start.value === null || over.value || now.value < start.value) return null
  return percent((now.value - start.value) / MINUTE)
})
const doneCount = computed(() => count(props.missions, 'done'))
</script>

<template>
  <section class="panel timeline">
    <div class="timeline__head">
      <h2 class="panel__title">Déroulé</h2>
      <span class="muted">{{ doneCount }} mission{{ doneCount > 1 ? 's' : '' }} corrigée{{ doneCount > 1 ? 's' : '' }} sur {{ missions.length }}</span>
    </div>
    <ul class="timeline__rows">
      <li v-for="r in rows" :key="r.key" class="line">
        <span class="line__name">{{ r.label }}</span>
        <span class="line__track" aria-hidden="true">
          <span class="line__bar" :style="{ left: `${r.left}%`, width: `${r.width}%` }"><span :style="{ width: `${r.fill}%` }" /></span>
          <span v-if="nowAt !== null" class="line__now" :style="{ left: `${nowAt}%` }" />
        </span>
        <span class="line__state" :class="{ 'is-todo': r.todo }">{{ r.text }}</span>
      </li>
    </ul>
    <div class="line line--axis" aria-hidden="true">
      <span class="line__ticks"><span v-for="(t, i) in ticks" :key="i">{{ t }}</span></span>
    </div>
  </section>
</template>

<style scoped>
.timeline {
  padding: 22px 24px 18px;
  background: var(--color-surface);
}

.timeline__head {
  display: flex;
  flex-wrap: wrap;
  align-items: baseline;
  justify-content: space-between;
  gap: 4px 12px;
  margin-bottom: 14px;
}

.muted {
  color: var(--color-text-muted);
}

.timeline__rows {
  display: grid;
  gap: 12px;
  margin: 0;
  padding: 0;
  list-style: none;
}

.line {
  display: grid;
  grid-template-columns: 120px minmax(0, 1fr) 104px;
  align-items: center;
  gap: 14px;
}

.line__name {
  font-weight: 600;
  overflow-wrap: anywhere;
}

.line__track {
  position: relative;
  height: 30px;
}

.line__bar {
  position: absolute;
  top: 0;
  bottom: 0;
  overflow: hidden;
  border-radius: 9px;
  background: #D9D4CB;
}

.line__bar span {
  display: block;
  height: 100%;
  background: #1C1B19;
}

/* Heure actuelle */
.line__now {
  position: absolute;
  top: -6px;
  bottom: -6px;
  width: 2px;
  background: var(--color-text-muted);
}

.line__state {
  color: var(--color-text-muted);
  text-align: right;
}

.line__state.is-todo {
  color: var(--admin-todo-text);
}

.line--axis {
  margin-top: 8px;
}

.line__ticks {
  display: flex;
  grid-column: 2;
  justify-content: space-between;
  color: var(--color-text-muted);
  font-size: 0.8125rem;
}

@media (max-width: 640px) {
  .timeline {
    padding: 18px 16px 14px;
  }

  .line {
    grid-template-columns: minmax(0, 1fr) auto;
    gap: 4px 12px;
  }

  .line__track {
    grid-row: 2;
    grid-column: 1 / -1;
    height: 22px;
  }

  .line__ticks {
    grid-column: 1 / -1;
  }
}
</style>
