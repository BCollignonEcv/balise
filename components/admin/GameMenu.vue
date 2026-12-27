<script setup lang="ts">
import { ChevronDown, ListOrdered, Plus } from '@lucide/vue'

/** Menu latéral d'une partie : onglets, puis missions groupées par session (ordinateur). */
const props = defineProps<{ gameId: string }>()

const route = useRoute()
const { state, groups, answersToReview } = useAdminGame()

const base = computed(() => `/admin/parties/${props.gameId}`)
const tabs = computed(() => [
  { label: 'Partie', to: base.value, active: route.path.includes('/validation/') || route.path.replace(/\/$/, '') === base.value },
  { label: 'Équipes', to: `${base.value}/equipes`, active: route.path.includes('/equipes') },
  { label: 'Thème', to: `${base.value}/theme`, active: route.path.includes('/theme') },
  { label: 'Réglages', to: `${base.value}/reglages`, active: route.path.includes('/reglages') },
])

/** Numéro de chaque mission, dans l'ordre du menu. */
const numbers = computed(() => new Map(groups.value.flatMap(g => g.missions).map((m, i) => [m.id, i + 1])))

/** L'onglet Correction reste ouvert quand on change de mission. */
const tab = computed(() => (route.query.onglet === 'correction' ? { onglet: 'correction' } : {}))

const folded = useState<Record<string, boolean>>('admin-menu-folded', () => ({}))
const groupToReview = (missions: { id: string }[]) => missions.reduce((sum, m) => sum + (answersToReview.value.get(m.id) ?? 0), 0)

function countLabel(count: number) {
  return `${count} réponse${count > 1 ? 's' : ''} à valider`
}
</script>

<template>
  <nav class="menu" aria-label="Partie">
    <div class="menu__top">
      <AdminBrand />
      <NuxtLink to="/admin" class="menu__all">Mes parties</NuxtLink>
    </div>

    <div class="menu__tabs">
      <NuxtLink
        v-for="t in tabs"
        :key="t.to"
        :to="t.to"
        class="menu__tab"
        :class="{ 'is-active': t.active }"
        :aria-current="t.active ? 'page' : undefined"
      >
        {{ t.label }}
      </NuxtLink>
    </div>

    <div class="menu__bar">
      <span>Missions</span>
      <NuxtLink v-if="state.missions.length > 1" :to="`${base}/missions`" class="menu__organize">
        <ListOrdered :size="16" aria-hidden="true" /> Organiser
      </NuxtLink>
    </div>

    <p v-if="state.error" class="form-error" role="alert">{{ state.error }}</p>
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
          <span v-if="folded[group.key] && groupToReview(group.missions)" class="count">
            <span aria-hidden="true">{{ groupToReview(group.missions) }}</span>
            <span class="visually-hidden">{{ countLabel(groupToReview(group.missions)) }}</span>
          </span>
          <ChevronDown :size="16" class="group__chevron" aria-hidden="true" />
        </button>
      </h2>
      <ol v-show="groups.length === 1 || !folded[group.key]" class="group__list">
        <li v-for="m in group.missions" :key="m.id">
          <NuxtLink :to="{ path: `${base}/missions/${m.id}`, query: tab }" class="mission" active-class="is-active">
            <span class="mission__number">{{ numbers.get(m.id) }}</span>
            <span class="mission__title">{{ m.title }}</span>
            <span v-if="answersToReview.get(m.id)" class="count">
              <span aria-hidden="true">{{ answersToReview.get(m.id) }}</span>
              <span class="visually-hidden">{{ countLabel(answersToReview.get(m.id)!) }}</span>
            </span>
          </NuxtLink>
        </li>
      </ol>
    </section>

    <AppButton class="menu__add" :to="`${base}/missions/nouvelle`" variant="outline" block>
      <Plus :size="18" aria-hidden="true" /> Ajouter une mission
    </AppButton>
  </nav>
</template>

<style scoped>
.menu {
  display: flex;
  flex-direction: column;
  padding: 24px 14px 28px 24px;
  font-size: 0.9375rem;
}

.menu__top {
  display: flex;
  align-items: center;
  justify-content: space-between;
}

.menu__all {
  display: inline-flex;
  align-items: center;
  min-height: var(--tap-min);
  color: var(--color-text-muted);
  font-size: 0.875rem;
}

.menu__tabs {
  display: flex;
  gap: 2px;
  margin-top: 12px;
  padding: 4px;
  border-radius: 12px;
  background: var(--admin-tabs-bg);
}

.menu__tab {
  flex: 1 1 auto;
  padding: 9px 4px;
  border-radius: 9px;
  color: var(--color-text-muted);
  font-size: 0.875rem;
  font-weight: 500;
  text-align: center;
  text-decoration: none;
}

.menu__tab.is-active {
  background: var(--color-surface);
  box-shadow: 0 1px 3px rgba(40, 36, 30, .22);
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

.menu__organize {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  min-height: var(--tap-min);
  color: var(--color-text);
  font-weight: 600;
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
  transition: transform 0.15s;
}

.group__toggle[aria-expanded='false'] .group__chevron {
  transform: rotate(-90deg);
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
  background: var(--color-surface);
  box-shadow: 0 1px 3px rgba(40, 36, 30, .22);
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

.menu .menu__add {
  margin-top: 18px;
  background: transparent;
}
</style>
