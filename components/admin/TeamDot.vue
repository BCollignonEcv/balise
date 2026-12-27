<script setup lang="ts">
/** Pastille de couleur d'une équipe. Décorative : le nom est toujours écrit à côté. */
defineProps<{ color: string }>()
</script>

<template>
  <span class="dot" :style="{ background: color }" aria-hidden="true" />
</template>

<style scoped>
/* Liseré clair : une couleur sombre reste visible sur un fond noir */
.dot {
  display: inline-block;
  flex: none;
  width: 12px;
  height: 12px;
  border-radius: 50%;
  box-shadow: 0 0 0 1.5px #FFFFFF;
}
</style>
