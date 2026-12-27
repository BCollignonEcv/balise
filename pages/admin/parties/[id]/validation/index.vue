<script setup lang="ts">
// /validation sans équipe : renvoie vers la partie, qui liste les équipes.
definePageMeta({ layout: 'partie' })

const route = useRoute()
await navigateTo(`/admin/parties/${route.params.id}`, { replace: true })
</script>

<template>
  <div />
</template>
