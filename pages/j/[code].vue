<script setup lang="ts">
import type { RealtimeChannel } from '@supabase/supabase-js'

/**
 * Racine des pages participant d'une partie (/j/CODE/…).
 * Charge la partie, applique son thème, redirige selon que cet appareil a
 * déjà choisi un nom, et réagit en direct à une réinitialisation par l'admin.
 */
definePageMeta({
  layout: 'game',
  // Un code saisi en minuscules est remis en majuscules en rejoignant : même partie, donc même
  // page. Sinon elle serait recréée, et l'ancienne couperait en partant les données en direct.
  key: route => `/j/${String((route.params as { code?: string }).code ?? '').toUpperCase()}`,
})

const route = useRoute()
const supabase = usePlayerSupabase()
const { state, game, me, load, setNotice } = usePlayerSession()
const gameData = usePlayerGameData()
const leaderboard = useLeaderboard()

const code = computed(() => String(route.params.code ?? '').toUpperCase())
const isJoinPage = computed(() => route.name === 'j-code')
const ready = ref(false)

/* ---- Navigation : la barre reste en place, la page arrive du côté où l'on va ---- */
const TABS = ['j-code-missions', 'j-code-classement', 'j-code-equipe']
const tabIndex = computed(() => TABS.indexOf(String(route.name)))
const move = ref<Record<string, string>>({})
const stopMoving = useRouter().beforeEach((to, from) => {
  const [next, last] = [TABS.indexOf(String(to.name)), TABS.indexOf(String(from.name))]
  if (next >= 0 && last >= 0) move.value = { '--from-x': next > last ? '28px' : '-28px', '--from-y': '0px' }
  // Ouvrir une mission monte, en revenir redescend.
  else move.value = { '--from-x': '0px', '--from-y': next < 0 ? '22px' : '-14px' }
})
onBeforeUnmount(stopMoving)

useHead(() => ({
  title: game.value ? `${game.value.name} · Jeu de piste` : 'Jeu de piste',
  // CSS personnalisé de la partie : uniquement sur les pages participant (retiré en quittant)
  style: game.value?.custom_css && game.value.theme?.version === 2
    ? [{ key: 'game-custom-css', innerHTML: sanitizeCustomCss(game.value.custom_css) }]
    : [],
}))

/** Change d'écran ; si la page ne se charge pas (réseau, nouvelle version en ligne), recharge tout. */
async function go(path: string) {
  try {
    await navigateTo(path, { replace: true })
  }
  catch {
    window.location.replace(path)
  }
}

/** Envoie l'appareil au bon écran selon qu'il a déjà choisi un nom. */
function guard() {
  if (!game.value) return
  if (!me.value && !isJoinPage.value) go(`/j/${code.value}`)
  else if (me.value && isJoinPage.value) go(`/j/${code.value}/missions`)
}

/* ---- Réinitialisation en direct ---- */
let channel: RealtimeChannel | null = null

function subscribe(gameId: string) {
  if (channel) supabase.removeChannel(channel)
  channel = supabase
    .channel(`game:${gameId}`)
    .on('broadcast', { event: 'participant_released' }, async ({ payload }) => {
      if (me.value && payload?.participant_id === me.value.id) {
        setNotice(payload.taken_over
          ? 'Ton nom vient d’être repris sur un autre appareil. Si ce n’était pas toi, appuie dessus pour le reprendre ici.'
          : 'L’organisateur a réinitialisé ton nom. Choisis-le à nouveau pour continuer.')
      }
      await load(code.value, { silent: true })
    })
    // Une validation ou un ajustement a changé les scores : on recharge le classement.
    .on('broadcast', { event: 'scores_changed' }, () => {
      if (me.value) leaderboard.refresh()
    })
    // Session ajoutée, décalée, renommée ou supprimée par l'organisateur
    .on('broadcast', { event: 'sessions_changed' }, () => {
      if (me.value) gameData.refresh()
    })
    // Date limite prolongée, partie terminée… (reçu uniquement une fois membre de la partie)
    .on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'games', filter: `id=eq.${gameId}` }, () => {
      load(code.value, { silent: true })
    })
    // Aussi rappelé après chaque reconnexion : les événements manqués ne sont pas rejoués.
    .subscribe((status) => {
      if (status !== 'SUBSCRIBED') return
      load(code.value, { silent: true })
      leaderboard.refresh()
    })
}

/* Au retour sur l'onglet ou du réseau : vérifie que la session est toujours valide et recharge tout. */
useCatchUp(() => {
  load(code.value, { silent: true })
  gameData.refresh()
  leaderboard.refresh()
})

