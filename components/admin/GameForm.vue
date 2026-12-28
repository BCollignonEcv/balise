<script setup lang="ts">
import type { Game, GameFormValues } from '~/types/database'

const props = defineProps<{
  game?: Game | null
  /** La partie a des sessions : leur chrono dépend de l'heure de début. */
  withSessions?: boolean
  submitLabel: string
  saving?: boolean
  error?: string | null
}>()

const emit = defineEmits<{ submit: [values: GameFormValues] }>()

/** Ancienne partie clôturée avant l'heure : sa vraie fin est maintenant, pas la date prévue. */
function deadlineOf(game: Game | null | undefined) {
  const early = game?.status === 'finished' && new Date(game.deadline_at).getTime() > Date.now()
    && (!game.starts_at || new Date(game.starts_at).getTime() < Date.now() - 60_000)
  return isoToLocalInput(early ? new Date().toISOString() : game?.deadline_at)
}

const form = reactive({
  name: props.game?.name ?? '',
  code: props.game?.code ?? '',
  startsAt: isoToLocalInput(props.game?.starts_at),
  deadlineAt: deadlineOf(props.game),
  open: !!props.game && props.game.status !== 'draft',
  hideLeaderboard: props.game?.hide_leaderboard_min != null,
  hideMinutes: props.game?.hide_leaderboard_min ?? 30,
})

/*
 * Après enregistrement, la partie renvoyée par le serveur fait foi : sans heure de début,
 * l'heure de début peut avoir été fixée automatiquement au passage « En cours ».
 */
watch(() => props.game, (game) => {
  if (!game) return
  form.name = game.name
  form.code = game.code
  form.startsAt = isoToLocalInput(game.starts_at)
  form.deadlineAt = deadlineOf(game)
  form.open = game.status !== 'draft'
  form.hideLeaderboard = game.hide_leaderboard_min != null
  form.hideMinutes = game.hide_leaderboard_min ?? form.hideMinutes
})

const isEdit = computed(() => !!props.game)

const validationError = ref<string | null>(null)

const nameInput = ref<HTMLInputElement | null>(null)

/** Place le curseur dans le champ Nom et sélectionne son contenu. */
function focusName() {
  nameInput.value?.focus()
  nameInput.value?.select()
}

defineExpose({ focusName })

function normalizeCode(value: string) {
  return value.toUpperCase().replace(/[^A-Z0-9]/g, '')
}

function submit() {
  validationError.value = null
  const deadline = localInputToIsoKeeping(form.deadlineAt, props.game?.deadline_at)
  let starts = localInputToIsoKeeping(form.startsAt, props.game?.starts_at)
  const code = normalizeCode(form.code)

  if (!form.name.trim()) return (validationError.value = 'Le nom de la partie est obligatoire.')
  if (!deadline) return (validationError.value = 'La date limite de réponse est obligatoire.')
  if (starts && new Date(starts) >= new Date(deadline)) return (validationError.value = 'La date de début doit précéder la date limite.')
  if (isEdit.value && !code) return (validationError.value = 'Le code de la partie est obligatoire.')
  if (code && (code.length < 4 || code.length > 12)) {
    return (validationError.value = 'Le code doit contenir entre 4 et 12 caractères.')
  }

  if (form.hideLeaderboard && (!Number.isInteger(form.hideMinutes) || form.hideMinutes < 0)) {
    return (validationError.value = 'La durée pendant laquelle le classement est caché doit être un nombre entier de minutes.')
  }

  // Lancement d'une partie dont le chrono a déjà tourné (répétition, copie) : sans remise à
  // zéro, les premières sessions seraient déjà terminées. Vidée, l'heure est fixée au lancement.
  const launching = form.open && props.game && props.game.status !== 'live'
  const closing = !form.open && props.game && props.game.status !== 'draft'
  if (closing && !window.confirm('Fermer la partie aux joueurs ? Ils ne pourront plus y entrer ni répondre, jusqu’à ce que tu la rouvres. Rien n’est effacé.')) return
  if (launching && props.withSessions && starts && new Date(starts).getTime() < Date.now()
    && window.confirm(
      `Le chrono des sessions a déjà démarré : ${formatDateTime(starts)}.\n\n`
      + 'OK : le remettre à zéro, le jeu commence maintenant.\n'
      + 'Annuler : garder cette heure de début.',
    )) starts = null

  emit('submit', {
    name: form.name.trim(),
    code: code || null,
    starts_at: starts,
    deadline_at: deadline,
    hide_leaderboard_min: form.hideLeaderboard ? form.hideMinutes : null,
    status: form.open ? 'live' : 'draft',
  })
}
</script>

