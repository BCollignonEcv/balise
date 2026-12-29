<script setup lang="ts">
import { GripVertical, Pencil, Plus, RotateCcw, Trash2, UserPlus } from '@lucide/vue'
import type { Game, Participant, Team } from '~/types/database'

definePageMeta({ layout: 'partie' })

const route = useRoute()
const supabase = useAdminSupabase()
const gameId = route.params.id as string

const {
  teams, participants, loading, error,
  addTeam, updateTeam, deleteTeam,
  addParticipants, assignTeam, renameParticipant, resetParticipant, deleteParticipant,
} = useTeamsAdmin(gameId)

const game = ref<Pick<Game, 'id' | 'name'> | null>(null)
onMounted(async () => {
  const { data } = await supabase.from('games').select('id, name').eq('id', gameId).maybeSingle()
  game.value = data
})

useHead(() => ({ title: `Équipes · ${game.value?.name ?? 'Partie'} · Admin Balise` }))

const claimedCount = computed(() => participants.value.filter(p => p.claimed_by).length)

const unplaced = computed(() => membersOf(null).length)

/* ---- Équipes ---- */
const newTeam = reactive({ name: '', color: TEAM_COLORS[0]! })
const addingTeam = ref(false)

async function submitTeam() {
  if (!newTeam.name.trim()) return
  addingTeam.value = true
  const ok = await addTeam(newTeam.name, newTeam.color)
  addingTeam.value = false
  if (ok) {
    newTeam.name = ''
    newTeam.color = TEAM_COLORS[teams.value.length % TEAM_COLORS.length]!
  }
}

const editing = ref<{ id: string; name: string; color: string } | null>(null)

function startEdit(team: Team) {
  editing.value = { id: team.id, name: team.name, color: team.color }
}

async function saveEdit(team: Team) {
  if (!editing.value?.name.trim()) return
  if (await updateTeam(team, { name: editing.value.name.trim(), color: editing.value.color })) editing.value = null
}

async function removeTeam(team: Team) {
  const count = membersOf(team.id).length
  const warning = `Supprimer l’équipe « ${team.name} » ?`
    + (count ? `\n${count} participant(s) deviendront « sans équipe ».` : '')
    + '\nLes réponses déjà envoyées par cette équipe seront supprimées.'
  if (!window.confirm(warning)) return
  if (await deleteTeam(team)) editing.value = null
}

/* ---- Participants ---- */
const newNames = ref('')
/** Sans équipe par défaut : les joueurs se glissent ensuite dans leur équipe. */
const newNamesTeam = ref<string | null>(null)
const addingParticipants = ref(false)
const addFeedback = ref<string | null>(null)

async function submitParticipants() {
  addFeedback.value = null
  addingParticipants.value = true
  const { added, skipped } = await addParticipants(newNames.value.split(/\r?\n|,/), newNamesTeam.value)
  addingParticipants.value = false
  if (added) {
    newNames.value = ''
    addFeedback.value = `${added} participant${added > 1 ? 's' : ''} ajouté${added > 1 ? 's' : ''}`
      + (skipped ? ` · ${skipped} déjà existant${skipped > 1 ? 's' : ''}` : '')
  }
}

function membersOf(teamId: string | null) {
  return participants.value
    .filter(p => p.team_id === teamId)
    .sort((a, b) => a.name.localeCompare(b.name, 'fr'))
}

const groups = computed(() => {
  const list = teams.value.map(team => ({ key: team.id, team, members: membersOf(team.id) }))
  // Toujours affichée : on y dépose un joueur pour le retirer de son équipe.
  return [...list, { key: 'none', team: null, members: membersOf(null) }]
})

/* ---- Cartes empilées sans trou : chacune se colle sous celle du dessus, sans changer de colonne ---- */
const deck = ref<HTMLElement | null>(null)

