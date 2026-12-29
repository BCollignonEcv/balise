<script setup lang="ts">
/**
 * Bouton d'ajout de fichiers. Le vrai champ fichier, transparent, recouvre tout le bouton :
 * l'appui l'atteint directement. L'ouvrir par du code (input.click()) ne donne rien sur
 * certains iPhone.
 */
const props = withDefaults(defineProps<{
  accept: string
  /** Gros bouton noir, bouton clair, carré d'à côté, ou ligne dans une liste. */
  variant?: 'main' | 'light' | 'icon' | 'row'
  multiple?: boolean
  /** Ouvre directement l'appareil photo. */
  camera?: boolean
  disabled?: boolean
}>(), { variant: 'main' })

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
  <label class="picker press" :class="[`picker--${props.variant}`, { 'is-disabled': disabled }]">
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

.picker--main {
  flex: 1;
  min-height: 58px;
  padding: 0 20px;
  border-radius: 17px;
  background: var(--color-primary);
  box-shadow: var(--shadow-dark);
  color: var(--color-on-primary);
  font-size: 1.0625rem;
  font-weight: 600;
  text-align: center;
}

.picker--icon {
  flex: none;
  width: 58px;
  height: 58px;
  border-radius: 17px;
  background: var(--color-surface);
  box-shadow: var(--shadow-float);
}

.picker--light {
  min-height: 52px;
  padding: 0 20px;
  border-radius: 16px;
  background: var(--color-surface);
  box-shadow: 0 1px 2px rgba(40, 36, 30, .14), 0 3px 7px -3px rgba(40, 36, 30, .20);
  font-weight: 600;
}

.picker--row {
  justify-content: flex-start;
  gap: 16px;
  min-height: 70px;
  padding: 12px 16px;
  border-radius: var(--card-radius);
  background: var(--color-surface);
  box-shadow: var(--card-shadow);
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
