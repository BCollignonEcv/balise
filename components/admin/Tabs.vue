<script setup lang="ts">
import type { RouteLocationRaw } from 'vue-router'

/** Onglets soulignés, sous le titre d'une page. */
defineProps<{
  label: string
  tabs: { label: string; to: RouteLocationRaw; active: boolean; count?: number }[]
  /** Change d'onglet sans ajouter d'étape au bouton Retour. */
  replace?: boolean
}>()
</script>

<template>
  <nav class="tabs" :aria-label="label">
    <NuxtLink v-for="t in tabs" :key="t.label" :to="t.to" :replace="replace" class="tab" :class="{ 'is-active': t.active }" :aria-current="t.active ? 'page' : undefined">
      {{ t.label }}
      <span v-if="t.count" class="tab__count">{{ t.count }}<span class="visually-hidden"> à vérifier</span></span>
    </NuxtLink>
  </nav>
</template>

<style scoped>
.tabs {
  display: flex;
  gap: 26px;
  border-bottom: 1px solid #C9C3B6;
}

/* À côté du menu latéral : onglets à la hauteur de « Missions, Organiser » */
@media (min-width: 900px) {
  .tabs {
    margin-top: -10px;
  }
}

.tab {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  min-height: 46px;
  margin-bottom: -1px;
  border-bottom: 3px solid transparent;
  color: var(--color-text);
  font-weight: 600;
  text-decoration: none;
}

.tab.is-active {
  border-bottom-color: var(--color-text);
}

.tab__count {
  min-width: 26px;
  padding: 3px 7px;
  border-radius: 13px;
  background: var(--admin-todo);
  color: #1C1B19;
  font-size: 0.8125rem;
  text-align: center;
}
</style>
