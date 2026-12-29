<script setup lang="ts">
import { Copy, Minus, PackageCheck, Plus, X, LockOpen } from '@lucide/vue'
import type { AnswerItem, RefusalReason } from '~/types/database'
import type { MissionWithSecret } from '~/composables/useAdminReview'
import type { useMissionReview } from '~/composables/useMissionReview'

/** Onglet Correction : les envois de chaque équipe pour une mission. */
const props = defineProps<{
  mission: MissionWithSecret
  review: ReturnType<typeof useMissionReview>
  /** Équipe à afficher en arrivant (lien depuis une autre page). */
  initialTeam?: string | null
  /** Image par image, ou plusieurs à la fois. */
  mode: 'single' | 'batch'
}>()

const { teams, byTeam, loaded, error, decide, markDistinct, setBonus, validateWithoutAnswer, addFile, removals, removeItems, undo, hold, release } = props.review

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

const { urls } = useSignedUrls(() => (current.value?.items ?? []).flatMap(i => (i.media ? [i.media.path] : [])), 'admin')

/* ---- Doublons possibles ---- */
const items = computed(() => current.value?.items ?? [])
const groups = computed(() => duplicateGroups(items.value))
const groupNumber = computed(() => new Map(groups.value.flatMap((g, n) => g.map(i => [i.id, n + 1] as const))))
/** Les deux photos comparées. */
const pairIds = ref<[string, string] | null>(null)
const pair = computed(() => {
  const found = pairIds.value?.map(id => items.value.find(i => i.id === id)).filter(i => !!i)
  return found?.length === 2 ? found as [AnswerItem, AnswerItem] : null
})

function compare(a: AnswerItem, b: AnswerItem) {
  openId.value = null
  refusedIds.value = []
  // Dans l'ordre d'envoi
  pairIds.value = items.value.indexOf(a) < items.value.indexOf(b) ? [a.id, b.id] : [b.id, a.id]
}
function compareWithTwin(item: AnswerItem) {
  const group = groups.value.find(g => g.includes(item))
  const twin = group?.find(i => i !== item)
  if (twin) compare(item, twin)
}
function keepOne(item: AnswerItem) {
  const other = pair.value?.find(i => i !== item)
  pairIds.value = null
  if (!other || !hasRoom(item.weight, [item, other])) return
  decide([item], 'validated').catch(ignore)
  decide([other], 'refused', () => 'duplicate').catch(ignore)
  unselect([item, other])
}
function keepBoth() {
  if (!pair.value) return
  const [a, b] = pair.value
  pairIds.value = null
  if (!hasRoom(a.weight + b.weight, [a, b])) return
  markDistinct(a, [b]).catch(ignore)
  decide([a, b], 'validated').catch(ignore)
  unselect([a, b])
}

/* ---- Décisions ---- */
// Les erreurs sont affichées par l'écran (review.error) : rien de plus à faire ici.
const ignore = () => {}

/* ---- Maximum de validations d'une mission répétable ---- */
// Mission simple : plusieurs photos peuvent être bonnes, les points sont donnés une seule fois.
/** Une réponse de chaque type est demandée : c'est l'ensemble qui rapporte les points. */
const everyType = computed(() => props.mission.answer_rule === 'all' && props.mission.answer_types.length > 1)
const maximum = computed(() => (props.mission.max_validations > 1 && !everyType.value ? props.mission.max_validations : Infinity))
const used = (without: AnswerItem[] = []) =>
  items.value.reduce((sum, i) => sum + (i.status === 'validated' && !without.includes(i) ? i.weight : 0), 0)

const notice = ref<{ id: number; text: string } | null>(null)
let noticeTimer: ReturnType<typeof setTimeout> | undefined
function notify(text: string) {
  notice.value = { id: Date.now(), text }
  clearTimeout(noticeTimer)
  noticeTimer = setTimeout(() => (notice.value = null), 6000)
}
onBeforeUnmount(() => clearTimeout(noticeTimer))

