<script setup lang="ts">
import { X } from '@lucide/vue'

/**
 * Couche des joueurs : feuille qui monte du bas (« sheet »), ou vue plein écran (« full »).
 * <dialog> natif : il garde le focus, se ferme avec Échap ou le geste retour, et passe devant
 * tout le reste. La feuille suit visualViewport pour rester au-dessus du clavier (iPhone).
 */
const props = withDefaults(defineProps<{
  open: boolean
  label: string
  variant?: 'sheet' | 'full'
  hint?: string
}>(), { variant: 'sheet' })

const emit = defineEmits<{ close: [] }>()

const el = ref<HTMLDialogElement | null>(null)
const area = ref<Record<string, string>>({})

function fit() {
  const view = window.visualViewport
  // Page agrandie avec deux doigts : on ne rétrécit pas la feuille.
  if (!view || view.scale > 1.01) return
  area.value = { '--view-top': `${Math.round(view.offsetTop)}px`, '--view-height': `${Math.round(view.height)}px` }
}

watch(el, (dialog) => {
  if (!dialog) return
  fit()
  if (!dialog.open) dialog.showModal()
}, { flush: 'post' })

onMounted(() => {
  window.visualViewport?.addEventListener('resize', fit)
  window.visualViewport?.addEventListener('scroll', fit)
})
onBeforeUnmount(() => {
  // Page quittée feuille ouverte : la fermer rend l'écran suivant utilisable.
  el.value?.close()
  window.visualViewport?.removeEventListener('resize', fit)
  window.visualViewport?.removeEventListener('scroll', fit)
})
</script>

<template>
  <Transition name="layer">
    <dialog
      v-if="props.open"
      ref="el"
      class="layer"
      :class="`layer--${variant}`"
      :style="area"
      :aria-label="label"
      @cancel.prevent="emit('close')"
      @click.self="emit('close')"
    >
      <section class="layer__body">
        <header v-if="variant === 'sheet'" class="layer__head">
          <div>
            <h2 class="layer__title">{{ label }}</h2>
            <p v-if="hint" class="layer__hint">{{ hint }}</p>
          </div>
          <button type="button" class="layer__close press" aria-label="Fermer" @click="emit('close')">
            <X :size="20" :stroke-width="2.2" aria-hidden="true" />
          </button>
        </header>
        <slot />
      </section>
    </dialog>
  </Transition>
</template>

<style scoped>
.layer {
  position: fixed;
  top: var(--view-top, 0);
  bottom: auto;
  display: flex;
  flex-direction: column;
  justify-content: flex-end;
  width: 100%;
  max-width: none;
  height: var(--view-height, 100dvh);
  max-height: none;
  margin: 0;
  padding: 0;
  overflow: hidden;
  border: 0;
  background: none;
  color: var(--color-text);
}

.layer::backdrop {
  background: rgba(28, 27, 25, .55);
  animation: veil .2s;
}

.layer__body {
  display: flex;
  flex-direction: column;
  gap: 16px;
  width: 100%;
  max-width: 600px;
  margin: 0 auto;
  background: var(--color-bg);
}

.layer--sheet .layer__body {
  max-height: calc(100% - 12px);
  padding: 20px 20px calc(26px + env(safe-area-inset-bottom, 0px));
  overflow-y: auto;
  overscroll-behavior: contain;
  border-radius: 28px 28px 0 0;
  box-shadow: 0 -12px 30px -10px rgba(28, 27, 25, .45);
  animation: rise .28s cubic-bezier(.2, .8, .2, 1);
}

.layer--full .layer__body {
  position: relative;
  height: 100%;
  overflow-y: auto;
  overscroll-behavior: contain;
  animation: veil .2s;
}

.layer__head {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: 12px;
}

.layer__title {
  font-size: 1.75rem;
  line-height: 1.1;
}

.layer__hint {
  margin-top: 6px;
  color: var(--color-text-muted);
}

.layer__close {
  display: grid;
  flex: none;
  place-items: center;
  width: 48px;
  height: 48px;
  padding: 0;
  border: 0;
  border-radius: 50%;
  background: var(--color-surface);
  box-shadow: 0 1px 2px rgba(40, 36, 30, .14), 0 3px 7px -3px rgba(40, 36, 30, .20);
}

/* Fermeture */
.layer-leave-active {
  transition: opacity .18s;
}

.layer-leave-active .layer__body {
  transition: transform .18s ease-in;
}

.layer-leave-to {
  opacity: 0;
}

.layer--sheet.layer-leave-to .layer__body {
  transform: translateY(60%);
}

.layer-leave-active::backdrop {
  background: transparent;
  transition: background .18s;
}

@keyframes rise {
  from { transform: translateY(100%); }
}

@keyframes veil {
  from { opacity: 0; }
}
</style>
