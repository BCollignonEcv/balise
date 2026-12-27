<script setup lang="ts">
import { Check, X } from '@lucide/vue'
import type { AnswerItem } from '~/types/database'

/** Deux photos ressemblantes côte à côte : laquelle garder ? */
defineProps<{
  pair: [AnswerItem, AnswerItem]
  urls: Record<string, string>
  number?: number
}>()

const emit = defineEmits<{ keep: [item: AnswerItem]; both: []; close: [] }>()

const NOW = { pending: '', validated: 'Déjà validée', refused: 'Refusée' }

const dialog = ref<HTMLDialogElement | null>(null)
onMounted(() => dialog.value?.showModal())
</script>

<template>
  <dialog ref="dialog" class="compare" aria-label="Comparer deux photos" @close="emit('close')">
    <header class="compare__head">
      <h2 class="compare__title">Quelle photo garder&nbsp;?</h2>
      <span v-if="number" class="compare__number">Doublon {{ number }}</span>
      <button type="button" class="compare__close" title="Fermer" aria-label="Fermer" @click="dialog?.close()"><X :size="20" aria-hidden="true" /></button>
    </header>
    <div class="compare__pair">
      <div v-for="(item, i) in pair" :key="item.id" class="compare__one">
        <div class="compare__frame"><img v-if="urls[item.media!.path]" :src="urls[item.media!.path]" :alt="`Photo ${i + 1}`"></div>
        <button type="button" class="compare__keep" @click="emit('keep', item)">
          <Check :size="20" :stroke-width="2.5" aria-hidden="true" /> Garder celle-ci
        </button>
        <p class="compare__now">{{ NOW[item.status] }}</p>
      </div>
    </div>
    <button type="button" class="compare__both" @click="emit('both')">Garder les deux, ce n’est pas un doublon</button>
  </dialog>
</template>

<style scoped>
.compare {
  display: flex;
  flex-direction: column;
  gap: 18px;
  width: 100%;
  max-width: none;
  height: 100dvh;
  max-height: none;
  margin: 0;
  padding: 28px max(24px, 8vw) calc(24px + env(safe-area-inset-bottom, 0px));
  border: none;
  background: #1C1B19;
  color: #FFFFFF;
  font-family: var(--font-body);
}

.compare__head {
  display: flex;
  align-items: center;
  gap: 18px;
}

.compare__title {
  font-family: var(--font-heading);
  font-size: clamp(1.5rem, 4vw, 2rem);
  font-weight: 500;
}

.compare__number {
  color: #D3CFC6;
  font-size: 1.125rem;
}

.compare__close {
  display: grid;
  flex: none;
  place-items: center;
  width: 48px;
  height: 48px;
  margin-left: auto;
  border: none;
  border-radius: 50%;
  background: #35322D;
  color: #FFFFFF;
}

.compare__pair {
  display: grid;
  flex: 1;
  grid-template: minmax(0, 1fr) / 1fr 1fr;
  gap: 24px;
  min-height: 0;
}

.compare__one {
  display: flex;
  flex-direction: column;
  gap: 12px;
  min-width: 0;
  min-height: 0;
}

.compare__frame {
  position: relative;
  flex: 1;
  min-height: 0;
}

.compare__frame img {
  position: absolute;
  inset: 0;
  max-width: 100%;
  max-height: 100%;
  margin: auto;
  border-radius: 16px;
}

.compare__keep,
.compare__both {
  display: flex;
  flex: none;
  align-items: center;
  justify-content: center;
  gap: 10px;
  min-height: 58px;
  border: none;
  border-radius: 18px;
  background: #FFFFFF;
  color: #1C1B19;
  font-weight: 600;
}

.compare__both {
  align-self: center;
  min-height: 54px;
  padding: 0 26px;
  background: #35322D;
  color: #FFFFFF;
}

.compare__both:hover,
.compare__close:hover {
  background: #45413A;
}

.compare__keep:hover {
  background: #EFECE6;
}

.compare__now {
  min-height: 1.4em;
  color: #D3CFC6;
  text-align: center;
}

.compare button:focus-visible {
  outline: 3px solid var(--admin-todo);
  outline-offset: 2px;
}

@media (max-width: 640px) {
  .compare {
    padding: 14px 14px calc(14px + env(safe-area-inset-bottom, 0px));
  }

  .compare__pair {
    gap: 10px;
  }

  .compare__keep {
    gap: 6px;
    font-size: 0.9375rem;
  }

  .compare__both {
    padding: 0 16px;
  }
}
</style>