/* Le bouton qui vient d'être utilisé tremble légèrement quand l'action est refusée */
let pressed: Element | null = null
function onPress(event: Event) {
  if (event instanceof KeyboardEvent) {
    // Raccourcis de la vue en grand : le bouton équivalent
    if (event.key === '+' || event.key === '=') pressed = document.querySelector('.viewer [title="Touche +"]')
    else if (event.key.toLowerCase() === 'v') pressed = document.querySelector('.viewer .big--yes')
  }
  else pressed = (event.target as Element).closest?.('button') ?? null
}
onMounted(() => {
  window.addEventListener('click', onPress, true)
  window.addEventListener('keydown', onPress, true)
})
onBeforeUnmount(() => {
  window.removeEventListener('click', onPress, true)
  window.removeEventListener('keydown', onPress, true)
})
function shake() {
  if (!pressed?.isConnected || window.matchMedia('(prefers-reduced-motion: reduce)').matches) return
  pressed.animate({ transform: [0, -3, 3, -2, 2, 0].map(x => `translateX(${x}px)`) }, { duration: 300, easing: 'ease-out' })
}
/** Action refusée : le message, et le bouton qui tremble. */
function deny(text: string) {
  notify(text)
  shake()
}

const fullText = () => `Maximum atteint pour ${current.value?.team.name} : ${maximum.value} validations sur ${maximum.value}.`
/** Reste-t-il de quoi valider ? Sinon, on le dit et rien ne change. */
function hasRoom(added: number, without: AnswerItem[] = []): boolean {
  const left = maximum.value - used(without)
  if (added <= left) return true
  deny(left > 0
    ? `Il reste ${left} validation${left > 1 ? 's' : ''} sur ${maximum.value} pour ${current.value?.team.name}, pas ${added}.`
    : fullText())
  return false
}

/** Dernières photos refusées sans raison : la barre en propose une. */
const refusedIds = ref<string[]>([])

/** Valide, sauf si un double est déjà validé (ou l'est en même temps) : il faut d'abord comparer. */
function accept(list: AnswerItem[], times?: number): boolean {
  const kept = (i: AnswerItem) => i.status === 'validated' || list.includes(i)
  for (const item of list) {
    if (item.status === 'validated') continue
    const twin = lookalikes(item, items.value).find(kept)
    if (twin) {
      compare(item, twin)
      return false
    }
  }
  const added = list.filter(i => i.status !== 'validated')
  if (!hasRoom(added.reduce((sum, i) => sum + (times ?? i.weight), 0))) return false
  refusedIds.value = []
  decide(added, 'validated', undefined, times).catch(ignore)
  return true
}

/** Fois où cet envoi peut compter au plus, vu les autres validations de l'équipe. 0 : il compte au plus une fois. */
function maxTimes(item: AnswerItem) {
  if (maximum.value === Infinity || !item.weight) return 0
  return Math.max(1, maximum.value - used([item]))
}
/** Fait compter un envoi déjà validé plusieurs fois. */
function setTimes(item: AnswerItem, times: number) {
  if (item.status !== 'validated' || times < 1 || !maxTimes(item)) return
  if (times > maxTimes(item)) return deny(fullText())
  decide([item], 'validated', undefined, times).catch(ignore)
}

/** Refuse tout de suite. Un doublon reçoit sa raison tout seul ; pour le reste, elle est proposée ensuite. */
function refuse(list: AnswerItem[]) {
  const duplicate = new Set(list.filter(i => lookalikes(i, items.value).some(t => !list.includes(t))).map(i => i.id))
  decide(list, 'refused', i => (duplicate.has(i.id) ? 'duplicate' : null)).catch(ignore)
  refusedIds.value = list.filter(i => !duplicate.has(i.id)).map(i => i.id)
}

function giveReason(reason: RefusalReason | null) {
  const list = items.value.filter(i => refusedIds.value.includes(i.id) && i.status === 'refused')
  refusedIds.value = []
  if (reason && list.length) decide(list, 'refused', () => reason).catch(ignore)
}

function destroy(list: AnswerItem[]) {
  unselect(list)
  refusedIds.value = refusedIds.value.filter(id => !list.some(i => i.id === id))
  const what = list.every(i => i.media) ? 'photo' : 'réponse'
  const label = list.length > 1 ? `${list.length} ${what}s supprimées` : { photo: 'Photo supprimée', video: 'Vidéo supprimée', text: 'Texte supprimé', gps: 'Position supprimée', manual: 'Validation annulée' }[list[0]!.kind]
  removeItems(list, `${label}, ${current.value?.team.name}`)
}

