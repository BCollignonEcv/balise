<script setup lang="ts">
import { ArrowLeft, CalendarClock, ChevronDown, Flag, Plus, Settings } from '@lucide/vue'

/** Menu latéral d'une partie : onglets, puis missions groupées par session (ordinateur). */
const props = defineProps<{ gameId: string }>()

const route = useRoute()
const { state, groups, numbers, answersToReview, refresh } = useAdminGame()

const base = computed(() => `/admin/parties/${props.gameId}`)
const onDashboard = computed(() => route.path.includes('/validation/') || route.path.replace(/\/$/, '') === base.value)
const tabs = computed(() => [
  { label: 'Équipes', to: `${base.value}/equipes`, active: route.path.includes('/equipes') },
  { label: 'Réglages', icon: Settings, to: `${base.value}/reglages`, active: route.path.includes('/reglages') || route.path.includes('/theme') },
])

/** L'onglet Correction reste ouvert quand on change de mission. */
const tab = computed(() => (route.query.onglet === 'correction' ? { onglet: 'correction' } : {}))

const folded = useState<Record<string, boolean>>('admin-menu-folded', () => ({}))
const groupToReview = (missions: { id: string }[]) => missions.reduce((sum, m) => sum + (answersToReview.value.get(m.id) ?? 0), 0)

/* ---- Ranger les missions : on glisse la ligne entière, ou Alt + flèches au clavier ---- */
const missions = computed({ get: () => state.value.missions, set: list => (state.value.missions = list) })
const { saving, error: moveError, announcement, moveTo, moveBy } = useMissionOrder({
  gameId: () => props.gameId, missions, groups, reload: refresh,
})
useDragLists({
  item: '.menu .mission-row', list: '.menu .group__list', zone: '.group', handle: '.menu .mission', disabled: saving, onMove: moveTo,
})

/** Les lignes ne glissent que si l'ordre change : pas quand une session s'ouvre ou se replie. */
const sorting = ref(false)
let sortingTimer: ReturnType<typeof setTimeout> | undefined
watch(() => groups.value.map(g => g.missions.map(m => m.id).join()).join('|'), () => {
  sorting.value = true
  clearTimeout(sortingTimer)
  sortingTimer = setTimeout(() => (sorting.value = false), 350)
})
onBeforeUnmount(() => clearTimeout(sortingTimer))

async function onKey(event: KeyboardEvent, id: string) {
  const delta = event.key === 'ArrowUp' ? -1 : event.key === 'ArrowDown' ? 1 : 0
  if (!delta || !event.altKey) return
  event.preventDefault()
  if (await moveBy(id, delta)) document.querySelector<HTMLElement>(`.menu .mission-row[data-id="${id}"] a`)?.focus()
}

/* ---- Ajouter une mission ou une session ---- */
const adding = ref(false)
const addBox = ref<HTMLElement | null>(null)
watch(() => route.fullPath, () => (adding.value = false))
function onOutside(event: Event) {
  if (adding.value && !addBox.value?.contains(event.target as Node)) adding.value = false
}
function closeAdd() {
  if (!adding.value) return
  adding.value = false
  addBox.value?.querySelector<HTMLElement>('.menu__add')?.focus()
}
// Sur le document : Safari ne donne pas le focus à un bouton qu'on vient de cliquer.
const onEscape = (event: KeyboardEvent) => {
  if (event.key === 'Escape') closeAdd()
}
onMounted(() => {
  document.addEventListener('pointerdown', onOutside)
  document.addEventListener('keydown', onEscape)
})
onBeforeUnmount(() => {
  document.removeEventListener('pointerdown', onOutside)
  document.removeEventListener('keydown', onEscape)
})

function countLabel(count: number) {
  return `${count} réponse${count > 1 ? 's' : ''} à valider`
}
</script>

