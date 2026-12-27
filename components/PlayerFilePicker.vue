<script setup lang="ts">
/**
 * Bouton d'ajout de fichiers. Le vrai champ fichier, transparent, recouvre tout le bouton :
 * l'appui l'atteint directement. L'ouvrir par du code (input.click()) ne donne rien sur
 * certains iPhone.
 */
const props = withDefaults(defineProps<{
  accept: string
  variant?: 'tile' | 'outline'
  multiple?: boolean
  /** Ouvre directement l'appareil photo. */
  camera?: boolean
  disabled?: boolean
}>(), { variant: 'tile' })

const emit = defineEmits<{
  open: []
  pick: [files: File[]]
  /** Sélecteur refermé sans fichier. */
  cancel: []
  /** Appui resté sans suite : rien ne s'est ouvert, ou rien n'est revenu (pour l'instant). */
  noresponse: []
}>()

let waiting = false

function onClick(event: MouseEvent) {
  // Permet de choisir deux fois de suite le même fichier.
  ;(event.target as HTMLInputElement).value = ''
  waiting = true
  emit('open')
}

function onChange(event: Event) {
  waiting = false
  const files = [...((event.target as HTMLInputElement).files ?? [])]
  if (files.length) emit('pick', files)
  else emit('cancel')
}

function onCancel() {
  waiting = false
  emit('cancel')
}

/**
 * Le sélecteur recouvre la page : si la page reçoit un appui alors qu'on attend encore des
 * fichiers, c'est qu'il ne s'est pas ouvert, ou qu'il s'est refermé sans prévenir.
 */
function onPageTouched() {
  if (!waiting) return
  waiting = false
  emit('noresponse')
}

onMounted(() => document.addEventListener('pointerdown', onPageTouched, true))
onBeforeUnmount(() => document.removeEventListener('pointerdown', onPageTouched, true))
</script>

<template>
  <label class="picker" :class="[`picker--${props.variant}`, { 'is-disabled': disabled }]">
    <slot />
    <input
      class="picker__input"
      type="file"
      :accept="accept"
      :multiple="multiple"
      :capture="camera ? 'environment' : undefined"
      :disabled="disabled"
      @click="onClick"
      @change="onChange"
      @cancel="onCancel"
    >
  </label>
</template>

<style scoped>
.picker {
  position: relative;
  display: flex;
  align-items: center;
  justify-content: center;
  gap: var(--space-2);
  overflow: hidden;
  cursor: pointer;
}

.picker--tile {
  flex-direction: column;
  min-height: 120px;
  padding: var(--space-4);
  border: 2px dashed var(--color-primary);
  border-radius: var(--card-radius);
  background: var(--color-primary-soft);
  color: var(--color-primary);
  font-size: 1.0625rem;
  font-weight: 700;
  text-align: center;
}

.picker--outline {
  min-height: var(--tap-min);
  padding: 0 var(--space-5);
  border: 1px solid var(--color-border);
  border-radius: var(--radius-md);
  background: var(--color-surface);
  color: var(--color-text);
  font-weight: 600;
}

.picker:focus-within {
  outline: 2px solid var(--color-secondary);
  outline-offset: 2px;
}

.picker.is-disabled {
  opacity: 0.6;
  cursor: not-allowed;
}

.picker__input {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  margin: 0;
  opacity: 0;
  cursor: inherit;
}

.picker__input::file-selector-button {
  cursor: inherit;
}
</style>
