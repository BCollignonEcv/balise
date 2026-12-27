<script setup lang="ts">
import { Check, Maximize2, Minus, PackageCheck, Play, Plus, Trash2, X } from '@lucide/vue'
import type { AnswerItem, SubmissionStatus } from '~/types/database'
import type { MissionWithSecret } from '~/composables/useAdminReview'
import type { useMissionReview } from '~/composables/useMissionReview'

/** Onglet Correction : les envois de chaque équipe pour une mission. */
const props = defineProps<{
  mission: MissionWithSecret
  review: ReturnType<typeof useMissionReview>
  /** Équipe à afficher en arrivant (lien depuis une autre page). */
  initialTeam?: string | null
}>()

const { teams, byTeam, loaded, error, decide, setBonus, validateWithoutAnswer, addFile, removals, removeItem, undo, hold, release } = props.review

const rows = computed(() => teams.value.map((team) => {
  const submission = byTeam.value.get(team.id) ?? null
  const points = submission ? submissionPoints(submission, props.mission) : { base: 0, bonus: 0 }
  return {
    team,
    submission,
    items: submission?.items ?? [],
    pending: submission ? itemsToReview(submission) : 0,
    points: points.base + points.bonus,
  }
}))
const best = computed(() => Math.max(1, ...rows.value.map(r => r.points)))

/* ---- Équipe affichée : d'abord la première qui a quelque chose à corriger ---- */
const teamId = ref<string | null>(null)
watch(rows, (list) => {
  if (list.some(r => r.team.id === teamId.value)) return
  teamId.value = list.find(r => r.team.id === props.initialTeam)?.team.id
    ?? list.find(r => r.pending)?.team.id
    ?? list[0]?.team.id
    ?? null
}, { immediate: true })
const current = computed(() => rows.value.find(r => r.team.id === teamId.value) ?? null)

/** Prochaine équipe à corriger, dans l'ordre affiché. */
const nextRow = computed(() => {
  const i = rows.value.findIndex(r => r.team.id === teamId.value)
  return [...rows.value.slice(i + 1), ...rows.value.slice(0, Math.max(0, i))].find(r => r.items.some(x => x.status === 'pending')) ?? null
})

const { urls } = useSignedUrls(() => (current.value?.items ?? []).flatMap(i => (i.media ? [i.media.path] : [])), 'admin')

/* ---- Décisions ---- */
// Les erreurs sont affichées par l'écran (review.error) : rien de plus à faire ici.
const ignore = () => {}
function judge(item: AnswerItem, status: SubmissionStatus) {
  if (item.status !== status) decide(item, status, props.mission).catch(ignore)
}

/** Case qui vient d'être jugée à la souris : son voile reste masqué jusqu'au prochain survol. */
const settledId = ref<string | null>(null)
function judgeInGrid(event: MouseEvent, item: AnswerItem, status: SubmissionStatus) {
  // detail = 0 : bouton activé au clavier, le voile doit rester visible
  if (event.detail > 0) settledId.value = item.id
  judge(item, status)
}

const count = computed(() => current.value?.submission?.validation_count ?? 0)
const bonusMax = computed(() => Math.max(props.mission.bonus_max ?? 0, current.value?.submission?.bonus_count ?? 0))
const bonusCount = computed(() => current.value?.submission?.bonus_count ?? 0)
function changeBonus(value: number) {
  if (current.value?.submission) setBonus(current.value.submission.id, value).catch(ignore)
}

const formula = computed(() => {
  const { base_points: base, bonus_points: bonus } = props.mission
  const parts = [`${count.value} × ${base} pts`]
  if (bonusCount.value) parts.push(`${bonusCount.value > 1 ? `${bonusCount.value} × ` : ''}${bonus} de bonus`)
  return parts.join(' + ')
})

/* ---- Ajouter à la place de l'équipe ---- */
const adding = ref(false)
const addInput = ref<HTMLInputElement | null>(null)
const accept = computed(() =>
  [props.mission.answer_types.includes('photo') && 'image/*', props.mission.answer_types.includes('video') && 'video/*'].filter(Boolean).join(','))

async function onAdd(event: Event) {
  const input = event.target as HTMLInputElement
  const files = [...(input.files ?? [])]
  const team = teamId.value
  if (!files.length || !team) return
  adding.value = true
  try {
    for (const file of files) await addFile(team, file)
  }
  catch { /* affichée par l'écran */ }
  finally {
    adding.value = false
    input.value = ''
  }
}

