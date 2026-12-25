<script setup lang="ts">
/** Durée en minutes saisie en heures + minutes (ex. « 1 h 30 » après le début du jeu). */
defineProps<{ id: string; label: string }>()
const model = defineModel<number>({ required: true })

const hours = computed({
  get: () => Math.floor(model.value / 60),
  set: (h: number) => (model.value = Math.max(0, Math.floor(Number(h) || 0)) * 60 + (model.value % 60)),
})
const minutes = computed({
  get: () => model.value % 60,
  set: (m: number) => (model.value = Math.floor(model.value / 60) * 60 + Math.min(59, Math.max(0, Math.floor(Number(m) || 0)))),
})
</script>

<template>
  <fieldset class="duration">
    <legend class="field__label">{{ label }}</legend>
    <div class="duration__inputs">
      <input :id="`${id}-h`" v-model.number="hours" class="input" type="number" inputmode="numeric" min="0" step="1" :aria-label="`${label} : heures`">
      <span class="duration__unit">h</span>
      <input :id="`${id}-m`" v-model.number="minutes" class="input" type="number" inputmode="numeric" min="0" max="59" step="5" :aria-label="`${label} : minutes`">
      <span class="duration__unit">min</span>
    </div>
  </fieldset>
</template>

<style scoped>
.duration {
  display: flex;
  flex-direction: column;
  gap: var(--space-2);
  margin: 0;
  padding: 0;
  border: none;
}

.duration__inputs {
  display: flex;
  align-items: center;
  gap: var(--space-2);
}

.duration__inputs .input {
  width: 72px;
  text-align: center;
}

.duration__unit {
  color: var(--color-text-muted);
  font-weight: 600;
}
</style>
