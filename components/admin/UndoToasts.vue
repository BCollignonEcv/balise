<script setup lang="ts">
import { Undo2 } from '@lucide/vue'
import type { PendingRemoval } from '~/composables/useMissionReview'

/** Suppressions encore annulables. Le délai est suspendu tant que la souris ou le focus est dessus. */
defineProps<{ removals: PendingRemoval[] }>()
const emit = defineEmits<{ undo: [id: string]; hold: [id: string]; release: [id: string] }>()
</script>

<template>
  <div class="toasts" role="status">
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
      <span>{{ r.label }}</span>
      <button type="button" class="toast__undo" @click="emit('undo', r.id)">
        <Undo2 :size="18" aria-hidden="true" /> Annuler
      </button>
      <span class="toast__time" aria-hidden="true" :style="{ animationDuration: `${UNDO_DELAY_MS}ms` }" />
    </div>
  </div>
</template>

<style scoped>
.toasts {
  position: fixed;
  right: 16px;
  bottom: 24px;
  left: 16px;
  z-index: 70;
  display: grid;
  justify-items: center;
  gap: 8px;
  pointer-events: none;
}

.toast {
  position: relative;
  display: flex;
  align-items: center;
  gap: 18px;
  max-width: 100%;
  padding: 8px 8px 8px 18px;
  overflow: hidden;
  border: 1px solid #77736A;
  border-radius: var(--radius-lg);
  background: #1C1B19;
  box-shadow: 0 12px 34px rgba(0, 0, 0, .35);
  color: #FFFFFF;
  font-family: var(--font-body);
  pointer-events: auto;
}

.toast__undo {
  display: inline-flex;
  flex: none;
  align-items: center;
  gap: 8px;
  min-height: var(--tap-min);
  padding: 0 16px;
  border: none;
  border-radius: var(--radius-md);
  background: #FFFFFF;
  color: #1C1B19;
  font-weight: 700;
}

.toast__time {
  position: absolute;
  bottom: 0;
  left: 0;
  width: 100%;
  height: 3px;
  background: #FFFFFF;
  transform-origin: left;
  animation: remaining linear forwards;
}

/* Le délai repart de zéro quand la souris s'en va */
.is-held .toast__time {
  animation: none;
}

@keyframes remaining {
  to { transform: scaleX(0); }
}

/* Au-dessus de la barre de navigation du téléphone */
@media (max-width: 899px) {
  .toasts {
    bottom: calc(76px + env(safe-area-inset-bottom, 0px));
  }
}
</style>
