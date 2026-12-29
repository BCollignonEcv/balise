<script setup lang="ts">
import { Check, ChevronLeft, Clock, X } from '@lucide/vue'
import type { AnswerItem, Mission } from '~/types/database'
import type { QueuedFile } from '~/composables/useAnswerQueue'

/** Une photo ou une vidéo en grand, avec son état dessous : envoyée, en route ou écartée. */
const props = defineProps<{
  open: boolean
  mission: Mission
  item: AnswerItem | null
  queued: QueuedFile | null
  url: string | null
  accept: string
  multiple: boolean
  /** Il reste de la place pour en envoyer une autre. */
  canSend: boolean
  /** Tant qu'elle n'est pas corrigée et que la mission est ouverte. */
  removable: boolean
  removing: boolean
  error: string | null
}>()

const emit = defineEmits<{ close: []; pick: [files: File[]]; retry: []; drop: []; remove: [] }>()

const kind = computed(() => props.item?.kind ?? props.queued?.kind ?? 'photo')
const isVideo = computed(() => kind.value === 'video')
const noun = computed(() => (isVideo.value ? 'vidéo' : 'photo'))
const Noun = computed(() => (isVideo.value ? 'Vidéo' : 'Photo'))

const sending = computed(() => !!props.queued && props.queued.status !== 'problem')
const percent = computed(() => {
  const q = props.queued
  return q?.totalBytes ? Math.round((q.sentBytes / q.totalBytes) * 100) : 0
})

const view = computed(() => {
  if (props.queued?.status === 'problem') return { tone: 'no', icon: X, title: props.queued.title, text: props.queued.text }
  const i = props.item
  if (!i) return null
  if (i.status === 'refused') {
    const reason = refusalExplanation(i)
    const label = i.refusal_reason ? `, ${refusalLabel(i).toLowerCase()}` : ''
    const why = reason ? `${reason.charAt(0).toUpperCase()}${reason.slice(1)}. ` : ''
    return { tone: 'no', icon: X, title: `${Noun.value} refusée${label}`, text: `${why}Elle ne compte pas dans tes envois.` }
  }
  if (i.status === 'validated') {
    const pts = props.mission.base_points * Math.max(1, i.weight)
    return {
      tone: 'ok', icon: Check,
      title: i.weight > 1 ? `${Noun.value} comptée ${i.weight} fois` : `${Noun.value} validée`,
      text: props.mission.max_validations > 1 && i.weight && props.mission.answer_rule !== 'all' ? `Elle rapporte ${pts} pts à ton équipe.` : 'Bien joué !',
    }
  }
  return {
    tone: 'wait', icon: Clock, title: 'En attente de correction',
    text: props.removable ? 'Tu peux la supprimer tant qu’elle n’est pas corrigée.' : 'L’organisateur va la vérifier.',
  }
})

const canRetry = computed(() => props.queued?.status === 'problem' && props.queued.retry)
const canReplace = computed(() => props.canSend && !canRetry.value && (props.queued?.status === 'problem' || props.item?.status === 'refused'))
</script>

