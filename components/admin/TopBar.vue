<script setup lang="ts">
import { ChevronLeft, LogOut } from '@lucide/vue'
import type { RouteLocationRaw } from 'vue-router'

defineProps<{
  title: string
  /** Affiché devant le titre, plus discret. */
  number?: number
  subtitle?: string
  /** phone : lien utile seulement sur téléphone, le menu latéral le remplace ailleurs. */
  back?: { to: RouteLocationRaw; label: string; phone?: boolean }
}>()

/** Dans une partie, la navigation est dans le menu : la déconnexion reste sur « Mes parties ». */
const route = useRoute()
const inGame = computed(() => !!route.params.id)

const { signOut } = useAdminAuth()

async function logout() {
  await signOut()
  await navigateTo('/admin/login')
}
</script>

<template>
  <header class="topbar">
    <div v-if="back || !inGame" class="topbar__row" :class="{ 'topbar__row--phone': inGame && back?.phone }">
      <NuxtLink v-if="back" :to="back.to" class="topbar__back">
        <ChevronLeft :size="18" aria-hidden="true" /> {{ back.label }}
      </NuxtLink>
      <AdminBrand v-else />
      <button v-if="!inGame" type="button" class="topbar__logout" @click="logout">
        <LogOut :size="16" aria-hidden="true" /> Déconnexion
      </button>
    </div>
    <div class="topbar__title-row">
      <div>
        <h1 class="topbar__title"><span v-if="number" class="topbar__number">{{ number }}.</span> {{ title }}</h1>
        <p v-if="subtitle" class="topbar__subtitle">{{ subtitle }}</p>
      </div>
      <slot name="aside" />
    </div>
  </header>
</template>

<style scoped>
.topbar {
  display: flex;
  flex-direction: column;
  gap: var(--space-3);
  padding: var(--space-4) 0 var(--space-2);
}

.topbar__row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: var(--space-3);
}

.topbar__back {
  display: inline-flex;
  align-items: center;
  gap: var(--space-1);
  min-height: var(--tap-min);
  color: var(--color-text);
  font-weight: 600;
  text-decoration: none;
}

.topbar__logout {
  display: inline-flex;
  align-items: center;
  gap: var(--space-1);
  min-height: var(--tap-min);
  padding: 0 var(--space-2);
  border: none;
  background: none;
  color: var(--color-text-muted);
  font-size: 0.875rem;
}

.topbar__title-row {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: space-between;
  gap: var(--space-3);
}

.topbar__title {
  font-size: clamp(1.75rem, 5vw, 2.125rem);
}

.topbar__number {
  color: var(--color-text-muted);
}

.topbar__subtitle {
  margin-top: var(--space-1);
  color: var(--color-text-muted);
  font-size: 0.9375rem;
}

@media (min-width: 900px) {
  .topbar__row--phone {
    display: none;
  }
}
</style>
