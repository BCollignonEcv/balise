<script setup lang="ts">
import { Plus } from '@lucide/vue'
import type { Game } from '~/types/database'

/** Création d'une partie, vide ou à partir d'une autre (missions, sessions et thème). */
const props = defineProps<{ games: Game[] }>()

const supabase = useAdminSupabase()

const active = computed(() => props.games.filter(g => !g.archived_at))
const archived = computed(() => props.games.filter(g => g.archived_at))

const form = reactive({ name: '', startsAt: '', deadlineAt: '', sourceId: '' })
const saving = ref(false)
const error = ref<string | null>(null)

async function submit() {
  error.value = null
  const starts_at = localInputToIso(form.startsAt)
  const deadline_at = localInputToIso(form.deadlineAt)
  if (!form.name.trim()) return (error.value = 'Donne un nom à la partie.')
  if (!deadline_at) return (error.value = 'Indique la fin des réponses.')
  if (starts_at && starts_at >= deadline_at) return (error.value = 'Le début doit précéder la fin des réponses.')

  saving.value = true
  // Le code joueurs est généré par la base.
  const values = { name: form.name.trim(), starts_at, deadline_at }
  try {
    const id = form.sourceId ? await copy(form.sourceId, values) : await create(values)
    await navigateTo(`/admin/parties/${id}/reglages`)
  }
  catch (e) {
    error.value = friendlyError(e)
  }
  finally {
    saving.value = false
  }
}

type Values = Pick<Game, 'name' | 'starts_at' | 'deadline_at'>

async function create(values: Values): Promise<string> {
  const { data, error: err } = await supabase.from('games').insert(values).select('id').single()
  if (err) throw err
  return data.id
}

async function copy(sourceId: string, values: Values): Promise<string> {
  const { data, error: err } = await supabase.rpc('duplicate_game', { p_game_id: sourceId })
  if (err) throw err
  const { error: updateError } = await supabase.from('games').update(values).eq('id', data)
  if (updateError) throw updateError
  return data
}
</script>

<template>
  <form class="new-game" novalidate @submit.prevent="submit">
    <div class="field">
      <label class="field__label" for="new-name">Nom</label>
      <input id="new-name" v-model="form.name" class="input" type="text" placeholder="La grande traque">
    </div>
    <div class="field">
      <label class="field__label" for="new-start">Début <span class="optional">(facultatif)</span></label>
      <input id="new-start" v-model="form.startsAt" class="input" type="datetime-local">
    </div>
    <div class="field">
      <label class="field__label" for="new-deadline">Fin des réponses</label>
      <input id="new-deadline" v-model="form.deadlineAt" class="input" type="datetime-local">
    </div>
    <div v-if="props.games.length" class="field">
      <label class="field__label" for="new-source">À partir de</label>
      <select id="new-source" v-model="form.sourceId" class="input">
        <option value="">Une partie vide</option>
        <option v-for="g in active" :key="g.id" :value="g.id">{{ g.name }}</option>
        <optgroup v-if="archived.length" label="Parties archivées">
          <option v-for="g in archived" :key="g.id" :value="g.id">{{ g.name }}</option>
        </optgroup>
      </select>
      <span class="field__hint">Une copie reprend les missions, les sessions et le thème, sans les équipes.</span>
    </div>
    <p v-if="error" class="form-error" role="alert">{{ error }}</p>
    <AdminActionButton type="submit" variant="dark" :icon="Plus" :loading="saving">{{ saving ? 'Création…' : 'Créer la partie' }}</AdminActionButton>
  </form>
</template>

<style scoped>
.new-game {
  display: grid;
  gap: var(--space-3);
}

.optional {
  color: var(--color-text-muted);
  font-weight: 400;
}
</style>
