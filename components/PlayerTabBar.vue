<script setup lang="ts">
const props = defineProps<{ code: string; index: number }>()

const tabs = computed(() => [
  { to: `/j/${props.code}/missions`, label: 'Missions' },
  { to: `/j/${props.code}/classement`, label: 'Classement' },
  { to: `/j/${props.code}/equipe`, label: 'Équipe' },
])
</script>

<template>
  <nav class="tabbar" aria-label="Partie">
    <div class="tabbar__in">
      <span class="tabbar__slider" :style="{ '--index': index }" aria-hidden="true" />
      <NuxtLink v-for="tab in tabs" :key="tab.to" :to="tab.to" class="tabbar__tab press" active-class="is-active">
        {{ tab.label }}
      </NuxtLink>
    </div>
  </nav>
</template>

<style scoped>
.tabbar {
  position: fixed;
  right: 0;
  bottom: calc(18px + env(safe-area-inset-bottom, 0px));
  left: 0;
  z-index: 40;
  padding: 0 16px;
  pointer-events: none;
}

.tabbar__in {
  position: relative;
  display: grid;
  grid-template-columns: repeat(3, 1fr);
  gap: 4px;
  max-width: 568px;
  margin: 0 auto;
  padding: 6px;
  border-radius: 24px;
  background: var(--color-surface);
  box-shadow: 0 1px 2px rgba(40, 36, 30, .16), 0 10px 24px -8px rgba(40, 36, 30, .40);
  pointer-events: auto;
}

.tabbar__tab {
  position: relative;
  display: grid;
  place-items: center;
  min-height: 48px;
  border-radius: 18px;
  color: var(--color-text-muted);
  font-weight: 600;
  text-decoration: none;
}

/* Le fond noir glisse d'un onglet à l'autre */
.tabbar__slider {
  position: absolute;
  top: 6px;
  bottom: 6px;
  left: 6px;
  width: calc((100% - 20px) / 3);
  border-radius: 18px;
  background: var(--color-primary);
  box-shadow: var(--shadow-dark);
  transform: translateX(calc(var(--index) * (100% + 4px)));
  transition: transform .36s var(--glide);
}

.tabbar__tab.is-active {
  color: var(--color-on-primary);
}
</style>
