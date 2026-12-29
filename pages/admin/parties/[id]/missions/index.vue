<script setup lang="ts">
import { CalendarClock, GripVertical, Plus } from '@lucide/vue'
import type { Game, GameSession, Mission } from '~/types/database'

definePageMeta({ layout: 'partie' })

const route = useRoute()
const supabase = useAdminSupabase()
const gameId = route.params.id as string
const base = `/admin/parties/${gameId}`
const sessionAdmin = useSessionAdmin(gameId)
const { state: menu, refresh: refreshMenu } = useAdminGame()

const game = ref<Pick<Game, 'id' | 'name' | 'mode' | 'starts_at'> | null>(null)
const missions = ref<Mission[]>([])
const sessions = ref<GameSession[]>([])
const loading = ref(true)
const error = ref<string | null>(null)

useHead(() => ({ title: `Missions · ${game.value?.name ?? 'Partie'} · Admin Balise` }))

const isSplit = computed(() => hasSessions(game.value, sessions.value))
const startsAtMs = computed(() => (game.value?.starts_at ? new Date(game.value.starts_at).getTime() : null))
const totalBase = computed(() => missions.value.reduce((sum, m) => sum + m.base_points * m.max_validations, 0))
const groups = computed(() => groupMissions(missions.value, sessions.value, isSplit.value))
const numbers = computed(() => new Map(groups.value.flatMap(g => g.missions).map((m, i) => [m.id, i + 1])))

function hours(session: GameSession) {
  const w = sessionWindow(session, startsAtMs.value)
  return w ? `${formatTime(w.opensAt)} à ${formatTime(w.closesAt)}` : formatSessionOffsets(session)
}

async function load() {
  try {
    const [gameRes, missionsRes, sessionList] = await Promise.all([
      supabase.from('games').select('id, name, mode, starts_at').eq('id', gameId).maybeSingle(),
      supabase.from('missions').select('*').eq('game_id', gameId).order('position').order('created_at'),
      sessionAdmin.list(),
    ])
    if (gameRes.error || missionsRes.error) error.value = friendlyError(gameRes.error ?? missionsRes.error)
    else if (!gameRes.data) error.value = 'Partie introuvable.'
    else {
      game.value = gameRes.data
      missions.value = missionsRes.data as Mission[]
      sessions.value = sessionList
    }
  }
  catch (e) {
    error.value = friendlyError(e)
  }
  loading.value = false
}

/* ---- Déplacement (souris, doigt ou clavier) ---- */
const { saving, error: moveError, announcement, moveTo, moveBy } = useMissionOrder({ gameId: () => gameId, missions, groups, reload: load })
watch(saving, busy => busy || refreshMenu())
watch(moveError, message => (error.value = message))

// Rangées depuis le menu pendant que cette page est ouverte
const orderOf = (list: Pick<Mission, 'id' | 'session_id'>[]) => list.map(m => `${m.id}:${m.session_id}`).join()
watch(() => orderOf(menu.value.missions), (order) => {
  if (menu.value.loaded && !loading.value && !saving.value && order !== orderOf(missions.value)) load()
})

/** Flèches haut et bas sur la poignée. */
async function onKey(event: KeyboardEvent, mission: Mission) {
  const delta = event.key === 'ArrowUp' ? -1 : event.key === 'ArrowDown' ? 1 : 0
  if (!delta) return
  event.preventDefault()
  const handle = event.currentTarget as HTMLElement
  if (!await moveBy(mission.id, delta)) return
  // En changeant de section, la ligne est recréée : on retrouve sa poignée.
  ;(handle.isConnected ? handle : document.getElementById(`poignee-${mission.id}`))?.focus()
}

useDragLists({
  item: '.missions .mission',
  list: '.missions',
  disabled: saving,
  onMove: moveTo,
})

onMounted(load)
</script>