function pack() {
  if (!deck.value) return
  const cards = [...deck.value.children] as HTMLElement[]
  // Sans leurs anciennes places, qui fausseraient le nombre de colonnes quand la fenêtre rétrécit
  for (const card of cards) card.style.gridColumn = ''
  const style = getComputedStyle(deck.value)
  const columns = style.gridTemplateColumns.split(' ').length
  const gap = Number.parseFloat(style.columnGap) || 0
  const heights = cards.map(card => card.getBoundingClientRect().height)
  cards.forEach((card, i) => {
    card.style.gridColumn = `${i % columns + 1}`
    // Une ligne de grille = 1 px ; la dernière carte d'une colonne n'a pas d'espace dessous
    card.style.gridRow = `span ${Math.ceil(heights[i]! + (i + columns < cards.length ? gap : 0))}`
  })
}

// Données : rangé avant l'affichage. Fenêtre redimensionnée, nom sur deux lignes : à l'image suivante.
let packing = 0
const sizes = new ResizeObserver(() => {
  cancelAnimationFrame(packing)
  packing = requestAnimationFrame(pack)
})
watch([deck, groups, () => editing.value?.id], () => {
  sizes.disconnect()
  if (!deck.value) return
  pack()
  // Les cartes suffisent : leur largeur suit celle de la fenêtre
  for (const card of deck.value.children) sizes.observe(card)
}, { flush: 'post' })
onBeforeUnmount(() => {
  sizes.disconnect()
  cancelAnimationFrame(packing)
})

/* ---- Changer d'équipe (souris, doigt ou clavier) ---- */
/** Annonce pour les lecteurs d'écran. */
const announcement = ref('')

async function moveTo(participantId: string, groupKey: string) {
  const participant = participants.value.find(p => p.id === participantId)
  const teamId = groupKey === 'none' ? null : groupKey
  if (!participant || participant.team_id === teamId) return
  if (await assignTeam(participant, teamId)) {
    announcement.value = `${participant.name} : ${teams.value.find(t => t.id === teamId)?.name ?? 'sans équipe'}`
  }
}

/** Flèches sur la poignée : équipe précédente ou suivante. */
async function onKey(event: KeyboardEvent, participant: Participant, groupKey: string) {
  const delta = event.key === 'ArrowLeft' ? -1 : event.key === 'ArrowRight' ? 1 : 0
  const target = groups.value[groups.value.findIndex(g => g.key === groupKey) + delta]
  if (!delta || !target) return
  event.preventDefault()
  await moveTo(participant.id, target.key)
  await nextTick()
  document.getElementById(`poignee-${participant.id}`)?.focus()
}

useDragLists({
  item: '.person',
  list: '.people',
  sort: false, // les joueurs restent rangés par ordre alphabétique
  onMove: moveTo,
})

function rename(participant: Participant) {
  const name = window.prompt('Nouveau nom', participant.name)
  if (name && name.trim() && name.trim() !== participant.name) renameParticipant(participant, name)
}

function reset(participant: Participant) {
  if (window.confirm(`Réinitialiser « ${participant.name} » ?\nSon nom redevient disponible et l’appareil qui l’avait choisi est déconnecté. Les réponses de son équipe sont conservées.`)) {
    resetParticipant(participant)
  }
}

function remove(participant: Participant) {
  if (window.confirm(`Supprimer « ${participant.name} » de la partie ?`)) deleteParticipant(participant)
}

const plural = (n: number, word: string) => `${n} ${word}${n > 1 ? 's' : ''}`
</script>

