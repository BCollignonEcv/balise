<script setup lang="ts">
import type { Mission } from '~/types/database'

/** Mission clé d'une étape verrouillée : on y répond directement quand c'est un texte. */
const props = defineProps<{ mission: Mission }>()

const { game, me } = usePlayerSession()
const gameData = usePlayerGameData()
const { submit } = useSubmitAnswer()
const { number, closed, attempts, progress } = useMissionAnswer(() => props.mission.id)

const inline = computed(() => props.mission.answer_types.length === 1 && props.mission.answer_types[0] === 'text' && !closed.value)
const url = computed(() => `/j/${game.value!.code}/missions/${props.mission.id}`)

const text = ref('')
const error = ref<string | null>(null)
const sending = ref(false)
watch(text, () => (error.value = null))

async function send() {
  if (sending.value) return
  if (!text.value.trim()) {
    error.value = 'Écris ta réponse.'
    return
  }
  if (props.mission.answer_format === 'number' && !/\d/.test(text.value)) {
    error.value = 'Écris un nombre, en chiffres.'
    return
  }
  sending.value = true
  const left = attempts.value
  try {
    const result = await submit({
      mission: props.mission, gameId: game.value!.id, teamId: me.value!.team_id,
      text: text.value, position: null, comment: '', files: [],
    })
    await gameData.refresh()
    if (result.status === 'refused') {
      error.value = `Ce n’est pas ça. ${left === null ? 'Tu peux réessayer.' : left > 1 ? `Il te reste ${countOf(left - 1, 'essai')}.` : 'C’était le dernier essai.'}`
    }
    else text.value = ''
  }
  catch (e) {
    error.value = (e as Error).message
  }
  finally {
    sending.value = false
  }
}
</script>

<template>
  <section class="card key">
    <div class="key__head">
      <img v-if="mission.image_path" class="key__thumb" :src="assetUrl(mission.image_path)!" alt="">
      <span v-else class="key__thumb key__thumb--mark" aria-hidden="true">?</span>
      <div>
        <h2><span v-if="number" class="muted">{{ number }}.</span> {{ mission.title }}</h2>
        <p class="muted">Mission clé</p>
      </div>
    </div>
    <p v-if="mission.description" class="key__text">{{ mission.description }}</p>
    <p v-if="mission.notes" class="key__text muted">{{ mission.notes }}</p>
    <p class="key__rule">La bonne réponse ouvre les missions de cette étape.</p>

    <form v-if="inline" class="key__form" @submit.prevent="send">
      <label class="field__label" :for="`key-${mission.id}`">Ta réponse{{ mission.answer_format === 'number' ? ', un nombre' : ', un mot ou un nom' }}</label>
      <input
        :id="`key-${mission.id}`" v-model="text" class="input input--big" :class="{ 'input--wrong': error }"
        :inputmode="mission.answer_format === 'number' ? 'decimal' : 'text'" autocomplete="off" autocapitalize="sentences" enterkeyhint="send" maxlength="200" :disabled="sending"
      >
      <p v-if="error" class="field__error shake" role="alert">{{ error }}</p>
      <AppButton type="submit" size="lg" block :loading="sending">{{ sending ? 'Vérification…' : 'Valider' }}</AppButton>
    </form>
    <template v-else>
      <p v-if="closed || progress?.status === 'pending'" class="note" role="status">
        <template v-if="progress?.status === 'pending'">Réponse envoyée. L’étape s’ouvrira dès que l’organisateur l’aura validée.</template>
        <template v-else>{{ closed!.title }}. {{ closed!.text }}</template>
      </p>
      <AppButton :to="url" size="lg" block>{{ closed || progress?.status === 'pending' ? 'Voir la mission' : 'Répondre' }}</AppButton>
    </template>
  </section>
</template>

<style scoped>
.key {
  display: flex;
  flex-direction: column;
  gap: 14px;
  padding: 22px 20px 20px;
  color: var(--color-text);
}

.key__head {
  display: flex;
  align-items: center;
  gap: 14px;
}

.key__head h2 {
  overflow-wrap: anywhere;
  font-size: 1.5625rem;
}

.key__thumb {
  flex: none;
  width: 84px;
  height: 84px;
  object-fit: cover;
}

.key__thumb--mark {
  display: grid;
  place-items: center;
  background: var(--color-text);
  color: var(--color-bg);
  font-family: var(--font-heading);
  font-size: 2.75rem;
  line-height: 1;
}

.key__text {
  overflow-wrap: anywhere;
  font-size: 1.0625rem;
  white-space: pre-line;
}

.key__rule {
  padding-top: 14px;
  border-top: 1px solid var(--color-border);
  color: var(--color-text-muted);
}

.key__form {
  display: flex;
  flex-direction: column;
  gap: 10px;
}
</style>