<template>
  <div class="page">
    <AdminTopBar title="Missions" :subtitle="game?.name" />

    <p v-if="error" class="form-error" role="alert">{{ error }}</p>
    <p v-if="loading" class="empty">Chargement…</p>

    <template v-else-if="game">
      <div class="split">
      <div class="split__main">
      <p v-if="!missions.length && !isSplit" class="empty">Aucune mission pour l’instant. Ajoute la première !</p>
      <p class="visually-hidden" role="status">{{ announcement }}</p>

      <div :class="{ deck: isSplit }">
      <section v-for="group in groups" v-show="isSplit || missions.length" :key="group.key" class="panel">
        <header v-if="isSplit" class="group__head">
          <div>
            <h2 class="panel__title">{{ group.session?.label ?? 'Fil rouge' }}</h2>
            <p class="muted">{{ group.session ? hours(group.session) : 'Toute la partie' }}</p>
          </div>
          <NuxtLink
            :to="{ path: `${base}/missions/nouvelle`, query: group.session ? { session: group.session.id } : {} }"
            class="group__add"
          >
            <Plus :size="16" aria-hidden="true" /> Mission
            <span class="visually-hidden">dans {{ group.session?.label ?? 'le fil rouge' }}</span>
          </NuxtLink>
        </header>

        <ol class="missions" :data-key="group.key" :class="{ 'is-empty': !group.missions.length }">
          <li v-for="mission in group.missions" :key="mission.id" class="mission" :data-id="mission.id">
            <button
              :id="`poignee-${mission.id}`"
              type="button"
              class="drag-handle"
              :aria-label="`Déplacer « ${mission.title} » : flèches haut et bas`"
              :aria-disabled="saving"
              @keydown="onKey($event, mission)"
            >
              <GripVertical :size="20" aria-hidden="true" />
            </button>
            <NuxtLink :to="`${base}/missions/${mission.id}`" class="mission__main" draggable="false">
              <span class="mission__number">{{ numbers.get(mission.id) }}</span>
              <span class="mission__thumb" :class="{ placeholder: !mission.image_path }">
                <img v-if="mission.image_path" :src="assetUrl(mission.image_path)!" alt="" loading="lazy" draggable="false">
              </span>
              <span class="mission__text">
                <span class="mission__title">{{ mission.title }}</span>
                <span class="mission__details">
                  <AnswerTypeIcon :types="mission.answer_types" />
                  {{ mission.base_points }} pts<template v-if="mission.max_validations > 1">, jusqu’à {{ mission.max_validations }} fois</template>
                  <template v-if="mission.validation_mode === 'auto'"> · automatique</template>
                  <template v-if="mission.bonus_label"> · bonus</template>
                  <strong v-if="isSplit && mission.is_key && mission.session_id"> · mission clé</strong>
                </span>
              </span>
            </NuxtLink>
          </li>
        </ol>
      </section>
      </div>

      </div>

      <aside class="split__side" aria-label="Actions">
        <section class="panel side-card">
          <h2 class="panel__title">Organiser</h2>
          <p v-if="missions.length" class="summary">
            {{ missions.length }} mission{{ missions.length > 1 ? 's' : '' }},
            {{ totalBase }} pts de base au maximum, hors bonus.
          </p>
          <p v-if="missions.length > 1" class="summary">
            Glisse la poignée pour changer l’ordre<template v-if="isSplit"> ou la session</template>.
          </p>
          <AdminActionButton variant="dark" :icon="Plus" :to="`${base}/missions/nouvelle`">Ajouter une mission</AdminActionButton>
          <AdminActionButton :icon="CalendarClock" :to="`${base}/reglages`">{{ isSplit ? 'Modifier les sessions' : 'Créer des sessions' }}</AdminActionButton>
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
  padding: 0 var(--space-4) var(--space-4);
}

.empty {
  padding: var(--space-8) var(--space-4);
  color: var(--color-text-muted);
  text-align: center;
}

.summary,
.muted {
  color: var(--color-text-muted);
}

/* Écran étroit : les actions passent au-dessus */
@media (max-width: 1159px) {
  .split__side {
    order: -1;
  }
}

.panel {
  padding: 18px 20px 10px;
  background: var(--color-surface);
}

.group__head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: var(--space-3);
  padding-bottom: 8px;
}

.group__add {
  display: inline-flex;
  flex: none;
  align-items: center;
  gap: 6px;
  min-height: var(--tap-min);
  color: var(--color-text);
  font-weight: 600;
}

.missions {
  margin: 0;
  padding: 0;
  list-style: none;
}

/* Une section vide reste une cible pour déposer une mission */
.missions.is-empty {
  min-height: 60px;
  margin-bottom: 10px;
  border: 1px dashed var(--control-border);
  border-radius: var(--radius-md);
}

.mission {
  display: flex;
  align-items: center;
  border-top: 1px solid var(--color-border);
  background: var(--color-surface);
}

.mission__main {
  display: flex;
  flex: 1;
  align-items: center;
  gap: 12px;
  min-width: 0;
  padding: 8px 0;
  color: inherit;
  text-decoration: none;
}

.mission__main:hover .mission__title {
  text-decoration: underline;
}

.mission__number {
  flex: none;
  width: 20px;
  color: var(--color-text-muted);
}

.mission__thumb {
  flex: none;
  width: 64px;
  aspect-ratio: 4 / 3;
  overflow: hidden;
}

.mission__thumb img {
  width: 100%;
  height: 100%;
  object-fit: cover;
}

.mission__text {
  min-width: 0;
}

.mission__title {
  display: block;
  font-weight: 600;
  overflow-wrap: anywhere;
}

.mission__details {
  color: var(--color-text-muted);
  font-size: 0.875rem;
}

.mission__details :deep(svg) {
  vertical-align: -3px;
}

.mission__details strong {
  color: var(--color-text);
  font-weight: 600;
}
</style>
