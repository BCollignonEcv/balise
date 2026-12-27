<script setup lang="ts">
import { Archive, ArchiveRestore, Copy, Trash2 } from '@lucide/vue'
import { GAME_STATUS_LABELS, type Game } from '~/types/database'

definePageMeta({ layout: 'admin' })
useHead({ title: 'Mes parties · Admin Balise' })

type GameRow = Game & { participants: { count: number }[] }

const supabase = useAdminSupabase()

const games = ref<GameRow[]>([])
const loading = ref(true)
const error = ref<string | null>(null)
const busyId = ref<string | null>(null)
const tab = ref<'active' | 'archived'>('active')

const archived = computed(() => games.value.filter(g => g.archived_at))
const active = computed(() => games.value.filter(g => !g.archived_at))
const visibleGames = computed(() => (tab.value === 'archived' ? archived.value : active.value))

const plural = (n: number, word: string) => `${n} ${word}${n > 1 ? 's' : ''}`

async function load() {
  loading.value = true
  error.value = null
  const { data, error: err } = await supabase
    .from('games')
    .select('*, participants(count)')
    .order('created_at', { ascending: false })
  if (err) error.value = friendlyError(err)
  else games.value = data as GameRow[]
  loading.value = false
}

/** Encore « En cours » alors que plus aucune réponse n'est acceptée. */
const isOverdue = (game: Game) => game.status === 'live' && new Date(game.deadline_at).getTime() < Date.now()

async function run(game: Game, action: () => PromiseLike<{ error: unknown }>): Promise<boolean> {
  busyId.value = game.id
  error.value = null
  const { error: err } = await action()
  busyId.value = null
  if (err) error.value = friendlyError(err)
  return !err
}

async function duplicate(game: Game) {
  let id: string | null = null
  const ok = await run(game, async () => {
    const res = await supabase.rpc('duplicate_game', { p_game_id: game.id })
    id = res.data
    return res
  })
  if (ok) await navigateTo({ path: `/admin/parties/${id}/reglages`, query: { copie: '1' } })
}

async function toggleArchive(game: Game) {
  const archived_at = game.archived_at ? null : new Date().toISOString()
  // single() : une modification qui ne touche aucune ligne est signalée, au lieu de passer pour réussie.
  if (await run(game, () => supabase.from('games').update({ archived_at }).eq('id', game.id).select('id').single())) game.archived_at = archived_at
}

async function finish(game: Game) {
  if (!window.confirm(`Clôturer « ${game.name} » ?\nLa partie passe en « Terminée ». Les joueurs peuvent toujours la consulter, et tu peux encore corriger.`)) return
  if (await run(game, () => supabase.from('games').update({ status: 'finished' }).eq('id', game.id).select('id').single())) game.status = 'finished'
}

/** Supprime une partie archivée : équipes, joueurs, missions, réponses et leurs fichiers. */
async function destroy(game: Game) {
  const confirmation = window.prompt(
    `« ${game.name} » sera définitivement supprimée, avec ses missions, ses équipes, ses joueurs, ses réponses et leurs photos.\n`
    + 'Cette action ne peut pas être annulée.\n\n'
    + `Pour confirmer, tape le code de la partie : ${game.code}`,
  )
  if (confirmation === null) return
  if (confirmation.trim().toUpperCase() !== game.code) {
    error.value = 'Code incorrect : rien n’a été supprimé.'
    return
  }
  // Efface les réponses et renvoie leurs fichiers : la base ne supprime pas ceux-ci elle-même.
  let paths: string[] = []
  const cleared = await run(game, async () => {
    const res = await supabase.rpc('reset_game_responses', { p_game_id: game.id })
    paths = (res.data ?? []) as string[]
    return res
  })
  if (!cleared) return
  const deleted = await run(game, () => supabase.from('games').delete().eq('id', game.id).select('id').single())
  // Les images de missions restent en place : une copie de la partie peut les utiliser.
  for (let i = 0; i < paths.length; i += 100) {
    await supabase.storage.from(SUBMISSIONS_BUCKET).remove(paths.slice(i, i + 100))
  }
  if (deleted) games.value = games.value.filter(g => g.id !== game.id)
}

onMounted(load)
</script>