/*
 * Ouverture d'une session : aucune ligne ne change en base à ce moment-là, le temps réel
 * ne prévient donc pas. On recharge les missions quand l'horloge (calée sur le serveur)
 * passe l'heure d'ouverture, avec une petite marge pour l'écart d'horloge estimé.
 * Même chose à la fermeture d'une session que l'équipe n'a jamais débloquée.
 */
const clock = useGameClock()
const { isSplit, stateOf, stepLabel } = usePlayerSessions(clock)
const sessionNotice = useSessionOpenedNotice()
/** Sessions ouvertes ou terminées (selon l'horloge) dont on n'a encore que l'aperçu des missions. */
const sessionsToReveal = computed(() => {
  if (!isSplit.value) return []
  const { sessions, upcoming } = gameData.data.value
  return sessions.filter(s => ['open', 'closed'].includes(stateOf(s)) && upcoming.some(m => m.session_id === s.id))
})
let revealTimer: ReturnType<typeof setTimeout> | undefined
let revealAttempts = 0
// Rejoué aussi après chaque rechargement (nouvel aperçu) : si le serveur n'a pas encore
// ouvert la session (écart d'horloge d'une ou deux secondes), on réessaie un peu plus tard.
watch(
  [() => sessionsToReveal.value.map(s => s.id).join(','), () => gameData.data.value.upcoming],
  ([ids], [previousIds]) => {
    clearTimeout(revealTimer)
    if (!ids) {
      revealAttempts = 0
      return
    }
    const opened = sessionsToReveal.value.filter(s => stateOf(s) === 'open')
    if (ids !== previousIds && opened.length) {
      sessionNotice.value = `${opened.map(stepLabel).join(', ')} : de nouvelles missions sont disponibles !`
    }
    if (revealAttempts < 5) {
      revealTimer = setTimeout(() => {
        revealAttempts++
        gameData.refresh()
      }, 1500 * (revealAttempts + 1))
    }
  },
)

/* Missions, soumissions de l'équipe et classement : chargés dès que le participant est identifié. */
watch([() => game.value?.id, () => me.value?.team_id], ([gameId, teamId]) => {
  if (gameId && teamId) {
    gameData.start(gameId, teamId)
    leaderboard.load(gameId)
  }
  else gameData.stop()
}, { immediate: true })

onMounted(async () => {
  await load(code.value)
  ready.value = true
  guard()
  if (game.value) subscribe(game.value.id)
})

onBeforeUnmount(() => {
  if (channel) supabase.removeChannel(channel)
  clearTimeout(revealTimer)
  gameData.stop()
})

watch([me, () => route.name], guard)
watch(() => game.value?.id, (id, previous) => {
  if (id && previous && id !== previous) subscribe(id)
})
</script>

<template>
  <PlayerOfflineBanner />

  <div v-if="!ready || state.loading" class="screen">
    <p class="muted">Chargement…</p>
  </div>

  <div v-else-if="state.error" class="screen">
    <h1 class="screen__title">Connexion impossible</h1>
    <p class="muted">{{ state.error }}</p>
    <AppButton variant="outline" @click="load(code)">Réessayer</AppButton>
  </div>

  <div v-else-if="state.info?.error" class="screen">
    <template v-if="state.info.error === 'not_open'">
      <h1 class="screen__title">{{ state.info.name }}</h1>
      <p class="muted">Cette partie n’est pas encore ouverte. Reviens un peu plus tard !</p>
      <AppButton variant="outline" @click="load(code)">Actualiser</AppButton>
    </template>
    <template v-else>
      <h1 class="screen__title">Partie introuvable</h1>
      <p class="muted">Aucune partie ne correspond au code <strong>{{ code }}</strong>. Vérifie-le auprès de l’organisateur.</p>
      <AppButton to="/" variant="outline">Saisir un autre code</AppButton>
    </template>
  </div>

  <template v-else>
    <div class="stage" :style="move"><NuxtPage /></div>
    <PlayerTabBar v-if="me && tabIndex >= 0" :code="code" :index="tabIndex" />
  </template>
</template>

<style scoped>
/* La page qui arrive de côté ne doit pas élargir l’écran : la barre du bas se décalerait avec lui */
.stage {
  overflow-x: hidden;
  overflow-x: clip;
}

.screen {
  display: flex;
  flex-direction: column;
  align-items: flex-start;
  gap: var(--space-4);
  max-width: 480px;
  margin: 0 auto;
  padding: 15vh var(--space-5) var(--space-8);
}

.screen__title {
  font-size: 2rem;
}

.muted {
  color: var(--color-text-muted);
  font-size: 1.0625rem;
}
</style>