async function validateAnyway() {
  if (!current.value || !window.confirm(`Valider « ${props.mission.title} » pour ${current.value.team.name}, sans réponse envoyée ?`)) return
  adding.value = true
  await validateWithoutAnswer(current.value.team.id).catch(ignore)
  adding.value = false
}

function destroy(item: AnswerItem) {
  const team = current.value?.team.name
  removeItem(item, item.kind === 'manual' ? `Validation de ${team} annulée` : `${KIND_LABEL[item.kind]} de ${team} supprimé${['photo', 'video', 'gps'].includes(item.kind) ? 'e' : ''}`)
}

/** Une seule photo ou vidéo : elle est montrée entière et en grand. */
const single = computed(() => current.value?.items.length === 1 && !!current.value.items[0]!.media)

/* ---- Vue agrandie ---- */
const openId = ref<string | null>(null)
const pendingItems = computed(() => current.value?.items.filter(i => i.status === 'pending') ?? [])
function openNextTeam() {
  if (!nextRow.value) return
  const first = nextRow.value.items.find(i => i.status === 'pending')!
  teamId.value = nextRow.value.team.id
  openId.value = first.id
}

const STATUS_LABEL = { pending: 'à vérifier', validated: 'validé', refused: 'refusé' }
const KIND_LABEL = { photo: 'Photo', video: 'Vidéo', text: 'Texte', gps: 'Position', manual: 'Validation sans envoi' }
</script>