<template>
  <div class="page">
    <AdminTopBar title="Équipes" :subtitle="loading ? undefined : `${plural(teams.length, 'équipe')}, ${plural(participants.length, 'joueur')}, ${plural(claimedCount, 'connecté')}`" />

    <p v-if="error" class="form-error" role="alert">{{ error }}</p>
    <p v-if="loading" class="empty">Chargement…</p>

    <template v-else>
      <div class="split">
      <div class="split__main">
      <p v-if="unplaced" class="alert">
        {{ plural(unplaced, 'joueur') }} sans équipe : {{ unplaced > 1 ? 'leurs noms n’apparaissent' : 'son nom n’apparaît' }}
        pas dans la liste de choix tant qu’{{ unplaced > 1 ? 'ils n’ont' : 'il n’a' }} pas d’équipe.
      </p>
      <p v-if="!teams.length" class="empty">Aucune équipe pour l’instant.</p>
      <p class="visually-hidden" role="status">{{ announcement }}</p>

      <!-- Une carte par équipe -->
      <div ref="deck" class="deck teams">
        <section v-for="group in groups" :key="group.key" class="panel">
          <div v-if="group.team && editing?.id === group.team.id" class="edit">
            <div class="field">
              <label class="field__label" for="team-name">Nom de l’équipe</label>
              <input id="team-name" v-model="editing.name" class="input" type="text" @keydown.enter.prevent="saveEdit(group.team)">
            </div>
            <AdminColorPicker v-model="editing.color" :colors="TEAM_COLORS" />
            <div class="row">
              <AppButton variant="dark" @click="saveEdit(group.team)">Enregistrer</AppButton>
              <AppButton variant="outline" @click="editing = null">Annuler</AppButton>
              <AppButton variant="danger" @click="removeTeam(group.team)">
                <Trash2 :size="16" aria-hidden="true" /> Supprimer
              </AppButton>
            </div>
          </div>
          <div v-else class="panel__head">
            <h2 class="panel__title group-title">
              <span v-if="group.team" class="dot" :style="{ background: group.team.color }" />
              <span class="group-title__name">{{ group.team?.name ?? 'Sans équipe' }}</span>
            </h2>
            <span class="muted">{{ plural(group.members.length, 'joueur') }}</span>
            <button v-if="group.team" type="button" class="icon-btn" :aria-label="`Modifier ${group.team.name}`" title="Modifier" @click="startEdit(group.team)">
              <Pencil :size="16" aria-hidden="true" />
            </button>
          </div>

          <ul class="people" :class="{ 'is-empty': !group.members.length }" :data-key="group.key" :data-empty="group.team ? 'Aucun joueur' : 'Dépose ici un joueur à retirer de son équipe'">
            <li v-for="p in group.members" :key="p.id" class="person" :data-id="p.id">
              <button
                :id="`poignee-${p.id}`"
                type="button"
                class="drag-handle"
                :aria-label="`Déplacer ${p.name} : flèches gauche et droite pour changer d’équipe`"
                title="Glisser vers une autre équipe"
                @keydown="onKey($event, p, group.key)"
              >
                <GripVertical :size="18" aria-hidden="true" />
              </button>
              <div class="person__text">
                <button type="button" class="person__name" :title="`Renommer ${p.name}`" @click="rename(p)">{{ p.name }}</button>
                <span class="state" :title="p.claimed_by ? `Depuis ${formatDateTime(p.claimed_at)}` : undefined">{{ p.claimed_by ? 'Connecté' : 'Pas encore connecté' }}</span>
              </div>
              <button type="button" class="icon-btn" :class="{ 'is-hidden': !p.claimed_by }" :disabled="!p.claimed_by" :aria-label="`Libérer le nom ${p.name}`" title="Libérer ce nom" @click="reset(p)">
                <RotateCcw :size="16" aria-hidden="true" />
              </button>
              <button type="button" class="icon-btn icon-btn--danger" :aria-label="`Supprimer ${p.name}`" title="Supprimer" @click="remove(p)">
                <Trash2 :size="16" aria-hidden="true" />
              </button>
            </li>
          </ul>
        </section>
      </div>
      </div>

      <aside class="split__side" aria-label="Ajouts">
      <!-- Ajout de joueurs -->
      <section class="panel side-card">
        <h2 class="panel__title">Ajouter des joueurs</h2>
        <form class="add" @submit.prevent="submitParticipants">
          <div class="field add__names">
            <label class="field__label" for="new-names">Noms</label>
            <textarea id="new-names" v-model="newNames" class="input" rows="4" placeholder="Camille&#10;Hugo" />
            <span class="field__hint">Un nom par ligne (ou séparés par des virgules). Les doublons sont ignorés.</span>
          </div>
          <div class="add__team">
            <div class="field">
              <label class="field__label" for="new-names-team">Équipe</label>
              <select id="new-names-team" v-model="newNamesTeam" class="input">
                <option :value="null">Sans équipe</option>
                <option v-for="team in teams" :key="team.id" :value="team.id">{{ team.name }}</option>
              </select>
            </div>
            <AdminActionButton type="submit" variant="dark" :icon="UserPlus" :disabled="!newNames.trim()" :loading="addingParticipants">Ajouter</AdminActionButton>
          </div>
        </form>
        <p v-if="addFeedback" class="feedback" role="status">{{ addFeedback }}</p>
      </section>

      <!-- Ajout d'une équipe -->
      <section class="panel side-card">
        <h2 class="panel__title">Ajouter une équipe</h2>
        <form class="add" @submit.prevent="submitTeam">
          <div class="field add__name">
            <label class="field__label" for="new-team">Nom</label>
            <input id="new-team" v-model="newTeam.name" class="input" type="text">
          </div>
          <div class="field">
            <span class="field__label">Couleur</span>
            <div class="add__colors"><AdminColorPicker v-model="newTeam.color" :colors="TEAM_COLORS" /></div>
          </div>
          <AdminActionButton type="submit" variant="dark" :icon="Plus" :disabled="!newTeam.name.trim()" :loading="addingTeam">Ajouter l’équipe</AdminActionButton>
        </form>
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
  padding: var(--space-6) var(--space-4);
  color: var(--color-text-muted);
  text-align: center;
}