<template>
  <nav class="menu" aria-label="Partie">
    <div class="menu__tabs">
      <AdminBrand
        :to="base"
        class="menu__brand swell"
        :class="{ 'is-active': onDashboard }"
        title="Tableau de bord"
        aria-label="Balise, tableau de bord de la partie"
        :aria-current="onDashboard ? 'page' : undefined"
      />
      <NuxtLink
        v-for="t in tabs"
        :key="t.to"
        :to="t.to"
        class="menu__tab swell"
        :title="t.icon ? t.label : undefined"
        :class="{ 'is-active': t.active }"
        :aria-current="t.active ? 'page' : undefined"
      >
        <template v-if="t.icon">
          <component :is="t.icon" :size="19" aria-hidden="true" /><span class="visually-hidden">{{ t.label }}</span>
        </template>
        <template v-else>{{ t.label }}</template>
      </NuxtLink>
    </div>

    <div class="menu__bar">
      <span>Missions</span>
    </div>

    <p class="visually-hidden" role="status">{{ announcement }}</p>
    <p v-if="state.error || moveError" class="form-error" role="alert">{{ state.error || moveError }}</p>
    <p v-else-if="state.loaded && !state.missions.length" class="menu__empty">Aucune mission pour l’instant.</p>

    <section v-for="group in groups" :key="group.key" class="group">
      <h2 v-if="groups.length > 1" class="group__title">
        <button
          type="button"
          class="group__toggle"
          :aria-expanded="!folded[group.key]"
          @click="folded[group.key] = !folded[group.key]"
        >
          <span class="group__label">{{ group.session?.label ?? 'Fil rouge' }}</span>
          <Transition name="tally">
            <span v-if="folded[group.key] && groupToReview(group.missions)" class="count">
              <span aria-hidden="true">{{ groupToReview(group.missions) }}</span>
              <span class="visually-hidden">{{ countLabel(groupToReview(group.missions)) }}</span>
            </span>
          </Transition>
          <ChevronDown :size="16" class="group__chevron" aria-hidden="true" />
        </button>
      </h2>
      <div class="group__fold" :class="{ 'is-folded': groups.length > 1 && folded[group.key] }">
        <div class="group__clip">
          <TransitionGroup
            :name="sorting ? 'shift' : 'still'" tag="ol"
            class="group__list" :class="{ 'is-empty': !group.missions.length }" :data-key="group.key" :data-folded="folded[group.key]"
          >
            <li v-for="m in group.missions" :key="m.id" class="mission-row" :data-id="m.id">
              <NuxtLink
                draggable="false" aria-keyshortcuts="Alt+ArrowUp Alt+ArrowDown" @keydown="onKey($event, m.id)"
                :to="{ path: `${base}/missions/${m.id}`, query: tab }" class="mission swell" active-class="is-active">
                <span class="mission__number">{{ numbers.get(m.id) }}</span>
                <span class="mission__title">{{ m.title }}</span>
                <span v-if="answersToReview.get(m.id)" class="count">
                  <span aria-hidden="true">{{ answersToReview.get(m.id) }}</span>
                  <span class="visually-hidden">{{ countLabel(answersToReview.get(m.id)!) }}</span>
                </span>
              </NuxtLink>
            </li>
          </TransitionGroup>
        </div>
      </div>
    </section>

    <div ref="addBox" class="add">
      <AppButton class="menu__add" variant="outline" block :aria-expanded="adding" @click="adding = !adding">
        <Plus :size="18" class="add__plus" :class="{ 'is-open': adding }" aria-hidden="true" /> Ajouter
      </AppButton>
      <Transition name="unfold">
        <div v-if="adding" class="add__choices">
          <NuxtLink :to="`${base}/missions/nouvelle`" class="add__choice press"><Flag :size="18" aria-hidden="true" /> Une mission</NuxtLink>
          <NuxtLink :to="{ path: `${base}/reglages`, query: { ajouter: 'session' } }" class="add__choice press"><CalendarClock :size="18" aria-hidden="true" /> Une session</NuxtLink>
        </div>
      </Transition>
    </div>

    <NuxtLink to="/admin" class="menu__all"><ArrowLeft :size="16" aria-hidden="true" /> Mes parties</NuxtLink>
  </nav>
</template>

<style scoped>
.menu {
  display: flex;
  flex-direction: column;
  min-height: 100%;
  padding: 24px 14px 28px 24px;
  font-size: 0.9375rem;
}

.menu__tabs {
  display: flex;
  align-items: center;
  gap: 2px;
  padding: 4px;
  border-radius: 12px;
  background: var(--admin-tabs-bg);
}

.menu__tabs .menu__brand {
  flex: none;
  gap: 7px;
  min-height: 38px;
  padding: 0 12px 0 9px;
  border-radius: 9px;
  font-size: 1.25rem;
  transition: background 0.15s;
}

.menu__brand:hover {
  background: rgba(255, 255, 255, .45);
}

.menu__tabs .menu__brand.is-active {
  background: none;
}

.menu__brand :deep(.brand__dot) {
  width: 11px;
  height: 11px;
}

.menu__tab {
  position: relative;
  display: grid;
  flex: 1 1 auto;
  place-items: center;
  min-height: 38px;
  padding: 0 8px;
  border-radius: 9px;
  color: var(--color-text-muted);
  font-size: 0.875rem;
  font-weight: 500;
  text-decoration: none;
  transition: background 0.15s, color 0.15s;
}

.menu__tab:hover {
  background: rgba(255, 255, 255, .45);
  color: var(--color-text);
}

.menu__tab.is-active {
  background: none;
  color: var(--color-text);
}

/* Tout en bas du menu, ou à la suite d'une longue liste */
.menu__all {
  display: inline-flex;
  align-items: center;
  align-self: start;
  gap: 8px;
  min-height: var(--tap-min);
  margin: auto 0 -12px -10px;
  padding: 0 10px;
  border-radius: 9px;
  color: var(--color-text-muted);
  font-weight: 500;
  text-decoration: none;
  transition: background 0.15s, color 0.15s;
}

