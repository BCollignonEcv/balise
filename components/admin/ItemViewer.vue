<script setup lang="ts">
import { Check, ChevronLeft, ChevronRight, PackageCheck, Trash2, X } from '@lucide/vue'
import type { AnswerItem, SubmissionStatus } from '~/types/database'
import type { MissionWithSecret } from '~/composables/useAdminReview'

/** Un envoi en grand, à corriger au clavier ou au doigt. Se ferme avec Échap. */
const props = defineProps<{
  mission: MissionWithSecret
  teamName: string
  teamColor: string
  items: AnswerItem[]
  urls: Record<string, string>
  /** Équipe suivante à corriger, une fois celle-ci terminée. */
  next: { name: string; count: number } | null
}>()

const emit = defineEmits<{
  decide: [item: AnswerItem, status: SubmissionStatus]
  remove: [item: AnswerItem]
  nextTeam: []
  close: []
}>()

const currentId = defineModel<string | null>('current', { required: true })

const index = computed(() => props.items.findIndex(i => i.id === currentId.value))
const item = computed(() => props.items[index.value] ?? null)
const url = computed(() => (item.value?.media ? props.urls[item.value.media.path] : undefined))
/** Tout est corrigé, juste après une décision. */
const finished = ref(false)

const target = computed(() => {
  const s = props.mission.secret
  return s?.target_lat != null && s.target_lng != null && s.radius_m != null
    ? { lat: s.target_lat, lng: s.target_lng, radius: s.radius_m }
    : null
})

const STATUS_TEXT = { pending: 'à vérifier', validated: 'validé', refused: 'refusé' }

const dialog = ref<HTMLDialogElement | null>(null)
onMounted(() => {
  dialog.value?.showModal()
  // Sur la page entière : un bouton qui disparaît emporte le focus, et les touches avec lui.
  window.addEventListener('keydown', onKey)
})
onBeforeUnmount(() => window.removeEventListener('keydown', onKey))

// L'équipe a retiré l'envoi affiché, ou il vient d'être supprimé.
watch(item, (value) => {
  if (value || finished.value) return
  const first = props.items.find(i => i.status === 'pending') ?? props.items[0]
  if (first) currentId.value = first.id
  else emit('close')
})

function go(delta: number) {
  finished.value = false
  const n = props.items.length
  if (n) currentId.value = props.items[(index.value + delta + n) % n]!.id
}

function decide(status: SubmissionStatus) {
  const current = item.value
  if (!current || finished.value) return
  emit('decide', current, status)
  // Envoi suivant à vérifier, en reprenant au début de la liste si besoin
  const after = [...props.items.slice(index.value + 1), ...props.items.slice(0, index.value)]
  const following = after.find(i => i.status === 'pending')
  if (following) currentId.value = following.id
  else finished.value = true
}

function nextTeam() {
  finished.value = false
  emit('nextTeam')
}

function onKey(event: KeyboardEvent) {
  if (event.ctrlKey || event.metaKey || event.altKey) return
  const key = event.key.toLowerCase()
  if (key === 'v') decide('validated')
  else if (key === 'r') decide('refused')
  else if (key === 'arrowleft') go(-1)
  else if (key === 'arrowright') go(1)
  else return
  event.preventDefault()
}

function destroy() {
  if (item.value) emit('remove', item.value)
}

/** Photo suivante chargée d'avance, pour un passage immédiat. */
const preload = computed(() => {
  const following = props.items.slice(index.value + 1).find(i => i.kind === 'photo' && i.status === 'pending')
  return following?.media ? props.urls[following.media.path] : undefined
})
</script>