<template>
  <form id="game-form" class="game-form" novalidate @submit.prevent="submit">
    <div class="field">
      <label class="field__label" for="game-name">Nom de la partie</label>
      <input id="game-name" ref="nameInput" v-model="form.name" class="input" type="text" placeholder="Ex. : La Grande Traque" required>
    </div>

    <div class="field">
      <label class="field__label" for="game-code">Code de la partie</label>
      <input
        id="game-code"
        :value="form.code"
        class="input game-form__code"
        type="text"
        autocapitalize="characters"
        autocomplete="off"
        spellcheck="false"
        :placeholder="isEdit ? '' : 'Généré automatiquement'"
        @input="form.code = normalizeCode(($event.target as HTMLInputElement).value)"
      >
      <span class="field__hint">4 à 12 lettres ou chiffres. Les participants le saisissent ou l’ont dans le lien.</span>
    </div>

    <div class="game-form__dates">
      <div class="field">
        <label class="field__label" for="game-start">Date de début</label>
        <input id="game-start" v-model="form.startsAt" class="input" type="datetime-local">
        <span class="field__hint">
          Point de départ des sessions. Laissée vide, la partie commence dès que tu l’ouvres aux joueurs.
        </span>
      </div>
      <div class="field">
        <label class="field__label" for="game-deadline">Date et heure limite de réponse</label>
        <input
          id="game-deadline"
          v-model="form.deadlineAt"
          class="input"
          type="datetime-local"
          required
        >
        <span class="field__hint">À cette heure, plus aucune réponse n’est acceptée. Repousse-la pour prolonger ou rouvrir la partie.</span>
      </div>
    </div>

    <AppSwitch
      v-model="form.open"
      label="Ouverte aux joueurs"
      hint="Désactivée, la partie est en préparation : personne ne peut la rejoindre. Ouverte avant l’heure de début, elle laisse les joueurs choisir leur nom et découvrir les missions, sans pouvoir répondre."
    />

    <div class="field">
      <AppSwitch
        v-model="form.hideLeaderboard"
        label="Cacher le classement en fin de partie"
        hint="Pour garder le suspense. Les joueurs le retrouvent quand tu désactives cette option, par exemple après la correction."
      />
      <div v-if="form.hideLeaderboard" class="game-form__hide">
        <label for="game-hide">Caché pendant les</label>
        <input id="game-hide" v-model.number="form.hideMinutes" class="input" type="number" inputmode="numeric" min="0" step="5">
        <span>dernières minutes, et après la fin</span>
      </div>
    </div>

    <p v-if="validationError || error" class="form-error" role="alert">{{ validationError || error }}</p>

    <AppButton class="game-form__submit" type="submit" variant="secondary" size="lg" block :loading="saving">
      {{ saving ? 'Enregistrement…' : submitLabel }}
    </AppButton>
  </form>
</template>

<style scoped>
.game-form__hide {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 8px;
}

.game-form__hide .input {
  width: 92px;
}

.game-form {
  display: flex;
  flex-direction: column;
  gap: var(--space-5);
}

.game-form__code {
  font-weight: 600;
  letter-spacing: 0.08em;
}

.game-form__dates {
  display: grid;
  gap: var(--space-5);
}

@media (min-width: 560px) {
  .game-form__dates {
    grid-template-columns: 1fr 1fr;
    align-items: start;
  }
}
</style>