.panel {
  min-width: 0;
  padding: 16px 20px;
  background: var(--color-surface);
}

/* Lignes d'un pixel : la hauteur de chaque carte est donnée par pack() */
.deck.teams {
  grid-auto-flow: row dense;
  grid-auto-rows: 1px;
  row-gap: 0;
}

.panel__head {
  display: flex;
  align-items: center;
  gap: 10px;
  min-height: var(--tap-min);
}

.panel__head .panel__title {
  flex: 1;
  min-width: 0;
}

.group-title {
  display: flex;
  align-items: center;
  gap: 10px;
}

.group-title__name {
  overflow-wrap: anywhere;
}

.muted {
  color: var(--color-text-muted);
  font-size: 0.9375rem;
}

.dot {
  flex: none;
  width: 14px;
  height: 14px;
  border-radius: 50%;
}

.row {
  display: flex;
  flex-wrap: wrap;
  gap: var(--space-2);
}

.edit {
  display: grid;
  gap: var(--space-3);
  padding-bottom: var(--space-3);
}

.add,
.add__team {
  display: grid;
  gap: var(--space-3);
}

.feedback {
  font-weight: 600;
}

.alert {
  padding: var(--space-3) var(--space-4);
  border-radius: var(--radius-md);
  background: var(--status-pending-bg);
  color: var(--status-pending-fg);
}

.people {
  margin: 0;
  padding: 0;
  list-style: none;
}

/* Une équipe vide reste une cible pour déposer un joueur */
.people.is-empty {
  position: relative;
  min-height: 56px;
  margin-bottom: 6px;
  border: 1px dashed var(--control-border);
  border-radius: var(--radius-md);
}

.people.is-empty::after {
  position: absolute;
  inset: 0;
  display: grid;
  place-items: center;
  color: var(--color-text-muted);
  content: attr(data-empty);
  font-size: 0.875rem;
  pointer-events: none;
}

.person {
  display: flex;
  align-items: center;
  gap: 2px;
  min-height: 56px;
  border-top: 1px solid var(--color-border);
}

.person__text {
  display: flex;
  flex: 1;
  flex-direction: column;
  min-width: 0;
}

.person__name {
  padding: 0;
  border: none;
  background: none;
  color: inherit;
  font-weight: 600;
  overflow-wrap: anywhere;
  text-align: left;
}

.person__name:hover {
  text-decoration: underline;
}

.state {
  color: var(--color-text-muted);
  font-size: 0.8125rem;
}

.icon-btn {
  display: grid;
  flex: none;
  place-items: center;
  width: 40px;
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

/* Garde les boutons alignés d'une ligne à l'autre */
.is-hidden {
  visibility: hidden;
}
</style>