/* ---- Par sélection ---- */
const selectedIds = ref<string[]>([])
/** Présélection de ce qui reste après une validation : « Refuser » est mis en avant. */
const isRest = ref(false)
const selected = computed(() => items.value.filter(i => selectedIds.value.includes(i.id)))

function clearSelection() {
  selectedIds.value = []
  isRest.value = false
}
function unselect(list: AnswerItem[]) {
  selectedIds.value = selectedIds.value.filter(id => !list.some(i => i.id === id))
  if (!selectedIds.value.length) isRest.value = false
}
function toggle(item: AnswerItem) {
  isRest.value = false
  refusedIds.value = []
  selectedIds.value = selectedIds.value.includes(item.id)
    ? selectedIds.value.filter(id => id !== item.id)
    : [...selectedIds.value, item.id]
}
function acceptSelected() {
  if (!accept(selected.value)) return
  selectedIds.value = items.value.filter(i => i.status === 'pending').map(i => i.id)
  isRest.value = selectedIds.value.length > 0
}
function refuseSelected() {
  refuse(selected.value)
  clearSelection()
}

watch([teamId, () => props.mode], () => {
  clearSelection()
  refusedIds.value = []
})

const duplicatesLabel = computed(() => (groups.value.length > 1 ? 'Doublons possibles' : 'Doublon possible'))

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
const fileTypes = computed(() =>
  [props.mission.answer_types.includes('photo') && 'image/*', props.mission.answer_types.includes('video') && 'video/*'].filter(Boolean).join(','))
const addLabel = computed(() =>
  fileTypes.value === 'image/*' ? 'Ajouter une photo' : fileTypes.value === 'video/*' ? 'Ajouter une vidéo' : 'Ajouter une photo ou une vidéo')