<template>
  <p v-if="!loaded && !error" class="empty">Chargement…</p>
  <p v-else-if="!teams.length" class="empty">Aucune équipe dans cette partie.</p>
  <div v-else class="split">
    <div class="split__main">
      <p v-if="error" class="form-error" role="alert">{{ error }}</p>
      <p v-if="mission.description" class="brief">{{ mission.description }}</p>
      <p v-if="mission.validation_mode === 'auto' && !rows.some(r => r.pending)" class="auto">
        <strong>Rien à corriger ici.</strong>
        L’application vérifie chaque réponse et donne les points toute seule. Tu peux quand même changer une décision.
      </p>

      <div class="teams" role="group" aria-label="Équipes">
        <button
          v-for="r in rows"
          :key="r.team.id"
          type="button"
          class="team"
          :class="{ 'is-done': !r.pending }"
          :aria-pressed="r.team.id === teamId"
          @click="teamId = r.team.id"
        >
          <AdminTeamDot :color="r.team.color" />
          {{ r.team.name }}
          <span v-if="r.pending" class="team__count">{{ r.pending }}<span class="visually-hidden"> à vérifier</span></span>
        </button>
      </div>

      <template v-if="current">
        <input v-if="accept" ref="addInput" class="add-input" type="file" :accept="accept" multiple hidden @change="onAdd">
        <div v-if="current.items.length" class="bar">
          <AppButton v-if="pendingItems.length" variant="dark" @click="openId = pendingItems[0]!.id">
            <Maximize2 :size="16" aria-hidden="true" /> Corriger en grand
          </AppButton>
          <AppButton v-if="accept" variant="outline" :loading="adding" @click="addInput?.click()">
            <Plus :size="16" aria-hidden="true" /> Ajouter<span class="visually-hidden"> un fichier à la place de {{ current.team.name }}</span>
          </AppButton>
          <span class="bar__hint">Au survol : refuser à gauche, valider à droite</span>
        </div>

        <ul v-if="current.items.length" class="grid" :class="{ 'is-single': single }">
          <li v-for="(item, i) in current.items" :key="item.id" class="item" :class="[`item--${item.status}`, { 'is-settled': settledId === item.id, 'item--words': !item.media }]" @mouseleave="settledId = null">
            <button
              type="button"
              class="item__open"
              :aria-label="`${KIND_LABEL[item.kind]} ${i + 1}, ${STATUS_LABEL[item.status]} : agrandir`"
              @click="openId = item.id"
            >
              <img v-if="item.kind === 'photo' && urls[item.media!.path]" :src="urls[item.media!.path]" alt="" loading="lazy">
              <template v-else-if="item.kind === 'video' && urls[item.media!.path]">
                <video :src="`${urls[item.media!.path]}#t=0.1`" muted playsinline preload="metadata" />
                <Play class="item__play" :size="34" aria-hidden="true" />
              </template>
              <span v-else-if="item.kind === 'text'" class="item__text">« {{ item.text_answer }} »</span>
              <span v-else-if="item.kind === 'gps'" class="item__text">
                Position
                <small v-if="item.distance_m != null">à {{ Math.round(item.distance_m) }} m de la cible</small>
                <small v-else-if="item.accuracy_m">précise à {{ Math.round(item.accuracy_m) }} m</small>
              </span>
              <span v-else-if="item.kind === 'manual'" class="item__text"><PackageCheck :size="26" aria-hidden="true" /> Sans envoi</span>
            </button>
            <!-- Au survol : la moitié gauche refuse, la moitié droite valide -->
            <div class="item__actions">
              <button type="button" class="act act--no" :aria-pressed="item.status === 'refused'" @click="judgeInGrid($event, item, 'refused')">
                <X :size="30" aria-hidden="true" /> Refuser
              </button>
              <button type="button" class="act act--yes" :aria-pressed="item.status === 'validated'" @click="judgeInGrid($event, item, 'validated')">
                <Check :size="30" aria-hidden="true" /> Valider
              </button>
              <!-- Au clavier, la case elle-même s'ouvre déjà en grand -->
              <button type="button" class="item__zoom" title="Agrandir" aria-hidden="true" tabindex="-1" @click="openId = item.id">
                <Maximize2 :size="18" aria-hidden="true" />
              </button>
              <button
                type="button"
                class="item__zoom item__delete"
                title="Supprimer"
                :aria-label="`Supprimer ${KIND_LABEL[item.kind].toLowerCase()} ${i + 1}`"
                @click="destroy(item)"
              >
                <Trash2 :size="18" aria-hidden="true" />
              </button>
            </div>
            <span v-if="item.status !== 'pending'" class="item__mark" :class="`item__mark--${item.status}`" aria-hidden="true">
              <Check v-if="item.status === 'validated'" :size="18" :stroke-width="3" />
              <X v-else :size="18" :stroke-width="3" />
            </span>
          </li>
        </ul>

        <div v-if="!current.items.length" class="none">
          <p>{{ current.team.name }} n’a rien envoyé.</p>
          <AppButton variant="outline" :loading="adding" @click="validateAnyway">
            <PackageCheck :size="16" aria-hidden="true" /> Valider quand même
          </AppButton>
          <AppButton v-if="accept" variant="outline" :loading="adding" @click="addInput?.click()">
            <Plus :size="16" aria-hidden="true" /> Ajouter<span class="visually-hidden"> un fichier à la place de {{ current.team.name }}</span>
          </AppButton>
        </div>
      </template>
    </div>

    <aside v-if="current" class="split__side" aria-label="Points">
      <section class="panel side-card">
        <h2 class="panel__title named"><AdminTeamDot :color="current.team.color" /> {{ current.team.name }}</h2>
        <div>
          <p class="points">{{ current.points }} pts</p>
          <p class="muted">{{ formula }}<template v-if="mission.max_validations > 1">, maximum {{ mission.max_validations }}</template></p>
        </div>
        <NuxtLink :to="`/admin/parties/${mission.game_id}/validation/${current.team.id}`" class="link">Score et ajustements de l’équipe</NuxtLink>
      </section>

      <section v-if="mission.bonus_label" class="panel side-card">
        <h2 class="panel__title">Bonus</h2>
        <label v-if="bonusMax === 1" class="bonus" :class="{ 'is-off': !count }">
          <input type="checkbox" class="bonus__box" :checked="bonusCount > 0" :disabled="!count" @change="changeBonus(($event.target as HTMLInputElement).checked ? 1 : 0)">
          <span><strong>+ {{ mission.bonus_points }} pts</strong><br>{{ mission.bonus_label }}</span>
        </label>
        <template v-else>
          <p>{{ mission.bonus_label }}, <strong>+ {{ mission.bonus_points }} pts</strong> chacun</p>
          <div class="stepper">
            <button type="button" class="stepper__btn" :disabled="!bonusCount" aria-label="Retirer un bonus" @click="changeBonus(bonusCount - 1)"><Minus :size="18" aria-hidden="true" /></button>
            <span class="stepper__value" role="status">{{ bonusCount }} / {{ bonusMax }}</span>
            <button type="button" class="stepper__btn" :disabled="!count || bonusCount >= bonusMax" aria-label="Ajouter un bonus" @click="changeBonus(bonusCount + 1)"><Plus :size="18" aria-hidden="true" /></button>
          </div>
        </template>
        <div v-if="current.submission?.bonus_state === 'pending'" class="todo">
          <p>À vérifier : la réponse a été validée automatiquement.</p>
          <AppButton variant="outline" block @click="changeBonus(0)">Pas de bonus</AppButton>
        </div>
        <p v-else-if="!count" class="muted">Valide d’abord une réponse de l’équipe.</p>
      </section>

      <section class="panel side-card">
        <h2 class="panel__title">Sur cette mission</h2>
        <ul class="scores">
          <li v-for="r in rows" :key="r.team.id" :class="{ 'is-current': r.team.id === teamId }">
            <AdminTeamDot :color="r.team.color" />
            <span class="scores__name">{{ r.team.name }}</span>
            <span class="scores__bar" aria-hidden="true"><span :style="{ width: `${(r.points / best) * 100}%` }" /></span>
            <span class="scores__points">{{ r.points }}<span class="visually-hidden"> points</span></span>
          </li>
        </ul>
      </section>
    </aside>

    <AdminItemViewer
      v-if="openId && current"
      v-model:current="openId"
      :mission="mission"
      :team-name="current.team.name"
      :team-color="current.team.color"
      :items="current.items"
      :urls="urls"
      :next="nextRow ? { name: nextRow.team.name, count: nextRow.items.filter(i => i.status === 'pending').length } : null"
      @decide="judge"
      @remove="destroy"
      @next-team="openNextTeam"
      @close="openId = null"
    >
      <!-- La vue agrandie passe devant toute la page : le message doit être dedans -->
      <AdminUndoToasts :removals="removals" @undo="undo" @hold="hold" @release="release" />
    </AdminItemViewer>
    <AdminUndoToasts v-else :removals="removals" @undo="undo" @hold="hold" @release="release" />
  </div>
