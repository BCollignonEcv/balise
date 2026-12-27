<script setup lang="ts">
import { Check, Trash2, X } from '@lucide/vue'
import type { RefusalReason } from '~/types/database'

/** Barre du bas : ce qu'on fait des photos sélectionnées, ou la raison du dernier refus. */
const props = defineProps<{
  /** Photos sélectionnées. */
  count: number
  /** Présélection de celles qui restent, après une validation. */
  rest?: boolean
  /** Photos qui viennent d'être refusées sans raison. */
  refused: number
}>()

const emit = defineEmits<{
  clear: []
  remove: []
  refuse: []
  accept: []
  reason: [reason: RefusalReason | null]
}>()

/* ---- Raison : disparaît seule après quelques secondes, ou dès qu'on clique ailleurs ---- */
const REASON_DELAY_MS = 6000
const reasons = ref<HTMLElement | null>(null)
let timer: ReturnType<typeof setTimeout> | undefined

const hold = () => clearTimeout(timer)
function release() {
  clearTimeout(timer)
  if (props.refused) timer = setTimeout(() => emit('reason', null), REASON_DELAY_MS)
}
function onPointerDown(event: PointerEvent) {
  if (reasons.value && !reasons.value.contains(event.target as Node)) emit('reason', null)
}
onMounted(() => {
  release()
  window.addEventListener('pointerdown', onPointerDown)
})
onBeforeUnmount(() => {
  clearTimeout(timer)
  window.removeEventListener('pointerdown', onPointerDown)
})

const label = computed(() => {
  const s = props.count > 1 ? 's' : ''
  return `${props.count} photo${s}${props.rest ? ` restante${s}` : ''}`
})
</script>

<template>
  <div v-if="count" class="dock" role="toolbar" aria-label="Photos sélectionnées">
    <button type="button" class="dock__btn dock__btn--icon" title="Tout désélectionner" aria-label="Tout désélectionner" @click="emit('clear')">
      <X :size="19" aria-hidden="true" />
    </button>
    <span class="dock__text" role="status">{{ label }}</span>
      <button type="button" class="dock__btn dock__btn--delete" @click="emit('remove')">
        <Trash2 :size="19" aria-hidden="true" /> <span>Supprimer</span>
      </button>
      <button type="button" class="dock__btn" :class="{ 'dock__btn--main dock__btn--no': rest }" @click="emit('refuse')">
        <X :size="19" :stroke-width="2.5" aria-hidden="true" /> Refuser
      </button>
      <button type="button" class="dock__btn" :class="{ 'dock__btn--main': !rest }" @click="emit('accept')">
        <Check :size="19" :stroke-width="2.5" aria-hidden="true" /> Valider
      </button>
  </div>

  <div
    v-else-if="refused"
    ref="reasons"
    class="dock dock--reasons"
    role="group"
    aria-label="Raison du refus"
    @pointerenter="$event.pointerType === 'mouse' && hold()"
    @pointerleave="release"
    @focusin="hold"
    @focusout="release"
  >
    <span class="dock__text" role="status">
      <strong>{{ refused > 1 ? `${refused} photos refusées.` : 'Photo refusée.' }}</strong> Une raison à donner&nbsp;?
    </span>
    <span class="dock__reasons">
      <button v-for="(r, i) in QUICK_REASONS" :key="r.value" type="button" class="dock__chip" :title="`Touche ${i + 1}`" @click="emit('reason', r.value)">{{ r.label }}</button>
      <button type="button" class="dock__chip dock__chip--none" @click="emit('reason', null)">Non</button>
    </span>
  </div>
</template>

<style scoped>
.dock {
  display: flex;
  align-items: center;
  gap: 4px;
  width: fit-content;
  max-width: 100%;
  margin: 0 auto;
  padding: 8px;
  border-radius: 24px;
  background: #1C1B19;
  box-shadow: 0 24px 48px -12px rgba(28, 27, 25, .6);
  color: #FFFFFF;
  animation: dock-up 0.3s cubic-bezier(.2, .8, .2, 1);
}

@keyframes dock-up {
  from {
    transform: translateY(120%);
  }
}

.dock__text {
  padding: 0 14px 0 4px;
  font-weight: 600;
}

.dock__btn {
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 9px;
  height: 52px;
  padding: 0 20px;
  border: none;
  border-radius: 16px;
  background: transparent;
  color: #FFFFFF;
  font-weight: 600;
  white-space: nowrap;
  transition: background 0.15s;
}

.dock__btn:hover {
  background: #45413A;
}

.dock__btn--icon {
  width: 52px;
  padding: 0;
}

.dock__btn--delete {
  color: #FF9A8A;
}

.dock .dock__btn--main {
  background: #FFFFFF;
  color: #1C1B19;
}

.dock .dock__btn--no {
  color: #8C1D12;
}

.dock--reasons {
  flex-wrap: wrap;
  gap: 8px;
  padding: 12px 12px 12px 22px;
}

.dock--reasons .dock__text {
  font-weight: 400;
}

.dock__text strong {
  font-weight: 600;
}

.dock__reasons {
  display: flex;
  flex-wrap: wrap;
  gap: 8px;
}

.dock__chip {
  height: 44px;
  padding: 0 16px;
  border: none;
  border-radius: 14px;
  background: #35322D;
  color: #FFFFFF;
  font-size: 0.9375rem;
  font-weight: 600;
}

.dock__chip--none {
  background: transparent;
}

.dock__chip:hover {
  background: #45413A;
}

.dock__btn:focus-visible,
.dock__chip:focus-visible {
  outline: 3px solid var(--admin-todo);
  outline-offset: 2px;
}

@media (max-width: 640px) {
  .dock {
    gap: 2px;
    padding: 7px;
  }

  .dock__btn {
    gap: 6px;
    padding: 0 11px;
  }

  .dock__btn--icon,
  .dock__btn--delete {
    width: 44px;
    padding: 0;
  }

  .dock__btn--delete span {
    position: absolute;
    width: 1px;
    height: 1px;
    overflow: hidden;
    clip-path: inset(50%);
  }

  .dock__text {
    padding: 0 2px;
    font-size: 0.875rem;
    line-height: 1.2;
  }

  .dock--reasons {
    padding: 12px;
  }

  .dock__chip {
    padding: 0 12px;
  }
}

@media (prefers-reduced-motion: reduce) {
  .dock {
    animation: none;
  }
}
</style>
