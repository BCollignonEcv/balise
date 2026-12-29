<script setup lang="ts">
import { ChevronRight, Lock, Search } from '@lucide/vue'
import type { JoinParticipant } from '~/types/database'

const { state, game, participants, claim, load, setNotice } = usePlayerSession()

const query = ref('')
const normalize = (s: string) => s.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase().trim()

const filtered = computed(() => {
  const q = normalize(query.value)
  return q ? participants.value.filter(p => normalize(p.name).includes(q)) : participants.value
})

const logoUrl = computed(() => game.value?.theme?.logoUrl ?? null)
const headerImageUrl = computed(() => game.value?.theme?.headerImageUrl ?? null)

/* ---- Confirmation du choix ---- */
const selected = ref<JoinParticipant | null>(null)
/** À part, pour que le nom reste affiché pendant que la feuille se referme. */
const confirming = ref(false)
const claiming = ref(false)
const claimError = ref<string | null>(null)

function pick(p: JoinParticipant) {
  claimError.value = null
  setNotice(null)
  selected.value = p
  confirming.value = true
}

async function confirm() {
  if (!selected.value) return
  claiming.value = true
  claimError.value = null
  try {
    await claim(selected.value.id, { takeOver: selected.value.taken })
    // La page parente redirige vers les missions dès que « me » est connu : le bouton
    // reste sur « Connexion… » jusqu'à ce que la page suivante soit là.
  }
  catch (e) {
    claimError.value = (e as Error).message
    claiming.value = false
  }
}

/* La liste des noms pris évolue pendant que les autres rejoignent : rafraîchissement léger. */
let timer: ReturnType<typeof setInterval> | undefined
onMounted(() => {
  // La page des missions est chargée d'avance : le passage est immédiat une fois le nom choisi.
  preloadRouteComponents(`/j/${state.value.code}/missions`).catch(() => {})
  timer = setInterval(() => {
    if (state.value.code && !confirming.value) load(state.value.code, { silent: true })
  }, 15000)
})
onBeforeUnmount(() => clearInterval(timer))

const initial = (name: string) => name.trim().charAt(0).toUpperCase()
</script>

<template>
  <main v-if="game" class="join">
    <header class="join__top">
      <img v-if="logoUrl" class="join__logo" :src="logoUrl" alt="">
      <span v-else class="join__brand"><span class="join__dot" aria-hidden="true" /> Balise</span>
      <span class="join__code">Code {{ game.code }}</span>
    </header>

    <img v-if="headerImageUrl" class="join__header-image" :src="headerImageUrl" alt="">

    <h1 class="join__title">{{ game.name }}</h1>
    <p class="join__lead">Choisis ton nom pour rejoindre ton équipe.</p>

    <p v-if="state.notice" class="join__notice" role="status">{{ state.notice }}</p>

    <PlayerBrowserNotice class="join__browser" :code="game.code" />

    <label class="join__search-label" for="search">Rechercher mon nom</label>
    <div class="join__search">
      <Search :size="20" aria-hidden="true" />
      <input id="search" v-model="query" type="search" autocomplete="off" placeholder="Ex. : Léa">
    </div>

    <ul class="join__list">
      <li v-for="p in filtered" :key="p.id">
        <button
          type="button"
          class="person press"
          :class="{ 'person--taken': p.taken }"
          :aria-label="p.taken ? `${p.name}, équipe ${p.team_name}, déjà pris : reprendre ce nom` : `Je suis ${p.name}, équipe ${p.team_name}`"
          @click="pick(p)"
        >
          <span class="person__avatar" :style="p.taken ? undefined : { background: p.team_color }">{{ initial(p.name) }}</span>
          <span class="person__text">
            <span class="person__name">{{ p.name }}</span>
            <span class="person__team">{{ p.team_name }}</span>
          </span>
          <span v-if="p.taken" class="person__taken"><Lock :size="16" aria-hidden="true" /> Déjà pris</span>
          <ChevronRight v-else :size="22" aria-hidden="true" />
        </button>
      </li>
    </ul>

    <p v-if="!participants.length" class="join__empty">Aucun participant n’a encore été inscrit dans cette partie.</p>
    <p v-else-if="!filtered.length" class="join__empty" role="status">Aucun nom ne correspond. Vérifie l’orthographe, ou demande à l’organisateur.</p>

    <p class="join__footer">Ton nom est déjà pris ? Appuie dessus pour le reprendre sur cet appareil.</p>

    <!-- Confirmation -->
    <PlayerDialog :open="confirming" :label="`Tu es bien ${selected?.name} ?`" :hint="selected ? selected.team_name : ''" @close="confirming = false">
      <template v-if="selected">
        <p>
          {{ selected.taken
            ? 'Ce nom est déjà utilisé sur un autre appareil, qui sera déconnecté. Les réponses de ton équipe sont conservées.'
            : 'Ce nom sera réservé à ce téléphone pour toute la partie.' }}
        </p>
        <p v-if="claimError" class="form-error" role="alert">{{ claimError }}</p>
        <div class="join__confirm">
          <AppButton size="lg" block :loading="claiming" @click="confirm">
            {{ claiming ? 'Connexion…' : selected.taken ? 'Oui, reprendre mon nom' : 'Oui, c’est moi' }}
          </AppButton>
          <AppButton variant="outline" block :disabled="claiming" @click="confirming = false">Annuler</AppButton>
        </div>
      </template>
    </PlayerDialog>
  </main>