</template>

<style scoped>
.empty {
  padding: var(--space-8) var(--space-4);
  color: var(--color-text-muted);
  text-align: center;
}

.muted {
  color: var(--color-text-muted);
}

.brief {
  max-width: 70ch;
  color: var(--color-text-muted);
  white-space: pre-line;
}

.auto {
  padding: 16px 20px;
  border-radius: var(--radius-lg);
  background: var(--color-surface);
  box-shadow: var(--admin-shadow);
}

.teams {
  display: flex;
  flex-wrap: wrap;
  gap: 8px;
}

.team {
  display: inline-flex;
  align-items: center;
  gap: 8px;
  min-height: 46px;
  padding: 0 14px;
  border: 1px solid var(--control-border);
  border-radius: 12px;
  background: var(--color-surface);
  color: var(--color-text);
  font-weight: 600;
}

.team.is-done {
  border-color: transparent;
  background: var(--admin-tabs-bg);
}

.team[aria-pressed='true'] {
  border-color: var(--color-text);
  background: var(--color-text);
  color: #FFFFFF;
}

.team__count {
  min-width: 26px;
  padding: 3px 7px;
  border-radius: 13px;
  background: var(--admin-todo);
  color: #1C1B19;
  font-size: 0.8125rem;
  text-align: center;
}

.bar {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 12px;
  min-height: var(--tap-min);
}

.bar__hint {
  margin-left: auto;
  color: var(--color-text-muted);
  font-size: 0.9375rem;
}

.grid {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(min(100%, 210px), 1fr));
  gap: 14px;
  margin: 0;
  padding: 0;
  list-style: none;
}

.item {
  position: relative;
  aspect-ratio: 4 / 3;
}

.item {
  border: 4px solid #C9C3B6;
  background: var(--color-surface);
}

.item--pending {
  border-color: var(--admin-todo);
}

.item__open {
  position: absolute;
  inset: 0;
  display: grid;
  place-items: center;
  padding: 0;
  overflow: hidden;
  border: none;
  background: none;
  color: var(--color-text);
  cursor: zoom-in;
}

.item__open img,
.item__open video {
  width: 100%;
  height: 100%;
  object-fit: cover;
}

.item--validated .item__open > *,
.item--refused .item__open > * {
  opacity: 0.55;
}

/* Une seule photo : la case épouse l'image, entière et bien visible */
.is-single {
  display: block;
}

.is-single .item {
  width: fit-content;
  min-width: min(100%, 280px);
  max-width: 100%;
  aspect-ratio: auto;
}

.is-single .item__open {
  position: relative;
  width: 100%;
  min-height: 210px;
}

.is-single .item__open img,
.is-single .item__open video {
  display: block;
  width: auto;
  max-width: 100%;
  height: auto;
  max-height: max(320px, calc(100vh - 350px));
  object-fit: contain;
}

.is-single .item .item__open > * {
  opacity: 1;
}

.item__play {
  position: absolute;
  padding: 7px;
  border-radius: 50%;
  background: #1C1B19;
  color: #FFFFFF;
}

.item__text {
  display: grid;
  justify-items: center;
  gap: 6px;
  max-height: 100%;
  padding: 12px;
  overflow: hidden;
  font-family: var(--font-heading);
  font-size: 1.25rem;
  overflow-wrap: anywhere;
}

.item__text small {
  color: var(--color-text-muted);
  font-family: var(--font-body);
  font-size: 0.875rem;
}

