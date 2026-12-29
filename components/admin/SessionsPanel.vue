<script setup lang="ts">
import { Pencil, Plus } from '@lucide/vue'
import type { GameSession } from '~/types/database'
import type { SessionFormValues } from '~/composables/useSessionAdmin'

/** Sessions d'une partie : liste, ajout, modification, suppression. */
const props = defineProps<{ gameId: string; startsAt: string | null; deadlineAt: string; live: boolean }>()

const sessionAdmin = useSessionAdmin(props.gameId)
// Liste partagée avec le menu : elle se met à jour partout en même temps.
const { state, refresh } = useAdminGame()
const sessions = computed(() => state.value.sessions)
const startsAtMs = computed(() => (props.startsAt ? new Date(props.startsAt).getTime() : null))

const deadlineMs = computed(() => new Date(props.deadlineAt).getTime())

/** Session en cours d'édition : son id, « new » pour une création, null sinon. */
const editing = ref<string | null>(null)
const saving = ref(false)
const error = ref<string | null>(null)

const defaults = computed<SessionFormValues>(() => {
  const start = sessions.value.reduce((max, s) => Math.max(max, s.end_offset_min), 0)
  return { label: `Session ${sessions.value.length + 1}`, start_offset_min: start, end_offset_min: start + 60 }
})

function edit(id: string | null) {
  editing.value = id
  error.value = null
}

function missionsOf(session: GameSession) {
  return state.value.missions.filter(m => m.session_id === session.id)
}

function details(session: GameSession) {
  const w = sessionWindow(session, startsAtMs.value)
  const count = missionsOf(session).length
  const key = missionsOf(session).find(m => m.is_key)
  return [
    w ? `${formatTime(w.opensAt)} à ${formatTime(w.closesAt)}` : formatSessionOffsets(session),
    `${count} mission${count > 1 ? 's' : ''}`,
    ...(key ? [`mission clé : ${key.title}`] : []),
  ].join(' · ')
}

async function run(action: () => Promise<unknown>) {
  saving.value = true
  error.value = null
  try {
    await action()
    await refresh()
    editing.value = null
  }
  catch (e) {
    await refresh() // la barre revient à ses horaires enregistrés
    error.value = friendlyError(e)
  }
  finally {
    saving.value = false
  }
}

/** Heure de début connue : la nouvelle session est créée tout de suite, sa barre se règle ensuite. */
function add() {
  if (startsAtMs.value === null) return edit('new')
  const total = Math.floor((deadlineMs.value - startsAtMs.value) / 60_000)
  const start = Math.min(defaults.value.start_offset_min, Math.max(0, total - 60))
  run(() => sessionAdmin.save(null, { ...defaults.value, start_offset_min: start, end_offset_min: Math.min(start + 60, Math.max(start + 15, total)) }))
}

/* « Ajouter, une session » dans le menu : la session est créée en arrivant ici. */
const route = useRoute()
const panel = ref<HTMLElement | null>(null)
watch(() => route.query.ajouter === 'session' && state.value.loaded, async (asked) => {
  if (!asked) return
  await navigateTo({ query: {} }, { replace: true })
  add()
  await nextTick()
  panel.value?.scrollIntoView({ behavior: 'smooth', block: 'center' })
}, { immediate: true })

const save = (values: SessionFormValues) =>
  run(() => sessionAdmin.save(editing.value === 'new' ? null : editing.value, values))

function destroy(session: GameSession) {
  const count = missionsOf(session).length
  const s = count > 1
  const detail = count
    ? `\n\n${s ? `Ses ${count} missions ne seront pas supprimées : elles rejoindront` : 'Sa mission ne sera pas supprimée : elle rejoindra'} le fil rouge.`
    : ''
  if (window.confirm(`Supprimer la session « ${session.label} » ?${detail}`)) run(() => sessionAdmin.remove(session.id))
}
</script>

<template>
  <section ref="panel" class="panel">
    <h2 class="panel__title">Sessions</h2>
    <p class="field__hint">
      <template v-if="sessions.length"><template v-if="startsAtMs">Glisse une barre pour la déplacer, tire un bord pour l’allonger ou la réduire. </template>Avant l’ouverture, les équipes voient « Étape 1 », « Étape 2 »…, sans le nom de la session ni ses missions.</template>
      <template v-else>Facultatives. Sans session, toutes les missions sont disponibles pendant toute la partie. Avec des sessions, elles s’ouvrent et se ferment à l’heure choisie.</template>
      <template v-if="sessions.length && !startsAtMs"><br>Les heures seront connues une fois l’heure de début de la partie fixée.</template>
    </p>

    <AdminSessionBars
      v-if="sessions.length && startsAtMs !== null"
      :sessions="sessions"
      :starts-at-ms="startsAtMs"
      :deadline-ms="deadlineMs"
      :live="live"
      @save="(session, values) => run(() => sessionAdmin.save(session.id, values))"
      @remove="destroy"
    />
    <p v-if="error && startsAtMs !== null" class="form-error" role="alert">{{ error }}</p>

    <!-- Heure de début pas encore fixée : durées depuis le lancement -->
    <ul v-if="sessions.length && startsAtMs === null" class="sessions">
      <li v-for="s in sessions" :key="s.id">
        <AdminSessionForm
          v-if="editing === s.id"
          :initial="s"
          :starts-at-ms="startsAtMs"
          :saving="saving"
          :error="error"
          deletable
          @submit="save"
          @cancel="edit(null)"
          @delete="destroy(s)"
        />
        <div v-else class="session">
          <div class="session__text">
            <strong>{{ s.label }}</strong>
            <span class="session__details">{{ details(s) }}</span>
          </div>
          <AppButton variant="outline" :aria-label="`Modifier la session « ${s.label} »`" @click="edit(s.id)">
            <Pencil :size="16" aria-hidden="true" /> Modifier
          </AppButton>
        </div>
      </li>
    </ul>

    <AdminSessionForm
      v-if="editing === 'new'"
      :initial="defaults"
      :starts-at-ms="startsAtMs"
      :saving="saving"
      :error="error"
      @submit="save"
      @cancel="edit(null)"
    />
    <div v-else>
      <AppButton variant="outline" :disabled="saving" @click="add">
        <Plus :size="16" aria-hidden="true" /> Ajouter une session
      </AppButton>
    </div>
  </section>
</template>

<style scoped>
.panel {
  display: flex;
  flex-direction: column;
  gap: var(--space-4);
  padding: 22px 24px;
  background: var(--color-surface);
}

.sessions {
  margin: 0;
  padding: 0;
  list-style: none;
}

.sessions li + li {
  border-top: 1px solid var(--color-border);
}

.session {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: var(--space-3);
  padding: 10px 0;
}

.session__text {
  display: flex;
  flex-direction: column;
  min-width: 0;
}

.session__details {
  color: var(--color-text-muted);
  font-size: 0.9375rem;
}
</style>
