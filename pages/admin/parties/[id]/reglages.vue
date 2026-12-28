<script setup lang="ts">
import { Archive, ArchiveRestore, Check, Copy, Play, RotateCcw, Save, Square } from '@lucide/vue'
import type { Game, GameFormValues } from '~/types/database'

// key : recharge la page quand on passe d'une partie à une autre (ex. après duplication)
definePageMeta({ layout: 'partie', key: route => route.fullPath })

const route = useRoute()
const supabase = useAdminSupabase()
const { state: menu, scheduleRefresh } = useAdminGame()
const gameId = route.params.id as string

const game = ref<Game | null>(null)
const loading = ref(true)
const loadError = ref<string | null>(null)
const saving = ref(false)
const saveError = ref<string | null>(null)
const savedAt = ref<number | null>(null)
/** Sessions raccourcies par le dernier enregistrement. */
const fitted = ref(0)
const actionError = ref<string | null>(null)
const actionNotice = ref<string | null>(null)
const busy = ref(false)

useHead(() => ({ title: `Réglages · ${game.value?.name ?? 'Partie'} · Admin Balise` }))

async function load() {
  loading.value = true
  const { data, error } = await supabase.from('games').select('*').eq('id', gameId).maybeSingle()
  if (error) loadError.value = friendlyError(error)
  else if (!data) loadError.value = 'Partie introuvable.'
  else game.value = data as Game
  loading.value = false
}

/** Sessions qui dépassent les nouveaux horaires de la partie : raccourcies, ou avancées si besoin. */
function fitSessions(values: GameFormValues) {
  if (!values.starts_at) return []
  const total = Math.floor((new Date(values.deadline_at).getTime() - new Date(values.starts_at).getTime()) / 60_000)
  return menu.value.sessions.filter(s => s.end_offset_min > total && total >= 15)
    .map(s => ({ ...s, start_offset_min: Math.min(s.start_offset_min, total - 15), end_offset_min: total }))
}

/** Sessions ouvertes en ce moment que ces horaires fermeraient. */
function closedBy(values: GameFormValues) {
  const before = game.value
  if (before?.status !== 'live' || !before.starts_at || !values.starts_at) return []
  const [from, to] = [before.starts_at, values.starts_at].map(iso => new Date(iso).getTime()) as [number, number]
  return menu.value.sessions.filter(s => sessionState(s, from, Date.now()) === 'open' && sessionState(s, to, Date.now()) !== 'open')
}

async function save(values: GameFormValues) {
  const closed = closedBy(values)
  if (closed.length && !window.confirm(`Avec ces horaires, ${closed.map(s => `« ${s.label} »`).join(', ')} se ferme${closed.length > 1 ? 'nt' : ''} tout de suite pour les équipes. Continuer ?`)) return
  saving.value = true
  saveError.value = null
  savedAt.value = null
  const { data, error } = await supabase.from('games').update(values).eq('id', gameId).select('*').single()
  saving.value = false
  if (error) {
    saveError.value = friendlyError(error)
    return
  }
  game.value = data as Game
  savedAt.value = Date.now()
  fitted.value = 0
  for (const s of fitSessions(values)) {
    const { error: err } = await supabase.from('game_sessions')
      .update({ start_offset_min: s.start_offset_min, end_offset_min: s.end_offset_min }).eq('id', s.id)
    if (err) saveError.value = friendlyError(err)
    else fitted.value++
  }
  scheduleRefresh()
  justDuplicated.value = false
}

/* ---- Démarrer ou terminer tout de suite ---- */
const now = ref(Date.now())
let clock: ReturnType<typeof setInterval> | undefined
onMounted(() => (clock = setInterval(() => (now.value = Date.now()), 15_000)))
onBeforeUnmount(() => clearInterval(clock))
const state = computed(() => (game.value ? gameState(game.value, now.value) : 'preparing'))
const canStart = computed(() => !!game.value && (state.value === 'preparing' || state.value === 'upcoming')
  && new Date(game.value.deadline_at).getTime() > now.value)

async function setDates(values: Partial<Pick<Game, 'starts_at' | 'deadline_at' | 'status'>>, notice: string) {
  busy.value = true
  launchError.value = null
  launchNotice.value = null
  const { data, error } = await supabase.from('games').update(values).eq('id', gameId).select('*').single()
  busy.value = false
  if (error) return (launchError.value = friendlyError(error))
  game.value = data as Game
  now.value = Date.now()
  launchNotice.value = notice
  scheduleRefresh()
}
const launchError = ref<string | null>(null)
const launchNotice = ref<string | null>(null)

