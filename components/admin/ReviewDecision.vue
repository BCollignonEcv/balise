<script setup lang="ts">
import { Check, X } from '@lucide/vue'
import type { AnswerItem } from '~/types/database'

/** Boutons d'un envoi : Refuser et Valider, ou son état avec l'action inverse. */
const props = defineProps<{
  item: AnswerItem
  /** Signalé comme doublon possible. */
  duplicate?: boolean
  /** Sélection en cours : l'état seul, sans bouton. */
  readonly?: boolean
}>()

const emit = defineEmits<{ accept: []; refuse: [] }>()

const refuseLabel = computed(() => {
  if (props.item.status === 'validated') return 'Refuser finalement'
  return props.duplicate ? 'Refuser, c’est un doublon' : 'Refuser'
})
</script>

<template>
  <div class="decision">
    <template v-if="!readonly">
      <button v-if="item.status !== 'refused'" type="button" class="choice choice--round choice--no" :title="refuseLabel" :aria-label="refuseLabel" @click="emit('refuse')">
        <X :size="19" :stroke-width="2.5" aria-hidden="true" />
      </button>
      <button v-else type="button" class="choice choice--round choice--back" title="Valider finalement" aria-label="Valider finalement" @click="emit('accept')">
        <Check :size="19" :stroke-width="2.5" aria-hidden="true" />
      </button>
      <button v-if="item.status === 'pending'" type="button" class="choice choice--yes" @click="emit('accept')">
        <span class="choice__word">Valider</span>
        <span class="choice__icon"><Check :size="19" :stroke-width="2.5" aria-hidden="true" /></span>
      </button>
    </template>
    <span v-if="item.status !== 'pending'" class="choice choice--yes choice--state" :class="[`is-${item.status}`, { 'is-bare': item.status === 'validated' }]">
      <span class="choice__word">{{ item.status === 'validated' ? 'Validée' : refusalLabel(item) }}</span>
      <span v-if="item.status === 'validated' && item.weight > 1" class="choice__times">×{{ item.weight }}</span>
      <span class="choice__icon">
        <Check v-if="item.status === 'validated'" :size="19" :stroke-width="2.75" aria-hidden="true" />
        <X v-else :size="19" :stroke-width="2.75" aria-hidden="true" />
      </span>
    </span>
  </div>
</template>

<style scoped>
.decision {
  display: flex;
  gap: 8px;
}

.choice {
  display: flex;
  flex: none;
  align-items: center;
  height: 48px;
  border: none;
  border-radius: 15px;
  box-shadow: 0 6px 16px -6px rgba(0, 0, 0, .6);
  font-weight: 600;
  white-space: nowrap;
  transition: background 0.2s, color 0.2s;
}

.choice :deep(svg) {
  transition: scale 0.25s cubic-bezier(.2, .8, .2, 1);
}

button.choice:hover :deep(svg) {
  scale: 1.2;
}

.choice--round {
  justify-content: center;
  width: 48px;
  padding: 0;
  background: #FBFAF8;
  color: #A3271B;
}

.choice--back {
  color: #177A42;
}

.choice--yes {
  gap: 12px;
  padding: 0 5px 0 18px;
  background: #1C1B19;
  color: #FFFFFF;
}

.choice__times {
  margin: 0 2px 0 -6px;
}

.choice__icon {
  display: grid;
  flex: none;
  place-items: center;
  width: 38px;
  height: 38px;
  border-radius: 11px;
  background: #FBFAF8;
  color: #1C1B19;
  transition: background 0.2s, color 0.2s;
}

/* Le bouton qui glisse passe derrière l'état */
.choice--state {
  position: relative;
  z-index: 1;
}

.is-validated .choice__icon {
  background: #177A42;
  color: #FFFFFF;
}

.is-refused .choice__icon {
  background: #C0301C;
  color: #FFFFFF;
}

/* Validée : la coche suffit, le mot reste lu par les lecteurs d'écran */
.is-bare {
  gap: 0;
  padding: 0 5px;
}

.is-bare .choice__times {
  margin: 0 9px 0 8px;
}

.is-bare .choice__word {
  position: absolute;
  width: 1px;
  height: 1px;
  overflow: hidden;
  clip-path: inset(50%);
}

.is-bare .choice__icon {
  animation: pop .36s var(--glide);
}

@keyframes pop {
  0% { opacity: 0; transform: scale(.5); }
  60% { opacity: 1; transform: scale(1.12); }
}

/* Au survol, la couleur annonce la décision */
.choice--no:hover {
  background: #C0301C;
  color: #FFFFFF;
}

.choice--back:hover,
button.choice--yes:hover .choice__icon {
  background: #177A42;
  color: #FFFFFF;
}

.choice:focus-visible {
  outline: 3px solid var(--admin-todo);
  outline-offset: 2px;
}

/* Petite vignette : le carré coloré seul, le mot reste lu par les lecteurs d'écran */
@container vignette (max-width: 200px) {
  .choice__times {
    margin: 0 8px 0 6px;
  }

  .choice--yes {
    height: 44px;
    padding: 0 5px;
    gap: 0;
  }

  .choice--round {
    width: 44px;
    height: 44px;
  }

  .choice__icon {
    width: 34px;
    height: 34px;
  }

  .choice__word {
    position: absolute;
    width: 1px;
    height: 1px;
    overflow: hidden;
    clip-path: inset(50%);
  }
}
</style>
