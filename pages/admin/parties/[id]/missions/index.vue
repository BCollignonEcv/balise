<script setup lang="ts">
import { ArrowDown, ArrowUp, FolderInput, Pencil, Plus } from '@lucide/vue'
import type { Game, GameSession, Mission } from '~/types/database'
import type { SessionFormValues } from '~/composables/useSessionAdmin'

definePageMeta({ layout: 'admin' })

const route = useRoute()
const supabase = useAdminSupabase()
const gameId = route.params.id as string
const sessionAdmin = useSessionAdmin(gameId)

const game = ref<Pick<Game, 'id' | 'name' | 'mode' | 'starts_at'> | null>(null)
const missions = ref<Mission[]>([])
const sessions = ref<GameSession[]>([])
const loading = ref(true)
const error = ref<string | null>(null)
const reordering = ref(false)

useHead(() => ({ title: `Missions · ${game.value?.name ?? 'Partie'} · Admin Balise` }))

const isSplit = computed(() => game.value?.mode === 'split')
const startsAtMs = computed(() => (game.value?.starts_at ? new Date(game.value.starts_at).getTime() : null))
const totalBase = computed(() => missions.value.reduce((sum, m) => sum + m.base_points * m.max_validations, 0))

interface MissionGroup {
  key: string
  session: GameSession | null
  missions: Mission[]
}

/** Partie splitée : le fil rouge (toute la partie) puis une section par session. Classique : une seule liste. */
const groups = computed<MissionGroup[]>(() => {
  if (!isSplit.value) return [{ key: 'all', session: null, missions: missions.value }]
  const known = new Set(sessions.value.map(s => s.id))
  return [
    { key: 'all', session: null, missions: missions.value.filter(m => !m.session_id || !known.has(m.session_id)) },
    ...sessions.value.map(session => ({
      key: session.id,
      session,
      missions: missions.value.filter(m => m.session_id === session.id),
    })),
  ]
})

function keyMission(session: GameSession) {
  return missions.value.find(m => m.is_key && m.session_id === session.id) ?? null
}

function realHours(session: GameSession) {
  const w = sessionWindow(session, startsAtMs.value)
  return w ? `${formatTime(w.opensAt)} – ${formatTime(w.closesAt)}` : null
}