function startNow() {
  const sessions = menu.value.sessions.length ? ' Les sessions partent de maintenant.' : ''
  if (!window.confirm(`Démarrer « ${game.value!.name} » maintenant ? Les joueurs peuvent entrer et répondre tout de suite.${sessions}`)) return
  setDates({ status: 'live', starts_at: new Date().toISOString() }, 'C’est parti : la partie est en cours.')
}
function endNow() {
  if (!window.confirm(`Terminer « ${game.value!.name} » maintenant ? Plus aucune réponse ne sera acceptée. Les joueurs peuvent toujours la consulter, et tu peux encore corriger.`)) return
  setDates({ status: 'live', deadline_at: new Date().toISOString() }, 'La partie est terminée. Pour la rouvrir, repousse la date limite.')
}

async function duplicate() {
  busy.value = true
  actionError.value = null
  const { data, error } = await supabase.rpc('duplicate_game', { p_game_id: gameId })
  busy.value = false
  if (error) {
    actionError.value = friendlyError(error)
    return
  }
  await navigateTo({ path: `/admin/parties/${data}/reglages`, query: { copie: '1' } })
}

/* ---- Arrivée après duplication : focus sur le nom de la nouvelle partie ---- */
const settingsPanel = ref<HTMLElement | null>(null)
const gameForm = ref<{ focusName: () => void } | null>(null)
const justDuplicated = ref(route.query.copie === '1')

function editSettings() {
  settingsPanel.value?.scrollIntoView({ behavior: 'smooth', block: 'start' })
  // Laisse le défilement démarrer avant de donner le focus (sinon iOS saute brutalement).
  setTimeout(() => gameForm.value?.focusName(), 300)
}

/** Efface toutes les réponses et ajustements (répétition avant le vrai jeu). */
async function resetResponses() {
  if (!game.value) return
  const confirmation = window.prompt(
    `Toutes les réponses, fichiers et ajustements de points de « ${game.value.name} » seront définitivement supprimés.\n`
    + 'Missions, équipes et participants sont conservés.\n\n'
    + `Pour confirmer, tape le code de la partie : ${game.value.code}`,
  )
  if (confirmation === null) return
  if (confirmation.trim().toUpperCase() !== game.value.code) {
    actionError.value = 'Code incorrect : rien n’a été supprimé.'
    return
  }
  busy.value = true
  actionError.value = null
  actionNotice.value = null
  const { data, error } = await supabase.rpc('reset_game_responses', { p_game_id: gameId })
  if (error) {
    busy.value = false
    actionError.value = friendlyError(error)
    return
  }
  const paths = (data ?? []) as string[]
  for (let i = 0; i < paths.length; i += 100) {
    await supabase.storage.from(SUBMISSIONS_BUCKET).remove(paths.slice(i, i + 100))
  }
  scheduleRefresh()
  actionNotice.value = 'Toutes les réponses ont été effacées.'
  await resetClock()
  busy.value = false
}

/**
 * Partie avec sessions dont le chrono a déjà tourné : l'heure de début est effacée. Elle sera fixée
 * à l'ouverture aux joueurs, ou tout de suite par le serveur si la partie est déjà ouverte.
 */
async function resetClock() {
  const g = game.value
  if (!menu.value.sessions.length || !g || !g.starts_at || new Date(g.starts_at).getTime() > Date.now()) return
  const { data, error } = await supabase.from('games').update({ starts_at: null }).eq('id', gameId).select('*').single()
  if (error) {
    actionError.value = friendlyError(error)
    return
  }
  game.value = data as Game
  actionNotice.value += game.value.starts_at
    ? ' Le chrono des sessions repart de maintenant.'
    : ' Le chrono des sessions démarrera quand tu lanceras la partie.'
}

async function toggleArchive() {
  if (!game.value) return
  busy.value = true
  actionError.value = null
  const archived_at = game.value.archived_at ? null : new Date().toISOString()
  const { error } = await supabase.from('games').update({ archived_at }).eq('id', gameId).select('id').single()
  busy.value = false
  if (error) {
    actionError.value = friendlyError(error)
    return
  }
  game.value.archived_at = archived_at
  scheduleRefresh()
}

onMounted(async () => {
  await load()
  if (justDuplicated.value && game.value) {
    await nextTick()
    editSettings()
  }
})
</script>