<template>
  <main class="page">
    <AdminTopBar
      title="Mes parties"
      :subtitle="loading ? undefined : `${plural(active.length, 'active')}, ${plural(archived.length, 'archivée')}`"
    />

    <p v-if="error" class="form-error" role="alert">{{ error }}</p>

    <div class="split">
      <div class="split__main">
        <div class="tabs" role="group" aria-label="Parties affichées">
          <button type="button" class="tab" :aria-pressed="tab === 'active'" @click="tab = 'active'">Actives</button>
          <button type="button" class="tab" :aria-pressed="tab === 'archived'" @click="tab = 'archived'">Archivées</button>
        </div>

        <p v-if="loading" class="empty">Chargement…</p>
        <p v-else-if="!visibleGames.length" class="empty">
          {{ tab === 'active' ? 'Aucune partie pour l’instant. Crée ta première partie !' : 'Aucune partie archivée.' }}
        </p>

        <section v-else class="panel">
          <table class="games">
            <thead>
              <tr>
                <th scope="col">Partie</th>
                <th scope="col">Statut</th>
                <th scope="col">Fin des réponses</th>
                <th scope="col">Joueurs</th>
                <th scope="col"><span class="visually-hidden">Actions</span></th>
              </tr>
            </thead>
            <tbody>
              <tr v-for="game in visibleGames" :key="game.id">
                <th scope="row">
                  <NuxtLink :to="`/admin/parties/${game.id}`" class="game__name">{{ game.name }}</NuxtLink>
                  <span class="game__code">{{ game.code }}</span>
                </th>
                <td data-label="Statut">
                  {{ GAME_STATUS_LABELS[game.status] }}<template v-if="isOverdue(game)">, délai dépassé
                    <button type="button" class="link" :disabled="busyId === game.id" :aria-label="`Clôturer ${game.name}`" @click="finish(game)">Clôturer</button>
                  </template>
                </td>
                <td data-label="Fin des réponses">{{ formatDateTime(game.deadline_at) }}</td>
                <td data-label="Joueurs">{{ game.participants[0]?.count ?? 0 }}</td>
                <td class="game__actions">
                  <button type="button" class="icon-btn" :disabled="busyId === game.id" :aria-label="`Dupliquer ${game.name}`" title="Dupliquer" @click="duplicate(game)">
                    <Copy :size="17" aria-hidden="true" />
                  </button>
                  <button
                    type="button"
                    class="icon-btn"
                    :disabled="busyId === game.id"
                    :aria-label="`${game.archived_at ? 'Désarchiver' : 'Archiver'} ${game.name}`"
                    :title="game.archived_at ? 'Désarchiver' : 'Archiver'"
                    @click="toggleArchive(game)"
                  >
                    <component :is="game.archived_at ? ArchiveRestore : Archive" :size="17" aria-hidden="true" />
                  </button>
                  <button
                    v-if="game.archived_at"
                    type="button"
                    class="icon-btn icon-btn--danger"
                    :disabled="busyId === game.id"
                    :aria-label="`Supprimer définitivement ${game.name}`"
                    title="Supprimer définitivement"
                    @click="destroy(game)"
                  >
                    <Trash2 :size="17" aria-hidden="true" />
                  </button>
                </td>
              </tr>
            </tbody>
          </table>
        </section>
      </div>

      <aside class="split__side" aria-label="Nouvelle partie">
        <section class="panel side-card">
          <h2 class="panel__title">Créer une partie</h2>
          <AdminNewGameForm :games="games" />
        </section>
      </aside>
    </div>
  </main>
</template>

<style scoped>
.page {
  display: flex;
  flex-direction: column;
  gap: 18px;
  max-width: 1500px;
  margin: 0 auto;
  padding: 0 24px 24px;
}

.tabs {
  display: flex;
  gap: var(--space-2);
}

.tab {
  min-height: var(--tap-min);
  padding: 0 var(--space-4);
  border: 1px solid var(--control-border);
  border-radius: var(--radius-md);
  background: #FFFFFF;
  color: var(--color-text);
  font-weight: 600;
}

.tab[aria-pressed='true'] {
  border-color: var(--color-text);
  background: var(--color-text);
  color: #FFFFFF;
}

.empty {
  padding: var(--space-8) var(--space-4);
  color: var(--color-text-muted);
  text-align: center;
}

.split__main .panel {
  padding: 6px 20px;
  background: var(--color-surface);
}

.games {
  width: 100%;
  border-collapse: collapse;
  text-align: left;
}

.games th,
.games td {
  padding: 14px 16px 14px 0;
  font-weight: 400;
}

.games thead th {
  color: var(--color-text-muted);
  font-size: 0.8125rem;
  font-weight: 600;
}

.games tbody tr {
  border-top: 1px solid var(--color-border);
}

.game__name {
  color: var(--color-text);
  font-weight: 600;
  overflow-wrap: anywhere;
}

.game__code {
  display: block;
  color: var(--color-text-muted);
  font-size: 0.8125rem;
  letter-spacing: 0.04em;
}

.games .game__actions {
  padding-right: 0;
  text-align: right;
  white-space: nowrap;
}

.icon-btn {
  display: inline-grid;
  place-items: center;
  width: var(--tap-min);
  height: var(--tap-min);
  border: none;
  border-radius: var(--radius-md);
  background: none;
  color: var(--color-text);
}

.icon-btn:hover {
  background: var(--admin-bg);
}

.icon-btn--danger {
  color: var(--status-refused-fg);
}

.link {
  min-height: 32px;
  padding: 0 4px;
  border: none;
  background: none;
  color: var(--color-text);
  font-weight: 600;
  text-decoration: underline;
}

/* Téléphone : une partie par bloc */
@media (max-width: 720px) {
  .page {
    padding: 0 var(--space-4) var(--space-4);
  }

  .games thead {
    display: none;
  }

  .games tr {
    display: grid;
    padding: 12px 0;
  }

  .games tbody tr:first-child {
    border-top: none;
  }

  .games th,
  .games td {
    padding: 3px 0;
  }

  .games td[data-label]::before {
    color: var(--color-text-muted);
    content: attr(data-label) ' : ';
  }

  .games .game__actions {
    margin-left: -12px;
    text-align: left;
  }
}
</style>
