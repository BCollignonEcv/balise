<script setup lang="ts">
/** Navigation du back-office sur téléphone. L'éditeur de thème reste réservé à l'ordinateur. */
const props = defineProps<{ gameId: string }>()

const route = useRoute()
const base = computed(() => `/admin/parties/${props.gameId}`)
const items = computed(() => [
  { label: 'Résumé', to: base.value, active: route.path.includes('/validation/') || route.path.replace(/\/$/, '') === base.value },
  { label: 'Missions', to: `${base.value}/missions`, active: route.path.includes('/missions') },
  { label: 'Équipes', to: `${base.value}/equipes`, active: route.path.includes('/equipes') },
  { label: 'Réglages', to: `${base.value}/reglages`, active: route.path.includes('/reglages') || route.path.includes('/theme') },
])
</script>

<template>
  <nav class="bar" aria-label="Partie">
    <NuxtLink
      v-for="i in items"
      :key="i.to"
      :to="i.to"
      class="bar__item press"
      :class="{ 'is-active': i.active }"
      :aria-current="i.active ? 'page' : undefined"
    >
      {{ i.label }}
    </NuxtLink>
  </nav>
</template>

<style scoped>
.bar {
  position: fixed;
  right: 0;
  bottom: 0;
  left: 0;
  z-index: 30;
  display: grid;
  grid-template-columns: repeat(4, minmax(0, 1fr));
  padding: 6px 6px calc(6px + env(safe-area-inset-bottom, 0px));
  border-top: 1px solid var(--admin-tabs-bg);
  background: #FFFFFF;
  font-size: 0.875rem;
}

.bar__item {
  display: grid;
  place-items: center;
  min-height: 46px;
  color: var(--color-text-muted);
  text-decoration: none;
}

.bar__item.is-active {
  color: var(--color-text);
  font-weight: 700;
}
</style>
