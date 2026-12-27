<script setup lang="ts">
useAdminShell()
</script>

<template>
  <div class="admin">
    <slot />
  </div>
</template>

<style scoped>
/* L'admin n'est jamais thématisé : ses couleurs viennent d'assets/css/admin.css. */
.admin {
  min-height: 100dvh;
  padding-bottom: env(safe-area-inset-bottom, 0px);
  background: var(--color-bg);
  color: var(--color-text);
  font-family: var(--font-body);
}
</style>