<template>
  <div class="page">
    <AdminTopBar title="Réglages" />
    <AdminSettingsTabs />

    <p v-if="loading" class="empty">Chargement…</p>
    <p v-else-if="loadError || !game" class="form-error" role="alert">{{ loadError }}</p>

    <template v-else>
      <p v-if="justDuplicated" class="notice" role="status">
        Partie dupliquée avec ses missions et son thème. Donne-lui un nom ci-dessous, puis enregistre.
      </p>

      <div class="split">
      <div class="split__main columns">
      <section ref="settingsPanel" class="panel settings">
        <h2 class="panel__title">Partie</h2>
        <AdminGameForm ref="gameForm" :game="game" :with-sessions="menu.sessions.length > 0" submit-label="Enregistrer" :saving="saving" :error="saveError" @submit="save" />
        <p v-if="savedAt" class="saved" role="status"><Check :size="16" aria-hidden="true" /> Modifications enregistrées</p>
      </section>

      <p v-if="fitted" class="saved" role="status">{{ fitted > 1 ? `${fitted} sessions ont été raccourcies` : 'Une session a été raccourcie' }} pour tenir dans la partie.</p>
      <AdminSessionsPanel :game-id="gameId" :starts-at="game.starts_at" :deadline-at="game.deadline_at" :live="state === 'live'" />

      </div>

      <aside class="split__side" aria-label="Actions">
      <section class="panel save">
        <h2 class="panel__title">Enregistrement</h2>
        <AdminActionButton type="submit" form="game-form" variant="dark" :icon="Save" :loading="saving">
          {{ saving ? 'Enregistrement…' : 'Enregistrer la partie' }}
        </AdminActionButton>
        <p v-if="savedAt" class="saved"><Check :size="16" aria-hidden="true" /> Modifications enregistrées</p>
        <p v-if="saveError" class="form-error">{{ saveError }}</p>
      </section>
      <section class="panel">
        <div class="launch">
          <h2 class="panel__title">Lancement</h2>
          <AdminGameStatusPill :game="game" />
        </div>
        <AdminActionButton v-if="canStart" :icon="Play" :disabled="busy" @click="startNow">Démarrer maintenant</AdminActionButton>
        <AdminActionButton v-else-if="state === 'live'" :icon="Square" :disabled="busy" @click="endNow">Terminer maintenant</AdminActionButton>
        <p v-else class="field__hint">La date limite est passée : repousse-la pour {{ state === 'finished' ? 'rouvrir' : 'lancer' }} la partie.</p>
        <p v-if="launchNotice" class="saved" role="status"><Check :size="16" aria-hidden="true" /> {{ launchNotice }}</p>
        <p v-if="launchError" class="form-error" role="alert">{{ launchError }}</p>
      </section>
      <section class="panel">
        <h2 class="panel__title">Actions sensibles</h2>
        <p class="field__hint">La duplication copie les missions, les sessions et le thème, sans les équipes ni les participants.</p>
        <div class="actions">
          <AdminActionButton :icon="Copy" :disabled="busy" @click="duplicate">Dupliquer</AdminActionButton>
          <AdminActionButton :icon="game.archived_at ? ArchiveRestore : Archive" :disabled="busy" @click="toggleArchive">
            {{ game.archived_at ? 'Désarchiver' : 'Archiver' }}
          </AdminActionButton>
        </div>
        <div class="reset">
          <p class="field__hint">
            Pour une répétition : efface toutes les réponses et les ajustements de points, et remet le chrono des sessions à zéro, en gardant missions, équipes et participants.
          </p>
          <AdminActionButton variant="danger" :icon="RotateCcw" :disabled="busy" @click="resetResponses">Réinitialiser les réponses</AdminActionButton>
        </div>
        <p v-if="actionError" class="form-error" role="alert">{{ actionError }}</p>
        <p v-if="actionNotice" class="saved" role="status"><Check :size="16" aria-hidden="true" /> {{ actionNotice }}</p>
      </section>
      </aside>
      </div>
    </template>
  </div>
</template>

<style scoped>
.launch {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
}

.page {
  display: flex;
  flex-direction: column;
  gap: var(--space-4);
  padding: 0 var(--space-4) var(--space-4);
}

.empty {
  padding: var(--space-8) var(--space-4);
  color: var(--color-text-muted);
  text-align: center;
}

.notice {
  padding: var(--space-3) var(--space-4);
  border-radius: var(--radius-md);
  background: var(--color-text);
  color: var(--color-surface);
}

.panel {
  display: flex;
  flex-direction: column;
  gap: var(--space-4);
  padding: 22px 24px;
  background: var(--color-surface);
}

@media (min-width: 1700px) {
  .page .columns.split__main {
    grid-template-columns: repeat(auto-fit, minmax(560px, 1fr));
  }
}

/* Un seul bouton « Enregistrer » à la fois : à droite, ou sous le formulaire si l'écran est étroit */
.page .save {
  display: none;
}

@media (min-width: 1160px) {
  .page .save {
    display: flex;
  }

  .settings :deep(.game-form__submit) {
    display: none;
  }
}

.settings {
  scroll-margin-top: var(--space-4);
}

.saved {
  display: flex;
  align-items: center;
  gap: var(--space-2);
  font-weight: 600;
}

.actions {
  display: grid;
  gap: 12px;
}

.reset {
  display: flex;
  flex-direction: column;
  align-items: flex-start;
  gap: var(--space-2);
  padding-top: var(--space-4);
  border-top: 1px solid var(--color-border);
}
</style>