.menu__all:hover {
  background: rgba(255, 255, 255, .45);
  color: var(--color-text);
}

.menu__bar {
  display: flex;
  align-items: center;
  justify-content: space-between;
  min-height: var(--tap-min);
  margin-top: 10px;
  color: var(--color-text-muted);
  font-size: 0.875rem;
}

.menu__empty {
  color: var(--color-text-muted);
}

.group + .group {
  margin-top: 8px;
}

.group__toggle {
  display: flex;
  align-items: center;
  gap: 8px;
  width: 100%;
  min-height: 36px;
  padding: 0;
  border: none;
  background: none;
  color: var(--color-text);
  font: inherit;
  font-size: 1.1875rem;
  text-align: left;
}

.group__label {
  flex: 1;
}

.group__chevron {
  flex: none;
  color: var(--color-text-muted);
  transition: transform .28s var(--glide);
}

.group__toggle[aria-expanded='false'] .group__chevron {
  transform: rotate(-90deg);
}

/* Ouvrir, replier : la hauteur glisse et tout ce qui suit l'accompagne */
.group__fold {
  display: grid;
  grid-template-rows: 1fr;
  transition: grid-template-rows .28s var(--glide), opacity .2s, visibility .28s;
}

.group__fold.is-folded {
  grid-template-rows: 0fr;
  opacity: 0;
  visibility: hidden;
}

/* Déborde un peu pour ne pas couper le fond et l'ombre de la mission ouverte */
.group__clip {
  min-width: 0;
  min-height: 0;
  margin: -4px -10px;
  padding: 4px 10px;
  overflow: hidden;
}

.tally-enter-active,
.tally-leave-active {
  transition: opacity .15s;
}

.tally-enter-from,
.tally-leave-to {
  opacity: 0;
}

.group__list {
  margin: 0;
  padding: 0;
  list-style: none;
}

.mission {
  display: flex;
  align-items: baseline;
  gap: 10px;
  margin: 0 -10px;
  padding: 6px 10px;
  border-radius: 9px;
  color: var(--color-text);
  text-decoration: none;
}

.mission:hover {
  background: rgba(211, 207, 198, .55);
}

.mission.is-active {
  background: none;
  font-weight: 600;
}

.mission__number {
  flex: none;
  width: 18px;
  color: var(--color-text-muted);
  font-size: 0.8125rem;
}

.mission__title {
  flex: 1;
  min-width: 0;
}

.count {
  flex: none;
  color: var(--admin-todo-text);
  font-family: var(--font-body);
  font-size: 0.9375rem;
  font-weight: 700;
}

.mission {
  user-select: none;
}

/* Session sans mission : la place d'une ligne, exactement là où elle va se poser */
.group__list.is-empty {
  height: 33px;
  margin: 0 -10px;
  border-radius: 9px;
  box-shadow: inset 0 0 0 1px #C2BCB0;
  transition: background .15s, box-shadow .15s;
}

.group.drag-over .group__list.is-empty {
  background: var(--color-surface);
  box-shadow: inset 0 0 0 2px var(--color-text);
}

/* Session repliée : c'est son titre qui s'allume */
.group__toggle {
  position: relative;
}

.group.drag-over .group__toggle[aria-expanded='false']::before {
  position: absolute;
  inset: 0 -10px;
  z-index: -1;
  border-radius: 9px;
  background: var(--color-surface);
  box-shadow: inset 0 0 0 2px var(--color-text);
  content: '';
}

.group__title {
  isolation: isolate;
}

.shift-move {
  transition: transform .3s var(--glide);
}

.add {
  margin-top: 18px;
}

.menu .menu__add {
  background: transparent;
}

.add__plus {
  transition: transform .3s var(--spring);
}

.add__plus.is-open {
  transform: rotate(45deg);
}

.add__choices {
  display: grid;
  gap: 4px;
  margin-top: 6px;
  padding: 5px;
  border-radius: 14px;
  background: var(--color-surface);
  box-shadow: var(--admin-shadow);
  transform-origin: top;
}

.add__choice {
  display: flex;
  align-items: center;
  gap: 10px;
  min-height: 44px;
  padding: 0 12px;
  border-radius: 10px;
  color: var(--color-text);
  font-weight: 600;
  text-decoration: none;
}

.add__choice:hover {
  background: #EFECE5;
}

.unfold-enter-active {
  transition: transform .26s var(--spring), opacity .15s;
}

.unfold-leave-active {
  transition: transform .14s ease-in, opacity .14s;
}

.unfold-enter-from,
.unfold-leave-to {
  opacity: 0;
  transform: translateY(-8px) scale(.94);
}
</style>
