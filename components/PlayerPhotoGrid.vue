<script setup lang="ts">
import { Check, Clock, Play, TriangleAlert } from '@lucide/vue'
import type { AnswerItem } from '~/types/database'
import type { QueuedFile } from '~/composables/useAnswerQueue'

/** Photos et vidéos de l'équipe pour une mission, puis celles qui partent de ce téléphone. */
const props = defineProps<{
  items: AnswerItem[]
  queued: QueuedFile[]
  urls: Record<string, string>
}>()

const emit = defineEmits<{ open: [id: string] }>()

const STATUS = { pending: 'en attente', validated: 'validée', refused: 'refusée' }

function label(item: AnswerItem, index: number) {
  const times = item.status === 'validated' && item.weight > 1 ? `, comptée ${item.weight} fois` : ''
  const reason = item.status === 'refused' ? `, ${refusalLabel(item).toLowerCase()}` : ''
  return `${item.kind === 'video' ? 'Vidéo' : 'Photo'} ${index + 1}, ${STATUS[item.status]}${times}${reason === ', refusée' ? '' : reason}`
}

function queuedLabel(f: QueuedFile) {
  const kind = f.kind === 'video' ? 'Vidéo' : 'Photo'
  return f.status === 'problem' ? `${kind} : ${f.title}` : `${kind} en cours d’envoi`
}

const percent = (f: QueuedFile) => (f.kind === 'video' && f.totalBytes && f.sentBytes ? `${Math.round((f.sentBytes / f.totalBytes) * 100)} %` : null)
</script>

<template>
  <ul class="grid">
    <li v-for="(i, index) in props.items" :key="i.id">
      <button type="button" class="tile press pop" :class="`tile--${i.status}`" :aria-label="label(i, index)" @click="emit('open', i.id)">
        <template v-if="urls[i.media!.path]">
          <img v-if="i.kind === 'photo'" :src="urls[i.media!.path]" alt="" loading="lazy">
          <template v-else>
            <video :src="`${urls[i.media!.path]}#t=0.1`" muted playsinline preload="metadata" />
            <span class="tile__play"><Play :size="18" fill="currentColor" aria-hidden="true" /></span>
          </template>
        </template>
        <span v-if="i.status === 'refused'" class="tile__refused">{{ refusalLabel(i) }}</span>
        <span v-else class="tile__status">
          <template v-if="i.status === 'pending'"><Clock :size="16" :stroke-width="2.2" aria-hidden="true" /></template>
          <template v-else-if="i.weight > 1">×{{ i.weight }}</template>
          <Check v-else :size="16" :stroke-width="2.6" aria-hidden="true" />
        </span>
      </button>
    </li>
    <li v-for="f in queued" :key="f.id">
      <button type="button" class="tile tile--queued press pop" :class="{ 'tile--problem': f.status === 'problem' }" :aria-label="queuedLabel(f)" @click="emit('open', f.id)">
        <img v-if="f.kind === 'photo'" :src="f.previewUrl" alt="">
        <video v-else :src="`${f.previewUrl}#t=0.1`" muted playsinline preload="metadata" />
        <span v-if="f.status === 'problem'" class="tile__refused"><TriangleAlert :size="13" aria-hidden="true" /> Non envoyée</span>
        <span v-else class="tile__sending">{{ percent(f) }}<span v-if="!percent(f)" class="spinner" /></span>
      </button>
    </li>
  </ul>
</template>

<style scoped>
.grid {
  display: grid;
  grid-template-columns: repeat(3, 1fr);
  gap: 10px;
  margin: 0;
  padding: 0;
  list-style: none;
}

.tile {
  position: relative;
  display: block;
  width: 100%;
  aspect-ratio: 1;
  padding: 0;
  overflow: hidden;
  border: 0;
  background: #1C1B19;
  box-shadow: 0 1px 3px rgba(40, 36, 30, .22);
}

.tile img,
.tile video {
  display: block;
  width: 100%;
  height: 100%;
  object-fit: cover;
  pointer-events: none;
}

.tile--refused img,
.tile--refused video,
.tile--queued img,
.tile--queued video {
  opacity: .5;
}

.tile__status {
  position: absolute;
  right: 6px;
  bottom: 6px;
  display: grid;
  place-items: center;
  min-width: 28px;
  height: 28px;
  padding: 0 5px;
  border-radius: 14px;
  background: var(--status-pending-bg);
  color: var(--status-pending-fg);
  font-size: 0.875rem;
  font-weight: 700;
}

.tile--validated .tile__status {
  background: var(--status-validated-fg);
  color: var(--status-validated-bg);
}

.tile__refused {
  position: absolute;
  right: 0;
  bottom: 0;
  left: 0;
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 4px;
  padding: 5px 4px;
  background: var(--status-refused-fg);
  color: #FFFFFF;
  font-size: 0.8125rem;
  font-weight: 600;
}

.tile__play {
  position: absolute;
  top: 50%;
  left: 50%;
  display: grid;
  place-items: center;
  width: 40px;
  height: 40px;
  border-radius: 50%;
  background: rgba(28, 27, 25, .75);
  color: #FFFFFF;
  transform: translate(-50%, -50%);
}

.tile__sending {
  position: absolute;
  inset: 0;
  display: grid;
  place-items: center;
  color: #FFFFFF;
  font-weight: 700;
}

.spinner {
  width: 30px;
  height: 30px;
  border: 3px solid rgba(255, 255, 255, .4);
  border-top-color: #FFFFFF;
  border-radius: 50%;
  animation: turn .9s linear infinite;
}

@keyframes turn {
  to { transform: rotate(1turn); }
}
</style>
