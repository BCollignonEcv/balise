<script setup lang="ts">
/** Les deux onglets de Réglages. Sur téléphone, le thème n'est pas proposé : pas d'onglets. */
const route = useRoute()
const base = computed(() => `/admin/parties/${route.params.id as string}`)
const tabs = computed(() => [
  { label: 'Partie', to: `${base.value}/reglages`, active: !route.path.includes('/theme') },
  { label: 'Thème', to: `${base.value}/theme`, active: route.path.includes('/theme') },
])
</script>

<template>
  <AdminTabs class="settings-tabs" label="Réglages" :tabs="tabs" />
</template>

<style scoped>
@media (max-width: 899px) {
  .settings-tabs {
    display: none;
  }
}
</style>
