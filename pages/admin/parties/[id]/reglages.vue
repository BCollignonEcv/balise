<script setup lang="ts">
import { Archive, ArchiveRestore, Check, Copy, RotateCcw } from '@lucide/vue'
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

async function save(values: GameFormValues) {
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
  scheduleRefresh()
  justDuplicated.value = false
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
 * au prochain lancement, ou tout de suite par le serveur si la partie est « En cours ».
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
    : ' Le chrono des sessions démarrera au prochain lancement.'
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
    <AdminTopBar title="Réglages" :subtitle="game?.name" />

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

      <AdminSessionsPanel :game-id="gameId" :starts-at="game.starts_at" />

      </div>

      <aside class="split__side" aria-label="Actions">
      <section class="panel save">
        <h2 class="panel__title">Enregistrement</h2>
        <AppButton type="submit" form="game-form" variant="dark" block :loading="saving">
          {{ saving ? 'Enregistrement…' : 'Enregistrer la partie' }}
        </AppButton>
        <p v-if="savedAt" class="saved"><Check :size="16" aria-hidden="true" /> Modifications enregistrées</p>
        <p v-if="saveError" class="form-error">{{ saveError }}</p>
      </section>
      <section class="panel">
        <h2 class="panel__title">Actions sensibles</h2>
        <p class="field__hint">La duplication copie les missions, les sessions et le thème, sans les équipes ni les participants.</p>
        <div class="actions">
          <AppButton variant="outline" :disabled="busy" @click="duplicate">
            <Copy :size="16" aria-hidden="true" /> Dupliquer
          </AppButton>
          <AppButton variant="outline" :disabled="busy" @click="toggleArchive">
            <component :is="game.archived_at ? ArchiveRestore : Archive" :size="16" aria-hidden="true" />
            {{ game.archived_at ? 'Désarchiver' : 'Archiver' }}
          </AppButton>
        </div>
        <div class="reset">
          <p class="field__hint">
            Pour une répétition : efface toutes les réponses et les ajustements de points, et remet le chrono des sessions à zéro, en gardant missions, équipes et participants.
          </p>
          <AppButton variant="danger" :disabled="busy" @click="resetResponses">
            <RotateCcw :size="16" aria-hidden="true" /> Réinitialiser les réponses
          </AppButton>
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
  display: flex;
  flex-wrap: wrap;
  gap: var(--space-2);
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