async function load() {
  loading.value = true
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

/** Échange une mission avec sa voisine dans la même section, puis enregistre l'ordre complet. */
async function move(group: MissionGroup, index: number, delta: -1 | 1) {
  const a = group.missions[index]
  const b = group.missions[index + delta]
  if (!a || !b) return
  const previous = [...missions.value]
  const next = [...missions.value]
  const ia = next.indexOf(a)
  const ib = next.indexOf(b)
  ;[next[ia], next[ib]] = [b, a]
  missions.value = next
  reordering.value = true
  const { error: err } = await supabase.rpc('reorder_missions', {
    p_game_id: gameId,
    p_mission_ids: next.map(m => m.id),
  })
  reordering.value = false
  if (err) {
    missions.value = previous
    error.value = friendlyError(err)
  }
}

/* ---- Déplacement entre le fil rouge et les sessions ---- */
const movingId = ref<string | null>(null)

/** Déplace une mission (en fin de section cible). Une mission clé perd ce rôle en quittant sa session. */
async function moveToGroup(mission: Mission, select: HTMLSelectElement) {
  const sessionId = select.value || null
  // Le menu reflète l'état enregistré : il ne change qu'après succès.
  select.value = mission.session_id ?? ''
  if (sessionId === mission.session_id) return
  const targetLabel = sessions.value.find(s => s.id === sessionId)?.label ?? 'Fil rouge'
  if (mission.is_key && !window.confirm(
    `« ${mission.title} » est la mission clé de sa session. En la déplaçant vers « ${targetLabel} », elle ne sera plus mission clé : sa session s’ouvrira alors sans condition.`,
  )) return

  const row = {
    session_id: sessionId,
    is_key: false,
    position: missions.value.reduce((max, m) => Math.max(max, m.position), 0) + 1,
  }
  movingId.value = mission.id
  error.value = null
  const { error: err } = await supabase.from('missions').update(row).eq('id', mission.id)
  movingId.value = null
  if (err) {
    error.value = friendlyError(err)
    return
  }
  missions.value = [...missions.value.filter(m => m.id !== mission.id), { ...mission, ...row }]
}

/* ---- Sessions ---- */
/** Session en cours d'édition : son id, « new » pour une création, null sinon. */
const editing = ref<string | null>(null)
const sessionSaving = ref(false)
const sessionError = ref<string | null>(null)

const newSessionDefaults = computed<SessionFormValues>(() => {
  const start = sessions.value.reduce((max, s) => Math.max(max, s.end_offset_min), 0)
  return { label: `Session ${sessions.value.length + 1}`, start_offset_min: start, end_offset_min: start + 60 }
})

function editSession(id: string | null) {
  editing.value = id
  sessionError.value = null
}

async function saveSession(values: SessionFormValues) {
  sessionSaving.value = true
  sessionError.value = null
  try {
    const saved = await sessionAdmin.save(editing.value === 'new' ? null : editing.value, values)
    sessions.value = sortSessions([...sessions.value.filter(s => s.id !== saved.id), saved])
    editing.value = null
  }
  catch (e) {
    sessionError.value = friendlyError(e)
  }
  finally {
    sessionSaving.value = false
  }
}

async function deleteSession(session: GameSession) {
  const count = missions.value.filter(m => m.session_id === session.id).length
  const detail = count
    ? `\n\nSes ${count} mission${count > 1 ? 's' : ''} ne ${count > 1 ? 'seront' : 'sera'} pas supprimée${count > 1 ? 's' : ''} : elle${count > 1 ? 's' : ''} rejoindr${count > 1 ? 'ont' : 'a'} le fil rouge.`
    : ''
  if (!window.confirm(`Supprimer la session « ${session.label} » ?${detail}`)) return
  sessionSaving.value = true
  sessionError.value = null
  try {
    await sessionAdmin.remove(session.id)
    sessions.value = sessions.value.filter(s => s.id !== session.id)
    missions.value = missions.value.map(m => (m.session_id === session.id ? { ...m, session_id: null } : m))
    editing.value = null
  }
  catch (e) {
    sessionError.value = friendlyError(e)
  }
  finally {
    sessionSaving.value = false
  }
}

onMounted(load)
</script>

<template>
  <div class="page">
    <AdminTopBar
      title="Missions"
      :subtitle="game?.name"
      :back="{ to: `/admin/parties/${gameId}`, label: game?.name ?? 'Partie' }"
    >
      <template #aside>
        <AppButton :to="`/admin/parties/${gameId}/missions/nouvelle`" variant="secondary">
          <Plus :size="18" aria-hidden="true" /> Ajouter
        </AppButton>
      </template>
    </AdminTopBar>

    <p v-if="error" class="form-error" role="alert">{{ error }}</p>
    <p v-if="loading" class="empty">Chargement…</p>

    <template v-else-if="game">
      <p v-if="missions.length" class="summary">
        {{ missions.length }} mission{{ missions.length > 1 ? 's' : '' }} ·
        {{ totalBase }} pts de base au maximum (hors bonus)
        <template v-if="isSplit"> · {{ sessions.length }} session{{ sessions.length > 1 ? 's' : '' }}</template>
      </p>
      <p v-if="isSplit && !startsAtMs" class="field__hint">
        Les sessions sont comptées à partir du début du jeu. Sans heure de début, elle est fixée au passage de la partie « En cours ».
      </p>

      <p v-if="!isSplit && !missions.length" class="empty">Aucune mission pour l’instant. Ajoute la première !</p>

      <template v-else>
      <section
        v-for="group in groups"
        :key="group.key"
        class="group"
        :class="{ 'group--flat': !isSplit }"
      >
        <header v-if="isSplit" class="group__head">
          <div class="group__heading">
            <h2 class="group__title">{{ group.session?.label ?? 'Fil rouge' }}</h2>
            <p class="group__subtitle">
              <template v-if="group.session">
                {{ formatSessionOffsets(group.session) }}<template v-if="realHours(group.session)"> · {{ realHours(group.session) }}</template>
                <template v-if="keyMission(group.session)"><br>Débloquée par la mission clé « {{ keyMission(group.session)!.title }} »</template>
              </template>
              <template v-else>Disponibles du début à la fin du jeu</template>
            </p>
          </div>
          <div class="group__actions">
            <button
              v-if="group.session"
              type="button"
              class="icon-btn"
              :aria-label="`Modifier la session « ${group.session.label} »`"
              @click="editSession(group.session.id)"
            >
              <Pencil :size="18" aria-hidden="true" />
            </button>
            <AppButton
              :to="{ path: `/admin/parties/${gameId}/missions/nouvelle`, query: group.session ? { session: group.session.id } : {} }"
              variant="outline"
            >
              <Plus :size="16" aria-hidden="true" /> Mission
            </AppButton>
          </div>
        </header>

        <AdminSessionForm
          v-if="group.session && editing === group.session.id"
          :initial="group.session"
          :starts-at-ms="startsAtMs"
          :saving="sessionSaving"
          :error="sessionError"
          deletable
          @submit="saveSession"
          @cancel="editSession(null)"
          @delete="deleteSession(group.session)"
        />

        <p v-if="isSplit && !group.missions.length" class="group__empty">
          {{ group.session ? 'Aucune mission dans cette session.' : 'Aucune mission dans le fil rouge.' }}
        </p>

        <ol v-else class="missions">
          <li v-for="(mission, index) in group.missions" :key="mission.id" class="mission">
            <NuxtLink :to="`/admin/parties/${gameId}/missions/${mission.id}`" class="mission__main">
              <span class="mission__index">{{ index + 1 }}</span>
              <div class="mission__thumb" :class="{ placeholder: !mission.image_path }">
                <img v-if="mission.image_path" :src="assetUrl(mission.image_path)!" alt="" loading="lazy">
                <AnswerTypeIcon class="mission__type" :types="mission.answer_types" />
              </div>
              <div class="mission__text">
                <span class="mission__title">{{ mission.title }}</span>
                <span class="mission__tags">
                  <span class="tag tag--points">{{ mission.base_points }} pts</span>
                  <span class="tag">{{ mission.validation_mode === 'auto' ? 'Auto' : 'Manuelle' }}</span>
                  <span v-if="mission.max_validations > 1" class="tag">×{{ mission.max_validations }}</span>
                  <span v-if="mission.bonus_label" class="tag tag--bonus">+ Bonus</span>
                  <span v-if="isSplit && mission.is_key && mission.session_id" class="tag tag--key">Clé · toute la partie</span>
                </span>
              </div>
            </NuxtLink>
            <label
              v-if="isSplit"
              class="move-btn"
              :class="{ 'is-busy': movingId === mission.id }"
              :title="`Déplacer « ${mission.title} »`"
            >
              <FolderInput :size="18" aria-hidden="true" />
              <span class="visually-hidden">Déplacer « {{ mission.title }} » vers</span>
              <select
                class="move-btn__select"
                :value="mission.session_id ?? ''"
                :disabled="movingId !== null || reordering"
                @change="moveToGroup(mission, $event.target as HTMLSelectElement)"
              >
                <option value="">Fil rouge (toute la partie)</option>
                <option v-for="s in sessions" :key="s.id" :value="s.id">
                  {{ s.label }} · {{ formatOffset(s.start_offset_min) }} → {{ formatOffset(s.end_offset_min) }}
                </option>
              </select>
            </label>
            <div class="mission__order">
              <button
                type="button"
                class="order-btn"
                :disabled="index === 0 || reordering"
                :aria-label="`Monter « ${mission.title} »`"
                @click="move(group, index, -1)"
              >
                <ArrowUp :size="18" aria-hidden="true" />
              </button>
              <button
                type="button"
                class="order-btn"
                :disabled="index === group.missions.length - 1 || reordering"
                :aria-label="`Descendre « ${mission.title} »`"
                @click="move(group, index, 1)"
              >
                <ArrowDown :size="18" aria-hidden="true" />
              </button>
            </div>
          </li>
        </ol>
      </section>
      </template>

      <!-- Nouvelle session -->
      <template v-if="isSplit">
        <AdminSessionForm
          v-if="editing === 'new'"
          :initial="newSessionDefaults"
          :starts-at-ms="startsAtMs"
          :saving="sessionSaving"
          :error="sessionError"
          @submit="saveSession"
          @cancel="editSession(null)"
        />
        <AppButton v-else variant="outline" block @click="editSession('new')">
          <Plus :size="16" aria-hidden="true" /> Nouvelle session
        </AppButton>
      </template>
    </template>
  </div>
</template>

<style scoped>
.page {
  display: flex;
  flex-direction: column;
  gap: var(--space-4);
  max-width: 760px;
  margin: 0 auto;
  padding: 0 var(--space-4) var(--space-8);
}

.empty {
  padding: var(--space-8) var(--space-4);
  color: var(--color-text-muted);
  text-align: center;
}

.summary {
  color: var(--color-text-muted);
  font-size: 0.875rem;
}

.missions {
  display: flex;
  flex-direction: column;
  gap: var(--space-2);
  margin: 0;
  padding: 0;
  list-style: none;
}

.mission {
  display: flex;
  align-items: stretch;
  overflow: hidden;
  border: 1px solid var(--color-border);
  border-radius: var(--radius-lg);
  background: var(--color-surface);
}

.mission__main {
  display: flex;
  flex: 1;
  align-items: center;
  gap: var(--space-3);
  min-width: 0;
  padding: var(--space-3);
  color: inherit;
  text-decoration: none;
}

.mission__index {
  flex: none;
  width: 1.5rem;
  color: var(--color-text-muted);
  font-weight: 700;
  text-align: center;
}

.mission__thumb {
  position: relative;
  flex: none;
  width: 72px;
  aspect-ratio: 4 / 3;
  overflow: hidden;
  border-radius: var(--radius-sm);
}

.mission__thumb img {
  width: 100%;
  height: 100%;
  object-fit: cover;
}

.mission__type {
  position: absolute;
  bottom: 4px;
  left: 4px;
  transform: scale(0.8);
  transform-origin: bottom left;
}

.mission__text {
  display: flex;
  flex-direction: column;
  gap: var(--space-1);
  min-width: 0;
}

.mission__title {
  overflow: hidden;
  font-weight: 700;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.mission__tags {
  display: flex;
  flex-wrap: wrap;
  gap: var(--space-1);
}

.tag {
  padding: 1px 8px;
  border-radius: 6px;
  background: var(--status-todo-bg);
  color: var(--status-todo-fg);
  font-size: 0.75rem;
  font-weight: 600;
}

.tag--points {
  background: var(--color-primary);
  color: var(--color-on-primary);
}

.tag--key {
  background: var(--color-text);
  color: var(--color-surface);
}

.tag--bonus {
  background: var(--color-primary-soft);
  color: var(--color-primary);
}

.mission__order {
  display: flex;
  flex-direction: column;
  border-left: 1px solid var(--color-border);
}

.move-btn {
  position: relative;
  display: grid;
  flex: none;
  place-items: center;
  width: var(--tap-min);
  border-left: 1px solid var(--color-border);
  color: var(--color-text);
  cursor: pointer;
}

.move-btn.is-busy {
  opacity: 0.4;
}

.move-btn:has(:focus-visible) {
  outline: 2px solid var(--color-secondary);
  outline-offset: -2px;
}

/* Le menu natif (pratique sur mobile) recouvre l'icône, invisible */
.move-btn__select {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  opacity: 0;
  cursor: pointer;
}

.order-btn {
  display: grid;
  flex: 1;
  place-items: center;
  width: var(--tap-min);
  border: none;
  background: none;
  color: var(--color-text);
}

.order-btn + .order-btn {
  border-top: 1px solid var(--color-border);
}

.order-btn:disabled {
  color: var(--color-border);
  cursor: default;
}

.group {
  display: flex;
  flex-direction: column;
  gap: var(--space-3);
  padding: var(--space-4);
  border: 1px solid var(--color-border);
  border-radius: var(--radius-lg);
  background: var(--color-surface);
}

.group--flat {
  padding: 0;
  border: none;
  background: none;
}

.group__head {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: space-between;
  gap: var(--space-3);
}

.group__heading {
  min-width: 0;
}

.group__title {
  font-family: var(--font-body);
  font-size: 1.125rem;
  font-weight: 700;
}

.group__subtitle,
.group__empty {
  color: var(--color-text-muted);
  font-size: 0.875rem;
}

.group__actions {
  display: flex;
  align-items: center;
  gap: var(--space-2);
}

.icon-btn {
  display: grid;
  place-items: center;
  width: var(--tap-min);
  height: var(--tap-min);
  border: 1px solid var(--color-border);
  border-radius: var(--radius-md);
  background: var(--color-surface);
  color: var(--color-text);
}
</style>
