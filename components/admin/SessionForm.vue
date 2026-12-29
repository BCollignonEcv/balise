<script setup lang="ts">
import { Trash2 } from '@lucide/vue'
import type { SessionFormValues } from '~/composables/useSessionAdmin'

const props = defineProps<{
  initial: SessionFormValues
  /** Début du jeu (ms) : affiche les heures réelles correspondantes. */
  startsAtMs: number | null
  saving?: boolean
  error?: string | null
  /** Session existante : propose la suppression. */
  deletable?: boolean
}>()

const emit = defineEmits<{ submit: [values: SessionFormValues]; cancel: []; delete: [] }>()

const form = reactive<SessionFormValues>({
  label: props.initial.label,
  start_offset_min: props.initial.start_offset_min,
  end_offset_min: props.initial.end_offset_min,
  ...(props.initial.show_name === undefined ? {} : { show_name: props.initial.show_name }),
})
const validationError = ref<string | null>(null)

const realHours = computed(() => {
  if (props.startsAtMs === null || form.end_offset_min <= form.start_offset_min) return null
  const open = formatTime(props.startsAtMs + form.start_offset_min * 60_000)
  const close = formatTime(props.startsAtMs + form.end_offset_min * 60_000)
  return `Avec l’heure de début actuelle : de ${open} à ${close}.`
})

function submit() {
  validationError.value = validateSession(form)
  if (!validationError.value) emit('submit', { ...form, label: form.label.trim() })
}
</script>

<template>
  <form class="session-form" novalidate @submit.prevent="submit">
    <div class="field">
      <label class="field__label" for="session-label">Nom de la session</label>
      <input id="session-label" v-model="form.label" class="input" type="text" placeholder="Ex. : Manche 1">
    </div>

    <div class="session-form__offsets">
      <AdminDurationField id="session-start" v-model="form.start_offset_min" label="Début, après le lancement du jeu" />
      <AdminDurationField id="session-end" v-model="form.end_offset_min" label="Fin, après le lancement du jeu" />
    </div>
    <p class="field__hint">
      {{ realHours ?? 'Les heures réelles s’afficheront une fois l’heure de début du jeu connue.' }}
      Les sessions peuvent se chevaucher.
    </p>

    <AppSwitch v-if="form.show_name !== undefined" v-model="form.show_name" label="Montrer son nom avant l’ouverture" hint="Sinon, les équipes voient « Étape 1 », « Étape 2 »…" />

    <p v-if="validationError || error" class="form-error" role="alert">{{ validationError || error }}</p>

    <div class="session-form__actions">
      <AppButton type="submit" variant="secondary" :loading="saving">Enregistrer</AppButton>
      <AppButton variant="outline" :disabled="saving" @click="emit('cancel')">Annuler</AppButton>
      <AppButton v-if="deletable" class="session-form__delete" variant="danger" :disabled="saving" @click="emit('delete')">
        <Trash2 :size="16" aria-hidden="true" /> Supprimer
      </AppButton>
    </div>
  </form>
</template>

<style scoped>
.session-form {
  display: flex;
  flex-direction: column;
  gap: var(--space-4);
  padding: var(--space-4);
  border: 1px solid var(--color-border);
  border-radius: var(--radius-md);
  background: var(--admin-bg);
}

.session-form__offsets {
  display: flex;
  flex-wrap: wrap;
  gap: var(--space-5);
}

.session-form__actions {
  display: flex;
  flex-wrap: wrap;
  gap: var(--space-2);
}

.session-form__delete {
  margin-left: auto;
}
</style>
