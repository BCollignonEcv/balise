<script setup lang="ts">
/** Dans une partie, mène à son tableau de bord ; ailleurs, à la liste des parties. */
withDefaults(defineProps<{ to?: string }>(), { to: '/admin' })
</script>

<template>
  <NuxtLink :to="to" class="brand"><span class="brand__dot" aria-hidden="true" />Balise</NuxtLink>
</template>

<style scoped>
.brand {
  display: inline-flex;
  align-items: center;
  gap: 10px;
  min-height: var(--tap-min);
  color: inherit;
  font-family: var(--font-heading);
  font-size: 1.5625rem;
  font-weight: 500;
  letter-spacing: -.02em;
  text-decoration: none;
}

.brand__dot {
  width: 14px;
  height: 14px;
  border-radius: 50%;
  background: var(--admin-todo);
}
</style>