.item__mark {
  position: absolute;
  top: 8px;
  right: 8px;
  display: grid;
  place-items: center;
  width: 30px;
  height: 30px;
  border-radius: 50%;
  background: #1C1B19;
  color: #FFFFFF;
  box-shadow: 0 0 0 1.5px #FFFFFF;
  pointer-events: none;
}

.item__mark--refused {
  background: var(--status-refused-fg);
}

.item__actions {
  position: absolute;
  inset: 0;
  display: grid;
  grid-template-columns: 1fr 1fr;
  opacity: 0;
  transition: opacity 0.12s;
}

.item:hover .item__actions,
.item:has(:focus-visible) .item__actions {
  opacity: 1;
}

/* Décision prise : la photo redevient visible, un clic l'ouvre en grand */
.item.is-settled .item__actions {
  opacity: 0;
  pointer-events: none;
}

.act {
  display: grid;
  place-content: center;
  justify-items: center;
  gap: 4px;
  padding: 0;
  border: none;
  background: rgba(28, 27, 25, .66);
  color: #FFFFFF;
  font-weight: 600;
}

.act + .act {
  border-left: 1px solid rgba(255, 255, 255, .35);
}

/* Texte, position : sans cela, les mots se liraient à travers le voile */
.item--words .act {
  background: rgba(28, 27, 25, .95);
}

.item .act--no:hover,
.item .act--no:focus-visible {
  background: rgba(163, 39, 27, .95);
}

.item .act--yes:hover,
.item .act--yes:focus-visible {
  background: rgba(255, 255, 255, .97);
  color: #1C1B19;
}

.act:focus-visible {
  outline: 3px solid var(--color-text);
  outline-offset: -5px;
}

.item__zoom {
  position: absolute;
  top: 6px;
  left: 6px;
  display: grid;
  place-items: center;
  width: 38px;
  height: 38px;
  border: none;
  border-radius: var(--radius-md);
  background: #1C1B19;
  color: #FFFFFF;
  cursor: zoom-in;
}

.item__delete {
  left: 50px;
  cursor: pointer;
}

.item__zoom:hover {
  background: #FFFFFF;
  color: #1C1B19;
}

.item__delete:hover {
  color: var(--status-refused-fg);
}

/* Écran tactile : pas de survol, un appui ouvre l'envoi en grand */
@media (hover: none) {
  .item__actions,
  .bar__hint {
    display: none;
  }
}

.none {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 14px;
}

.named {
  display: flex;
  align-items: center;
  gap: 10px;
}

.points {
  font-size: 1.875rem;
  font-weight: 700;
  line-height: 1.2;
}

.link {
  color: var(--color-text);
  font-weight: 600;
}

.bonus {
  display: flex;
  gap: 12px;
  cursor: pointer;
}

.bonus.is-off {
  color: var(--color-text-muted);
  cursor: default;
}

.bonus__box {
  flex: none;
  width: 24px;
  height: 24px;
  margin: 0;
  accent-color: #1C1B19;
}

.todo {
  display: grid;
  gap: 10px;
  padding: 12px;
  border-radius: var(--radius-md);
  background: var(--status-pending-bg);
  color: var(--status-pending-fg);
}

.stepper {
  display: flex;
  align-items: center;
  gap: 14px;
}

.stepper__btn {
  display: grid;
  place-items: center;
  width: var(--tap-min);
  height: var(--tap-min);
  border: 1px solid var(--control-border);
  border-radius: var(--radius-md);
  background: #FFFFFF;
  color: var(--color-text);
}

.stepper__btn:disabled {
  opacity: 0.4;
}

.stepper__value {
  font-weight: 700;
}

.scores {
  display: grid;
  gap: 8px;
  margin: 0;
  padding: 0;
  list-style: none;
}

.scores li {
  display: flex;
  align-items: center;
  gap: 10px;
}

.scores__name {
  flex: 0 1 110px;
  min-width: 0;
  overflow-wrap: anywhere;
}

.scores__bar {
  flex: 1;
  height: 9px;
  background: #D3CFC6;
}

.scores__bar span {
  display: block;
  height: 100%;
  background: #8D877A;
}

.scores__points {
  min-width: 34px;
  text-align: right;
}

.scores .is-current {
  font-weight: 700;
}

.is-current .scores__bar span {
  background: #1C1B19;
}

@media (max-width: 640px) {
  .grid {
    grid-template-columns: repeat(2, minmax(0, 1fr));
    gap: 8px;
  }

  .bar > :deep(.btn) {
    flex: 1;
  }
}
</style>
