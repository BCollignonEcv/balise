<script setup lang="ts">
import { Check, Trash2 } from '@lucide/vue'
import type { MissionSecret } from '~/types/database'
import type { MissionWithSecret } from '~/composables/useAdminReview'
import type { MissionFormValues, MissionImageChange } from '~/composables/useMissionAdmin'

definePageMeta({ layout: 'partie', key: route => route.path })

const route = useRoute()
const supabase = useAdminSupabase()
const gameId = route.params.id as string
const missionId = route.params.missionId as string
const { scheduleRefresh } = useAdminGame()
const { save, remove } = useMissionAdmin(gameId)
const { sessions, load: loadSessions } = useMissionFormSessions(gameId)

const mission = ref<MissionWithSecret | null>(null)
const secret = ref<MissionSecret | null>(null)
const loading = ref(true)
const loadError = ref<string | null>(null)
const saving = ref(false)
const error = ref<string | null>(null)
/** Change à chaque enregistrement : le formulaire repart des valeurs enregistrées. */
const version = ref(0)
const deleting = ref(false)
const deleteError = ref<string | null>(null)

useHead(() => ({ title: `${mission.value?.title ?? 'Mission'} · Admin Balise` }))

/* ---- Onglets ---- */
const review = useMissionReview(gameId, missionId, () => mission.value?.max_validations ?? 1)
/** Dans l'adresse : conservé en changeant de mission, et accessible par un lien. */
const isReview = computed(() => route.query.onglet === 'correction')
const tabs = computed(() => [
  { label: 'Rédaction', query: {}, active: !isReview.value, count: 0 },
  { label: 'Correction', query: { onglet: 'correction' }, active: isReview.value, count: pending.value },
])
/** Envois à vérifier, toutes équipes confondues : la somme des pastilles des équipes. */
const pending = computed(() => review.submissions.value.reduce((sum, s) => sum + itemsToReview(s), 0))

const listUrl = `/admin/parties/${gameId}/missions`

async function load() {
  const [missionRes, secretRes, sessionsError] = await Promise.all([
    supabase.from('missions').select('*').eq('id', missionId).eq('game_id', gameId).maybeSingle(),
    supabase.from('mission_secrets').select('*').eq('mission_id', missionId).maybeSingle(),
    loadSessions().then(() => null, (e: unknown) => e),
  ])
  if (sessionsError) loadError.value = friendlyError(sessionsError)
  else if (missionRes.error || secretRes.error) loadError.value = friendlyError(missionRes.error ?? secretRes.error)
  else if (!missionRes.data) loadError.value = 'Mission introuvable.'
  else {
    secret.value = secretRes.data as MissionSecret | null
    mission.value = { ...missionRes.data, secret: secret.value } as MissionWithSecret
  }
  loading.value = false
}

async function update(values: MissionFormValues, image: MissionImageChange) {
  saving.value = true
  error.value = null
  try {
    await save(missionId, values, image)
    await load()
    version.value++
    scheduleRefresh()
  }
  catch (e) {
    error.value = friendlyError(e)
  }
  finally {
    saving.value = false
  }
}

async function destroy() {
  if (!mission.value || !window.confirm(`Supprimer la mission « ${mission.value.title} » ?`)) return
  deleting.value = true
  deleteError.value = null
  try {
    await remove(missionId)
    await navigateTo(listUrl, { replace: true })
  }
  catch (e) {
    deleteError.value = friendlyError(e)
  }
  finally {
    deleting.value = false
  }
}

onMounted(load)
</script>

<template>
  <div class="page">
    <AdminTopBar :title="mission?.title ?? 'Mission'" :back="{ to: listUrl, label: 'Missions', phone: true }" />

    <p v-if="loading" class="empty">Chargement…</p>
    <p v-else-if="loadError" class="form-error" role="alert">{{ loadError }}</p>

    <template v-else-if="mission">
      <nav class="tabs" aria-label="Mission">
        <NuxtLink v-for="t in tabs" :key="t.label" :to="{ query: t.query }" replace class="tab" :class="{ 'is-active': t.active }" :aria-current="t.active ? 'page' : undefined">
          {{ t.label }}
          <span v-if="t.count" class="tab__count">{{ t.count }}<span class="visually-hidden"> à vérifier</span></span>
        </NuxtLink>
      </nav>

      <AdminMissionReview v-if="isReview" :mission="mission" :review="review" :initial-team="typeof route.query.equipe === 'string' ? route.query.equipe : null" />
      <!-- Masqué et non retiré : une saisie en cours n'est pas perdue en passant sur Correction -->
      <AdminMissionForm
        v-show="!isReview"
        :key="version"
        :mission="mission"
        :secret="secret"
        :sessions="sessions"
        submit-label="Enregistrer"
        :saving="saving"
        :error="error"
        @submit="update"
      >
        <template #actions>
          <p v-if="version && !saving" class="saved" role="status"><Check :size="16" aria-hidden="true" /> Mission enregistrée</p>
          <AppButton variant="danger" block :loading="deleting" @click="destroy">
            <Trash2 :size="16" aria-hidden="true" /> Supprimer la mission
          </AppButton>
          <p v-if="deleteError" class="form-error" role="alert">{{ deleteError }}</p>
        </template>
      </AdminMissionForm>

    </template>
  </div>
</template>

<style scoped>
.page {
  display: flex;
  flex-direction: column;
  gap: var(--space-4);
  padding: 0 var(--space-4) var(--space-8);
}

.tabs {
  display: flex;
  gap: 26px;
  border-bottom: 1px solid #C9C3B6;
}

/* À côté du menu latéral : onglets à la hauteur de « Partie, Équipes, Thème, Réglages » */
@media (min-width: 900px) {
  .tabs {
    margin-top: -10px;
  }
}

.tab {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  min-height: 46px;
  margin-bottom: -1px;
  border-bottom: 3px solid transparent;
  color: var(--color-text);
  font-weight: 600;
  text-decoration: none;
}

.tab.is-active {
  border-bottom-color: var(--color-text);
}

.tab__count {
  min-width: 26px;
  padding: 3px 7px;
  border-radius: 13px;
  background: var(--admin-todo);
  color: #1C1B19;
  font-size: 0.8125rem;
  text-align: center;
}

.empty {
  padding: var(--space-8) var(--space-4);
  color: var(--color-text-muted);
  text-align: center;
}

.saved {
  display: flex;
  align-items: center;
  gap: var(--space-2);
  font-weight: 600;
}
</style>
