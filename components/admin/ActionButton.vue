<script setup lang="ts">
import type { Component } from 'vue'
import type { RouteLocationRaw } from 'vue-router'

/** Bouton de la colonne de droite : libellé à gauche, icône dans un carré blanc à droite. */
const props = withDefaults(defineProps<{
  icon: Component
  variant?: 'dark' | 'light' | 'danger'
  /** Pastille orange : nombre d'éléments à traiter. */
  count?: number
  to?: RouteLocationRaw
  type?: 'button' | 'submit'
  disabled?: boolean
  loading?: boolean
}>(), { variant: 'light', type: 'button' })

const tag = computed(() => (props.to ? resolveComponent('NuxtLink') : 'button'))
</script>

<template>
  <component
    :is="tag"
    :to="to"
    :type="to ? undefined : type"
    :disabled="to ? undefined : disabled || loading"
    class="action press"
    :class="[`action--${variant}`, { 'is-loading': loading }]"
  >
    <span class="action__label"><slot /></span>
    <span v-if="count" class="action__count">{{ count }}</span>
    <span class="action__icon"><component :is="icon" :size="18" aria-hidden="true" /></span>
  </component>
</template>

<style scoped>
.action {
  display: flex;
  align-items: center;
  gap: 10px;
  width: 100%;
  min-height: 56px;
  padding: 7px 8px 7px 20px;
  border: none;
  border-radius: 16px;
  background: #EFECE5;
  color: var(--color-text);
  font-family: var(--font-body);
  font-size: 1rem;
  font-weight: 600;
  text-align: left;
  text-decoration: none;
}

.action__label {
  flex: 1;
  min-width: 0;
}

.action__count {
  min-width: 24px;
  padding: 2px 7px;
  border-radius: 12px;
  background: var(--admin-todo);
  color: #1C1B19;
  font-size: 0.875rem;
  text-align: center;
}

.action__icon {
  display: grid;
  flex: none;
  place-items: center;
  width: 42px;
  height: 42px;
  border-radius: 12px;
  background: #FFFFFF;
  box-shadow: 0 1px 2px rgba(40, 36, 30, .14);
  color: #1C1B19;
}

.action--dark {
  background: #1C1B19;
  box-shadow: 0 8px 18px -8px rgba(28, 27, 25, .55);
  color: #FFFFFF;
}

.action--danger,
.action--danger .action__icon {
  color: var(--status-refused-fg);
}

.action:hover:not(:disabled) {
  background: #F8F6F1;
}

.action--dark:hover:not(:disabled) {
  background: #33312D;
}

.action__icon :deep(svg) {
  transition: transform .3s var(--spring);
}

.action:active:not(:disabled) .action__icon :deep(svg) {
  transform: scale(.8);
}

.action:focus-visible {
  outline: 2px solid var(--color-text);
  outline-offset: 2px;
}

.action:disabled {
  opacity: 0.5;
  cursor: not-allowed;
}

.action.is-loading {
  cursor: progress;
}
</style>
