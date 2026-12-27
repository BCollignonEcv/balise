<script setup lang="ts">
import { Check, Clock, MapPin, PackageCheck, Trash2, X } from '@lucide/vue'
import type { AnswerItem } from '~/types/database'

/** Tout ce que l'équipe a envoyé pour une mission, avec le statut de chaque élément. */
const props = defineProps<{
  items: AnswerItem[]
  /** Un élément pas encore corrigé peut être retiré. */
  removable: boolean
  /** L'équipe peut encore envoyer une photo : sans intérêt de le proposer une fois la partie finie. */
  canSend: boolean
  remove: (item: AnswerItem) => Promise<void>
}>()

const files = computed(() => props.items.filter(i => i.media))
const others = computed(() => props.items.filter(i => !i.media))
/** Messages liés à une photo : affichés sous la grille, où ils ont la place. */
const notes = computed(() => files.value.filter(i => i.team_comment || i.admin_comment || refusalExplanation(i)))

const { urls, failed } = useSignedUrls(() => files.value.map(i => i.media!.path), 'player')

const STATUS = {
  pending: { label: 'En attente', icon: Clock },
  validated: { label: 'Validée', icon: Check },
  refused: { label: 'Refusée', icon: X },
}

function statusLabel(item: AnswerItem) {
  const times = item.status === 'validated' && item.weight > 1 ? ` × ${item.weight}` : ''
  return STATUS[item.status].label + times
}

/** « Photo 3 », numérotée dans l'ordre d'envoi. */
function name(item: AnswerItem) {
  return `${item.kind === 'video' ? 'Vidéo' : 'Photo'} ${files.value.indexOf(item) + 1}`
}

const busyId = ref<string | null>(null)
const error = ref<string | null>(null)

async function askRemove(item: AnswerItem) {
  if (!window.confirm('Retirer cet envoi ? Toute l’équipe ne le verra plus.')) return
  busyId.value = item.id
  error.value = null
  try {
    await props.remove(item)
  }
  catch (e) {
    error.value = (e as Error).message
  }
  finally {
    busyId.value = null
  }
}
</script>

<template>
  <div class="sent">
    <p v-if="failed" class="form-error">Impossible d’afficher les fichiers pour le moment.</p>
    <p v-if="error" class="form-error" role="alert">{{ error }}</p>

    <ul v-if="files.length" class="grid">
      <li v-for="i in files" :key="i.id" class="tile" :class="`tile--${i.status}`">
        <a
          class="tile__link"
          :class="{ placeholder: !urls[i.media!.path] }"
          :href="urls[i.media!.path]"
          target="_blank"
          rel="noopener"
          :aria-label="`${name(i)}, ${statusLabel(i).toLowerCase()}${i.participant ? `, envoyée par ${i.participant.name}` : ''} : ouvrir en grand`"
        >
          <template v-if="urls[i.media!.path]">
            <img v-if="i.kind === 'photo'" :src="urls[i.media!.path]" alt="" loading="lazy">
            <video v-else :src="`${urls[i.media!.path]}#t=0.1`" muted playsinline preload="metadata" />
          </template>
        </a>
        <span class="tile__status">
          <component :is="STATUS[i.status].icon" :size="14" aria-hidden="true" /> {{ statusLabel(i) }}
        </span>
        <button
          v-if="removable && i.status === 'pending'"
          type="button"
          class="tile__remove"
          :disabled="busyId !== null"
          :aria-label="`Retirer ${name(i).toLowerCase()}`"
          @click="askRemove(i)"
        >
          <Trash2 :size="16" aria-hidden="true" />
        </button>
      </li>
    </ul>

    <ul v-if="notes.length" class="notes">
      <li v-for="i in notes" :key="i.id">
        <p v-if="refusalExplanation(i)">
          <strong>{{ name(i) }} refusée :</strong> {{ refusalExplanation(i) }}.<template v-if="canSend"> Tu peux en envoyer une nouvelle.</template>
        </p>
        <p v-if="i.admin_comment"><strong>{{ name(i) }}, organisateur :</strong> « {{ i.admin_comment }} »</p>
        <p v-if="i.team_comment" class="muted">{{ name(i) }}, équipe : « {{ i.team_comment }} »</p>
      </li>
    </ul>

    <ul v-if="others.length" class="lines">
      <li v-for="i in others" :key="i.id" class="line">
        <div class="line__text">
          <p v-if="i.kind === 'text'" class="line__answer">« {{ i.text_answer }} »</p>
          <p v-else-if="i.kind === 'gps'" class="line__answer">
            <MapPin :size="16" aria-hidden="true" /> Position<template v-if="i.accuracy_m"> (± {{ Math.round(i.accuracy_m) }} m)</template>
          </p>
          <p v-else class="line__answer"><PackageCheck :size="16" aria-hidden="true" /> Validée par l’organisateur</p>
          <p class="muted">{{ formatTime(i.created_at) }}<template v-if="i.participant">, {{ i.participant.name }}</template></p>
          <p v-if="i.team_comment" class="muted">Équipe : « {{ i.team_comment }} »</p>
          <p v-if="refusalExplanation(i)">Refusée : {{ refusalExplanation(i) }}.</p>
          <p v-if="i.admin_comment"><strong>Organisateur :</strong> « {{ i.admin_comment }} »</p>
        </div>
        <StatusBadge :status="i.status" :label="statusLabel(i)" />
        <button
          v-if="removable && i.status === 'pending'"
          type="button"
          class="line__remove"
          :disabled="busyId !== null"
          aria-label="Retirer cette réponse"
          @click="askRemove(i)"
        >
          <Trash2 :size="18" aria-hidden="true" />
        </button>
      </li>
    </ul>
  </div>
