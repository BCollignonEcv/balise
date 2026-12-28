<script setup lang="ts">
import { CircleAlert } from '@lucide/vue'
import type { PendingRemoval } from '~/composables/useMissionReview'

/** Messages en haut de l'écran : suppressions annulables pendant quelques secondes, et avertissement. */
defineProps<{ removals: PendingRemoval[]; notice?: { id: number; text: string } | null }>()
const emit = defineEmits<{ undo: [id: number]; hold: [id: number]; release: [id: number] }>()
</script>

<template>
  <div class="toasts" role="status">
    <p v-if="notice" :key="notice.id" class="toast toast--notice"><CircleAlert :size="20" aria-hidden="true" /> {{ notice.text }}</p>
    <div
      v-for="r in removals"
      :key="r.id"
      class="toast"
      :class="{ 'is-held': r.held }"
      @mouseenter="emit('hold', r.id)"
      @mouseleave="emit('release', r.id)"
      @focusin="emit('hold', r.id)"
      @focusout="emit('release', r.id)"
    >
      <span class="toast__text">{{ r.label }}</span>
      <button type="button" class="toast__undo" @click="emit('undo', r.id)">Annuler</button>
      <span class="toast__time" aria-hidden="true" :style="{ animationDuration: `${UNDO_DELAY_MS}ms` }" />
    </div>
  </div>
</template>

<style scoped>
.toasts {
  position: fixed;
  top: 16px;
  left: 50%;
  z-index: 30;
  display: grid;
  justify-items: center;
  gap: 8px;
  width: max-content;
  max-width: calc(100vw - 28px);
  pointer-events: none;
  transform: translateX(-50%);
}

.toast {
  position: relative;
  display: flex;
  align-items: center;
  gap: 16px;
  max-width: 100%;
  padding: 7px 7px 7px 20px;
  overflow: hidden;
  border-radius: 18px;
  background: #1C1B19;
  box-shadow: 0 0 0 1px rgba(255, 255, 255, .18), 0 18px 40px -12px rgba(28, 27, 25, .6);
  color: #FFFFFF;
  font-weight: 600;
  pointer-events: auto;
  animation: toast-in 0.25s cubic-bezier(.2, .8, .2, 1);
}

@keyframes toast-in {
  from {
    opacity: 0;
    transform: translateY(-16px);
  }
}

.toast--notice {
  gap: 10px;
  padding: 15px 20px 15px 16px;
}

.toast--notice :deep(svg) {
  flex: none;
  color: var(--admin-todo);
}

.toast__undo {
  flex: none;
  height: 44px;
  padding: 0 18px;
  border: none;
  border-radius: 13px;
  background: #FFFFFF;
  color: #1C1B19;
  font-weight: 600;
}

.toast__undo:hover {
  background: #EFECE6;
}

.toast__undo:focus-visible {
  outline: 3px solid var(--admin-todo);
  outline-offset: -5px;
}

/* Temps restant : repart à zéro quand la souris quitte le message */
.toast__time {
  position: absolute;
  bottom: 0;
  left: 0;
  width: 100%;
  height: 3px;
  background: var(--admin-todo);
  transform-origin: left;
  animation: toast-time linear forwards;
}

.is-held .toast__time {
  animation: none;
}

@keyframes toast-time {
  to {
    transform: scaleX(0);
  }
}

/* Téléphone : sous l'en-tête, pour laisser les boutons du haut accessibles */
@media (max-width: 640px) {
  .toasts {
    top: 74px;
  }
}

@media (prefers-reduced-motion: reduce) {
  .toast {
    animation: none;
  }
}
</style>