<template>
  <dialog ref="dialog" class="viewer" :aria-label="`Correction, ${mission.title}, ${teamName}`" @close="emit('close')">
    <header class="viewer__head">
      <div>
        <strong class="viewer__title">{{ mission.title }}</strong>
        <p class="viewer__meta" aria-live="polite">
          <AdminTeamDot :color="teamColor" /> {{ teamName }}<template v-if="item && !finished">,
            {{ index + 1 }} sur {{ items.length }}, {{ STATUS_TEXT[item.status] }}<template v-if="item.participant">, par {{ item.participant.name }} à {{ formatTime(item.created_at) }}</template></template>
        </p>
      </div>
      <button v-if="item && !finished" type="button" class="viewer__btn viewer__btn--icon viewer__delete" title="Supprimer cet envoi" aria-label="Supprimer cet envoi" @click="destroy">
        <Trash2 :size="18" aria-hidden="true" />
      </button>
      <button type="button" class="viewer__btn" @click="dialog?.close()">Fermer</button>
    </header>

    <div v-if="finished" class="viewer__stage">
      <div class="done">
        <p class="done__title">{{ teamName }} : tout est corrigé</p>
        <button v-if="next" type="button" class="viewer__btn viewer__btn--yes" @click="nextTeam">
          {{ next.name }}, {{ next.count }} à vérifier <ChevronRight :size="18" aria-hidden="true" />
        </button>
        <template v-else>
          <p>Plus rien à vérifier sur cette mission.</p>
          <button type="button" class="viewer__btn viewer__btn--yes" @click="dialog?.close()">Revenir à la mission</button>
        </template>
      </div>
    </div>

    <div v-else-if="item" class="viewer__stage">
      <img v-if="item.kind === 'photo' && url" :key="item.id" class="viewer__media" :src="url" :alt="`Envoi ${index + 1} de ${teamName}`">
      <video v-else-if="item.kind === 'video' && url" :key="item.id" class="viewer__media" :src="url" controls playsinline autoplay muted />
      <p v-else-if="item.kind === 'text'" class="viewer__text">« {{ item.text_answer }} »</p>
      <div v-else-if="item.kind === 'gps'" :key="item.id" class="viewer__map">
        <AdminGpsMap :lat="item.lat!" :lng="item.lng!" :accuracy="item.accuracy_m" :target="target" :distance="item.distance_m" />
      </div>
      <p v-else-if="item.kind === 'manual'" class="viewer__text"><PackageCheck :size="32" aria-hidden="true" /> Validée sans envoi</p>
      <p v-else>Chargement…</p>
    </div>
    <img v-if="preload" class="viewer__preload" :src="preload" alt="" aria-hidden="true">

    <div v-if="item && !finished && (item.team_comment || item.admin_comment || mission.secret?.expected_answer)" class="viewer__notes">
      <p v-if="item.kind === 'text' && mission.secret?.expected_answer">Réponse attendue : « {{ mission.secret.expected_answer }} »</p>
      <p v-if="item.team_comment">Équipe : « {{ item.team_comment }} »</p>
      <p v-if="item.admin_comment">Ton message : « {{ item.admin_comment }} »</p>
    </div>

    <footer v-if="item && !finished" class="viewer__actions">
      <button type="button" class="viewer__btn viewer__nav" :disabled="items.length < 2" title="Flèche gauche" @click="go(-1)">
        <ChevronLeft :size="20" aria-hidden="true" /> <span>Précédente</span>
      </button>
      <button type="button" class="viewer__btn viewer__btn--no" :aria-pressed="item.status === 'refused'" title="Touche R" @click="decide('refused')">
        <X :size="20" aria-hidden="true" /> Refuser
      </button>
      <button type="button" class="viewer__btn viewer__btn--yes" :aria-pressed="item.status === 'validated'" title="Touche V" @click="decide('validated')">
        <Check :size="20" aria-hidden="true" /> Valider
      </button>
      <button type="button" class="viewer__btn viewer__nav" :disabled="items.length < 2" title="Flèche droite" @click="go(1)">
        <span>Suivante</span> <ChevronRight :size="20" aria-hidden="true" />
      </button>
    </footer>
    <slot />
  </dialog>
</template>

<style scoped>
.viewer {
  display: flex;
  flex-direction: column;
  gap: 14px;
  width: 100%;
  max-width: none;
  height: 100dvh;
  max-height: none;
  margin: 0;
  padding: 18px 24px calc(18px + env(safe-area-inset-bottom, 0px));
  border: none;
  background: #1C1B19;
  color: #FFFFFF;
  font-family: var(--font-body);
}

.viewer::backdrop {
  background: #1C1B19;
}

.viewer__head {
  display: flex;
  align-items: center;
  gap: 10px;
}

.viewer__head > div {
  flex: 1;
  min-width: 0;
}

.viewer__title {
  font-size: 1.125rem;
}

.viewer__meta {
  color: #D3CFC6;
}

.viewer__stage {
  display: flex;
  flex: 1;
  align-items: center;
  justify-content: center;
  min-height: 0;
}

.viewer__media {
  max-width: 100%;
  max-height: 100%;
  object-fit: contain;
}

.viewer__text {
  max-width: 800px;
  font-family: var(--font-heading);
  font-size: clamp(1.5rem, 4vw, 2.5rem);
  overflow-wrap: anywhere;
  text-align: center;
}

.viewer__map {
  width: min(100%, 900px);
  padding: 12px;
  border-radius: var(--radius-lg);
  background: var(--color-surface);
  color: var(--color-text);
}

.viewer__preload {
  position: absolute;
  width: 1px;
  height: 1px;
  opacity: 0;
}

.viewer__notes {
  text-align: center;
}

.viewer__actions {
  display: flex;
  justify-content: center;
  gap: 10px;
}

.viewer__btn {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  gap: 8px;
  min-height: 48px;
  padding: 0 18px;
  border: 1px solid #77736A;
  border-radius: var(--radius-md);
  background: transparent;
  color: #FFFFFF;
  font-weight: 600;
}

.viewer__btn:focus-visible {
  outline: 3px solid var(--admin-todo);
  outline-offset: 2px;
}

.viewer__btn:disabled {
  opacity: 0.4;
}

.viewer__btn--icon {
  width: 48px;
  padding: 0;
}

.viewer__btn--no {
  min-width: 130px;
  border-color: #FFFFFF;
}

.viewer__btn--no[aria-pressed='true'] {
  border-color: var(--status-refused-fg);
  background: var(--status-refused-fg);
}

.viewer__btn--yes {
  min-width: 130px;
  border-color: #FFFFFF;
  background: #FFFFFF;
  color: #1C1B19;
}

.done {
  display: grid;
  justify-items: center;
  gap: 18px;
  text-align: center;
}

.done__title {
  font-family: var(--font-heading);
  font-size: 1.875rem;
}

@media (max-width: 640px) {
  .viewer {
    padding: 12px 14px calc(14px + env(safe-area-inset-bottom, 0px));
  }

  .viewer__nav {
    width: 48px;
    padding: 0;
  }

  .viewer__nav span {
    position: absolute;
    width: 1px;
    height: 1px;
    overflow: hidden;
    clip: rect(0 0 0 0);
  }

  .viewer__btn--no,
  .viewer__btn--yes {
    flex: 1;
    min-width: 0;
  }
}
</style>