</template>

<style scoped>
.sent {
  display: flex;
  flex-direction: column;
  gap: var(--space-3);
}

.grid,
.lines,
.notes {
  margin: 0;
  padding: 0;
  list-style: none;
}

.grid {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(104px, 1fr));
  gap: var(--space-2);
}

.tile {
  position: relative;
  overflow: hidden;
  border: 1px solid var(--color-border);
  border-radius: var(--radius-md);
  background: var(--color-surface);
}

.tile__link {
  display: block;
  aspect-ratio: 1;
}

.tile__link img,
.tile__link video {
  width: 100%;
  height: 100%;
  object-fit: cover;
}

.tile--refused .tile__link {
  opacity: 0.5;
}

.tile__status {
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 4px;
  padding: 5px 4px;
  font-size: 0.8125rem;
  font-weight: 600;
}

.tile--pending .tile__status {
  background: var(--status-pending-bg);
  color: var(--status-pending-fg);
}

.tile--validated .tile__status {
  background: var(--status-validated-bg);
  color: var(--status-validated-fg);
}

.tile--refused .tile__status {
  background: var(--status-refused-bg);
  color: var(--status-refused-fg);
}

.tile__remove {
  position: absolute;
  top: 0;
  right: 0;
  display: grid;
  place-items: center;
  width: 44px;
  height: 44px;
  border: none;
  background: none;
  color: var(--color-surface);
}

/* Rond visible plus petit que la zone d'appui */
.tile__remove::before {
  position: absolute;
  inset: 6px;
  z-index: 0;
  border-radius: 50%;
  background: var(--color-text);
  content: '';
}

.tile__remove > * {
  position: relative;
}

.notes {
  display: grid;
  gap: var(--space-2);
}

.muted {
  color: var(--color-text-muted);
  font-size: 0.9375rem;
}

.lines {
  border: 1px solid var(--color-border);
  border-radius: var(--card-radius);
  background: var(--color-surface);
}

.line {
  display: flex;
  align-items: center;
  gap: var(--space-2);
  padding: var(--space-3) var(--space-4);
}

.line + .line {
  border-top: 1px solid var(--color-border);
}

.line__text {
  flex: 1;
  min-width: 0;
  overflow-wrap: anywhere;
}

.line__answer {
  display: flex;
  align-items: center;
  gap: var(--space-1);
  font-weight: 600;
}

.line__remove {
  display: grid;
  flex: none;
  place-items: center;
  width: var(--tap-min);
  height: var(--tap-min);
  margin-right: -10px;
  border: none;
  background: none;
  color: var(--status-refused-fg);
}
</style>