async function onAdd(event: Event) {
  const input = event.target as HTMLInputElement
  const files = [...(input.files ?? [])]
  const team = teamId.value
  if (!files.length || !team) return
  if (!hasRoom(files.length)) return (input.value = '')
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

const expectedTypes = computed(() => expectedAnswer(props.mission.answer_types, 1, props.mission).toLowerCase())

/** Équipe bloquée sur une mission clé : l'organisateur lui ouvre l'étape. */
const canUnlock = computed(() => props.mission.is_key && !!props.mission.session_id && !count.value)
async function unlock() {
  if (!current.value || !window.confirm(`Débloquer l’étape pour ${current.value.team.name} ?\nLa mission clé sera comptée comme réussie, avec ses ${props.mission.base_points} points. Tu peux les retirer ensuite dans « Score et ajustements de l’équipe ».`)) return
  adding.value = true
  await validateWithoutAnswer(current.value.team.id).catch(ignore)
  adding.value = false
}

async function validateAnyway() {
  if (!current.value || !window.confirm(`Valider « ${props.mission.title} » pour ${current.value.team.name}, sans réponse envoyée ?`)) return
  adding.value = true
  await validateWithoutAnswer(current.value.team.id).catch(ignore)
  adding.value = false
}

/* ---- Vue agrandie ---- */
const openId = ref<string | null>(null)

/** Première photo à corriger : de l'équipe affichée, sinon de la première équipe qui en a. Tout corrigé : la première. */
function openLarge() {
  const isPending = (i: AnswerItem) => i.status === 'pending'
  const row = [current.value, ...rows.value].find(r => r?.items.some(isPending)) ?? [current.value, ...rows.value].find(r => r?.items.length)
  if (!row) return
  clearSelection()
  refusedIds.value = []
  teamId.value = row.team.id
  openId.value = (row.items.find(isPending) ?? row.items[0]!).id
}
defineExpose({ openLarge })

/** Une décision passe à la prochaine photo à corriger ; à la dernière, la vue se ferme. */
function advance(from: AnswerItem) {
  const at = items.value.indexOf(from)
  const next = [...items.value.slice(at + 1), ...items.value.slice(0, at)].find(i => i.status === 'pending')
  openId.value = next?.id ?? null
}
function acceptInViewer(item: AnswerItem, times?: number, bonus?: number) {
  const submission = current.value?.submission
  if (item.status !== 'validated') {
    if (!accept([item], times)) return
    if (bonus && submission) setBonus(submission.id, bonus).catch(ignore)
  }
  advance(item)
}
function refuseInViewer(item: AnswerItem) {
  if (item.status !== 'refused') refuse([item])
  advance(item)
}
</script>

<template>
  <p v-if="!loaded && !error" class="empty">Chargement…</p>
  <p v-else-if="!teams.length" class="empty">Aucune équipe dans cette partie.</p>
  <div v-else class="split has-dock">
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
          class="team swell"
          :aria-pressed="r.team.id === teamId"
          @click="teamId = r.team.id"
        >
          <AdminTeamDot :color="r.team.color" />
          {{ r.team.name }}
          <span v-if="r.pending" class="team__count">{{ r.pending }}<span class="visually-hidden"> à vérifier</span></span>
        </button>
      </div>

      <template v-if="current">
        <div v-if="groups.length" class="bar bar__narrow">
          <AdminActionButton :icon="Copy" :count="groups.length" @click="compareWithTwin(groups[0]![0]!)">{{ duplicatesLabel }}</AdminActionButton>
        </div>

        <ul v-if="current.items.length" :key="teamId ?? ''" class="grid arrive">
          <AdminReviewTile
            v-for="(item, i) in current.items"
            :key="item.id"
            :item="item"
            :url="item.media ? urls[item.media.path] : undefined"
            :position="i + 1"
            :expected="mission.secret?.expected_answer"
            :mode="mode"
            :selected="selectedIds.includes(item.id)"
            :duplicate="groupNumber.get(item.id)"
            :max-times="maxTimes(item)"
            @times="setTimes(item, $event)"
            @open="openId = item.id"
            @toggle="toggle(item)"
            @accept="accept([item])"
            @refuse="refuse([item])"
            @remove="destroy([item])"
            @compare="compareWithTwin(item)"
          />
        </ul>

        <div v-if="!current.items.length" class="none">
          <p>{{ current.team.name }} n’a rien envoyé.</p>
          <AppButton variant="outline" :loading="adding" @click="validateAnyway">
            <PackageCheck :size="16" aria-hidden="true" /> Valider quand même
          </AppButton>
        </div>

        <AdminReviewDock
          v-if="!openId && !pair"
          :key="refusedIds.join()"
          class="dock-place"
          :count="selected.length"
          :rest="isRest"
          :refused="refusedIds.length"
          @clear="clearSelection"
          @remove="destroy(selected)"
          @refuse="refuseSelected"
          @accept="acceptSelected"
          @reason="giveReason"
        />
      </template>
    </div>

    <aside v-if="current" class="split__side" aria-label="Points">
      <section class="panel side-card">
        <h2 class="panel__title named"><AdminTeamDot :color="current.team.color" /> {{ current.team.name }}</h2>
        <div>
          <p class="points">{{ current.points }} pts</p>
          <p class="muted">{{ formula }}<template v-if="mission.max_validations > 1">, maximum {{ mission.max_validations }}</template></p>
        </div>
        <p v-if="everyType" class="muted">Toutes les réponses sont demandées ({{ expectedTypes }}) : les points viennent quand chacune est validée.</p>
        <NuxtLink :to="`/admin/parties/${mission.game_id}/validation/${current.team.id}`" class="link">Score et ajustements de l’équipe</NuxtLink>
      </section>

      <section v-if="fileTypes || groups.length || canUnlock" class="panel side-card" :class="{ side__wide: !fileTypes && !canUnlock }">
        <h2 class="panel__title">Actions</h2>
        <AdminActionButton v-if="groups.length" class="side__wide" :icon="Copy" :count="groups.length" @click="compareWithTwin(groups[0]![0]!)">{{ duplicatesLabel }}</AdminActionButton>
        <AdminActionButton v-if="canUnlock" :icon="LockOpen" :loading="adding" @click="unlock">Débloquer pour cette équipe</AdminActionButton>
        <template v-if="fileTypes">
          <AdminActionButton :icon="Plus" :loading="adding" @click="addInput?.click()">
            {{ addLabel }}<span class="visually-hidden"> à la place de {{ current.team.name }}</span>
          </AdminActionButton>
          <input ref="addInput" type="file" :accept="fileTypes" multiple hidden @change="onAdd">
        </template>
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
          <AdminActionButton :icon="X" @click="changeBonus(0)">Pas de bonus</AdminActionButton>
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
      :duplicates="groupNumber"
      :max-times="maxTimes"
      @limit="deny(fullText())"
      :bonus-count="bonusCount"
      :bonus-max="bonusMax"
      :has-validated="count > 0"
      @bonus="changeBonus"
      @times="setTimes"
      @accept="acceptInViewer"
      @refuse="refuseInViewer"
      @remove="destroy([$event])"
      @compare="compareWithTwin"
      @reason="refusedIds.length && giveReason(QUICK_REASONS[$event]!.value)"
      @close="openId = null"
    >
      <AdminReviewDock :key="refusedIds.join()" :count="0" :refused="refusedIds.length" @reason="giveReason" />
      <AdminUndoToasts :removals="removals" :notice="notice" @undo="undo" @hold="hold" @release="release" />
    </AdminItemViewer>
    <AdminUndoToasts v-else :removals="removals" :notice="notice" @undo="undo" @hold="hold" @release="release" />
    <AdminDuplicateCompare v-if="pair" :pair="pair" :urls="urls" :number="groupNumber.get(pair[0].id)" @keep="keepOne" @both="keepBoth" @close="pairIds = null" />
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

/* Même forme que les onglets du menu : une barre grise, l'équipe affichée en blanc */
.teams {
  display: flex;
  flex-wrap: wrap;
  justify-self: start;
  gap: 2px;
  max-width: 100%;
  padding: 4px;
  border-radius: 14px;
  background: var(--admin-tabs-bg);
}

.team {
  display: inline-flex;
  align-items: center;
  gap: 8px;
  min-height: 44px;
  padding: 0 14px;
  border: none;
  border-radius: 11px;
  background: none;
  color: var(--color-text);
  font-weight: 500;
}

.team:hover {
  background: rgba(255, 255, 255, .35);
}

.team[aria-pressed='true'] {
  background: none;
  font-weight: 600;
}

.team__count {
  min-width: 26px;
  padding: 3px 7px;
  border-radius: 8px;
  background: var(--admin-todo);
  color: #1C1B19;
  font-size: 0.8125rem;
  font-weight: 600;
  text-align: center;
}

.bar {
  display: grid;
  gap: 8px;
}

/* La colonne de droite passe sous les photos en dessous de 1160 px : les boutons restent alors au-dessus */
@media (min-width: 1160px) {
  .bar.bar__narrow {
    display: none;
  }
}

@media (max-width: 1159px) {
  .side__wide {
    display: none;
  }
}

/* Trois photos par ligne sur un grand écran, deux sur un téléphone */
.grid {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(260px, 1fr));
  gap: 16px;
  margin: 0;
  padding: 3px;
  list-style: none;
}

@media (max-width: 640px) {
  .grid {
    grid-template-columns: repeat(2, minmax(0, 1fr));
    gap: 12px;
  }
}

/* Fixée en bas de l'écran, centrée sous les photos : entre le menu et la colonne de droite */
.dock-place {
  position: fixed;
  right: 14px;
  bottom: calc(76px + env(safe-area-inset-bottom, 0px));
  left: 14px;
  z-index: 5;
}

.dock-place.dock {
  max-width: calc(100vw - 28px);
}

/* Place pour la barre sous la fin de la page. Toujours là : si la page changeait de hauteur quand la
   barre se ferme, la photo visée bougerait sous la souris. */
.has-dock {
  padding-bottom: 92px;
}

@media (min-width: 900px) {
  .dock-place {
    right: 34px;
    bottom: 16px;
    left: 320px;
  }
}

@media (min-width: 1160px) {
  .dock-place {
    right: 412px;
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