<template>
  <PlayerDialog :open="open" :label="Noun" variant="full" @close="emit('close')">
    <div class="media">
      <button type="button" class="pill press media__back" @click="emit('close')">
        <ChevronLeft :size="20" :stroke-width="2.2" aria-hidden="true" /> <span>{{ mission.title }}</span>
      </button>
      <div class="media__frame">
        <template v-if="url">
          <video v-if="isVideo" :key="url" :src="`${url}#t=0.1`" controls playsinline preload="metadata" />
          <img v-else :src="url" :alt="`${Noun} envoyée par l’équipe`">
        </template>
      </div>

      <div class="media__sheet">
        <template v-if="sending">
          <h2 class="media__title">Envoi de la {{ noun }}</h2>
          <p class="media__text">Garde cette page ouverte jusqu’à la fin.</p>
          <div class="gauge" role="progressbar" :aria-valuenow="percent" aria-valuemin="0" aria-valuemax="100" aria-label="Envoi">
            <span class="gauge__done" :class="{ 'is-unknown': !isVideo }" :style="{ width: isVideo ? `${percent}%` : '40%' }" />
          </div>
          <p v-if="isVideo" class="media__progress">
            <strong>{{ percent }} %</strong>
            <span class="muted">{{ formatBytes(queued!.sentBytes) }} sur {{ formatBytes(queued!.totalBytes) }}</span>
          </p>
        </template>
        <div v-else-if="view" class="media__state" role="status">
          <span class="dot pop" :class="{ 'dot--no': view.tone === 'no', 'dot--wait': view.tone === 'wait' }">
            <component :is="view.icon" :size="20" :stroke-width="2.4" aria-hidden="true" />
          </span>
          <div>
            <h2 class="media__title">{{ view.title }}</h2>
            <p class="media__text">{{ view.text }}</p>
            <p v-if="item?.admin_comment" class="media__text"><strong>Organisateur :</strong> « {{ item.admin_comment }} »</p>
            <p v-if="item?.team_comment" class="media__text muted">« {{ item.team_comment }} »</p>
            <p v-if="item" class="media__by muted">
              Envoyée à {{ formatTime(item.created_at).replace(':', 'h') }}<template v-if="item.participant"> par {{ item.participant.name }}</template>
            </p>
          </div>
        </div>
        <p v-if="error" class="form-error" role="alert">{{ error }}</p>

        <div class="media__actions">
          <AppButton v-if="canRetry" size="lg" block @click="emit('retry')">Réessayer</AppButton>
          <PlayerFilePicker v-if="canReplace" :accept="accept" :multiple="multiple" class="media__pick" @pick="emit('pick', $event)">
            Choisir une autre {{ noun }}
          </PlayerFilePicker>
          <AppButton v-if="queued" variant="danger" block @click="emit('drop')">
            {{ sending ? 'Annuler l’envoi' : `Retirer la ${noun}` }}
          </AppButton>
          <AppButton v-else-if="removable && item?.status === 'pending'" variant="danger" block :loading="removing" @click="emit('remove')">
            Supprimer la {{ noun }}
          </AppButton>
        </div>
      </div>
    </div>
  </PlayerDialog>
</template>

<style scoped>
.media {
  display: flex;
  flex: 1;
  flex-direction: column;
  min-height: 100%;
}

.media__back {
  position: absolute;
  top: calc(16px + env(safe-area-inset-top, 0px));
  left: 16px;
  z-index: 2;
}

.media__frame {
  display: grid;
  flex: none;
  place-items: center;
  height: min(56dvh, 520px);
  background: #1C1B19;
}

.media__frame img,
.media__frame video {
  width: 100%;
  height: 100%;
  min-height: 0;
  object-fit: contain;
}

.media__sheet {
  position: relative;
  display: flex;
  flex: 1;
  flex-direction: column;
  gap: 14px;
  margin-top: -26px;
  padding: 26px 20px calc(22px + env(safe-area-inset-bottom, 0px));
  border-radius: 26px 26px 0 0;
  background: var(--color-bg);
}

.media__state {
  display: flex;
  align-items: flex-start;
  gap: 14px;
}

.media__title {
  padding-top: 3px;
  font-size: 1.8125rem;
  line-height: 1.1;
}

.media__text {
  margin-top: 8px;
  font-size: 1.0625rem;
}

.media__by {
  margin-top: 10px;
  font-size: 0.9375rem;
}

.media__sheet > .media__text {
  margin-top: -6px;
}

.media__progress {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
}

.media__progress strong {
  font-size: 1.1875rem;
}

.is-unknown {
  animation: slide 1.2s ease-in-out infinite;
}

@keyframes slide {
  from { transform: translateX(-100%); }
  to { transform: translateX(250%); }
}

.media__actions {
  display: flex;
  flex-direction: column;
  gap: 10px;
  margin-top: auto;
  padding-top: 8px;
}

.media__pick {
  flex: none;
}
</style>