</template>

<style scoped>
.join {
  display: flex;
  flex-direction: column;
  gap: 16px;
  max-width: 600px;
  margin: 0 auto;
  padding: calc(20px + env(safe-area-inset-top, 0px)) 20px 28px;
}

.join__top {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
}

.join__logo {
  width: auto;
  max-width: 160px;
  height: 48px;
  object-fit: contain;
}

.join__brand {
  display: flex;
  align-items: center;
  gap: 9px;
  font-family: var(--font-heading);
  font-size: 1.5rem;
  font-weight: 500;
  letter-spacing: -.015em;
}

.join__dot {
  width: 14px;
  height: 14px;
  border-radius: 50%;
  background: var(--color-secondary);
}

.join__code {
  padding: 9px 16px;
  border-radius: 20px;
  background: var(--color-surface);
  box-shadow: 0 1px 2px rgba(40, 36, 30, .14), 0 3px 7px -3px rgba(40, 36, 30, .20);
  font-size: 0.9375rem;
  font-weight: 600;
}

.join__header-image {
  width: 100%;
  aspect-ratio: 3 / 1;
  border-radius: var(--card-radius);
  object-fit: cover;
}

.join__title {
  margin-top: 8px;
  overflow-wrap: anywhere;
  font-size: 2.25rem;
  line-height: 1.05;
}

.join__lead {
  margin-top: -10px;
  color: var(--color-text-muted);
  font-size: 1.0625rem;
}

.join__notice {
  padding: 13px 16px;
  border-radius: 16px;
  background: var(--status-pending-bg);
  font-weight: 600;
}

.join__search-label {
  margin-bottom: -8px;
  font-weight: 600;
}

.join__search {
  display: flex;
  align-items: center;
  gap: 12px;
  height: 54px;
  padding: 0 16px;
  border: 1px solid var(--control-line);
  border-radius: 17px;
  background: #FFFFFF;
  box-shadow: inset 0 1px 2px rgba(40, 36, 30, .10);
  color: #55524C;
}

.join__search input {
  flex: 1;
  min-width: 0;
  height: 100%;
  border: none;
  outline: none;
  background: none;
  color: #1C1B19;
  font-size: 1.0625rem;
}

.join__search:focus-within {
  outline: 3px solid var(--color-secondary);
  outline-offset: 2px;
}

.join__list {
  display: flex;
  flex-direction: column;
  gap: 10px;
  margin: 0;
  padding: 0;
  list-style: none;
}

.person {
  display: flex;
  align-items: center;
  gap: 16px;
  width: 100%;
  min-height: 70px;
  padding: 12px 16px;
  border: var(--card-border-width) solid var(--card-border-color);
  border-radius: var(--card-radius);
  background: var(--color-surface);
  box-shadow: var(--card-shadow);
  color: var(--color-text);
  text-align: left;
}

.person--taken {
  background: var(--well-soft);
  box-shadow: inset 0 1px 2px rgba(40, 36, 30, .12);
  color: var(--color-text-muted);
}

.person__avatar {
  display: grid;
  flex: none;
  place-items: center;
  width: 44px;
  height: 44px;
  border-radius: 50%;
  background: var(--well);
  color: #FFFFFF;
  font-size: 1.0625rem;
  font-weight: 700;
}

.person--taken .person__avatar {
  color: var(--color-text-muted);
}

.person__text {
  display: flex;
  flex: 1;
  flex-direction: column;
  min-width: 0;
  overflow-wrap: anywhere;
}

.person__name {
  font-size: 1.125rem;
  font-weight: 600;
  line-height: 1.25;
}

.person--taken .person__name {
  text-decoration: line-through;
}

.person__team {
  color: var(--color-text-muted);
  font-size: 0.9375rem;
}

.person__taken {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  font-size: 0.9375rem;
  font-weight: 600;
  white-space: nowrap;
}

.join__empty,
.join__footer {
  color: var(--color-text-muted);
}

.join__confirm {
  display: flex;
  flex-direction: column;
  gap: 10px;
}
</style>
