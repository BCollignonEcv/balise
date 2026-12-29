<script setup lang="ts">
import { Check, Image, LayoutGrid, Maximize2, Trash2 } from '@lucide/vue'
import type { MissionSecret } from '~/types/database'
import type { MissionWithSecret } from '~/composables/useAdminReview'
import type { MissionFormValues, MissionImageChange } from '~/composables/useMissionAdmin'

definePageMeta({ layout: 'partie', key: route => route.path })

const route = useRoute()
const supabase = useAdminSupabase()
const gameId = route.params.id as string
const missionId = route.params.missionId as string
const { numbers, scheduleRefresh } = useAdminGame()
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
const review = useMissionReview(gameId, missionId, () => mission.value ?? { max_validations: 1, answer_types: [], answer_rule: 'any' })
/** Dans l'adresse : conservé en changeant de mission, et accessible par un lien. */
const isReview = computed(() => route.query.onglet === 'correction')
const tabs = computed(() => [
  { label: 'Rédaction', to: { query: {} }, active: !isReview.value, count: 0 },
  { label: 'Correction', to: { query: { onglet: 'correction' } }, active: isReview.value, count: pending.value },
])
/** Envois à vérifier, toutes équipes confondues : la somme des pastilles des équipes. */
const pending = computed(() => review.submissions.value.reduce((sum, s) => sum + itemsToReview(s), 0))

/* ---- Façon de corriger, gardée d'une fois sur l'autre ---- */
const MODES = [
  { value: 'single', label: 'Image par image', icon: Image },
  { value: 'batch', label: 'Par sélection', icon: LayoutGrid },
] as const
/** « En grand » ouvre la vue agrandie par-dessus ; en la fermant, on retrouve sa façon de corriger. */
const reviewTab = ref<{ openLarge: () => void } | null>(null)
const MODE_KEY = 'balise-correction'
const mode = ref<'single' | 'batch'>(localStorage.getItem(MODE_KEY) === 'batch' ? 'batch' : 'single')
function setMode(value: 'single' | 'batch') {
  mode.value = value
  localStorage.setItem(MODE_KEY, value)
}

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
    // Base pas encore à jour (migration 0023) : on n'envoie pas les colonnes qu'elle n'a pas.
    const { answer_rule, answer_format, ...rest } = values
    const known = mission.value && 'answer_rule' in mission.value
    await save(missionId, known || answer_rule === 'all' || answer_format === 'number' ? values : rest as MissionFormValues, image)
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
    <AdminTopBar :title="mission?.title ?? 'Mission'" :number="numbers.get(missionId)" :back="{ to: listUrl, label: 'Missions', phone: true }">
      <template v-if="mission && isReview" #aside>
        <div class="mode" role="group" aria-label="Façon de corriger">
          <button v-for="m in MODES" :key="m.value" type="button" class="mode__btn" :aria-pressed="mode === m.value" @click="setMode(m.value)">
            <component :is="m.icon" :size="18" aria-hidden="true" /> {{ m.label }}
          </button>
          <button type="button" class="mode__btn" :disabled="!review.submissions.value.length" @click="reviewTab?.openLarge()">
            <Maximize2 :size="17" aria-hidden="true" /> En grand
          </button>
        </div>
      </template>
    </AdminTopBar>

    <p v-if="loading" class="empty">Chargement…</p>
    <p v-else-if="loadError" class="form-error" role="alert">{{ loadError }}</p>

    <template v-else-if="mission">
      <AdminTabs label="Mission" :tabs="tabs" replace />

      <AdminMissionReview v-if="isReview" ref="reviewTab" :mode="mode" :mission="mission" :review="review" :initial-team="typeof route.query.equipe === 'string' ? route.query.equipe : null" />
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
          <AdminActionButton variant="danger" :icon="Trash2" :loading="deleting" @click="destroy">Supprimer la mission</AdminActionButton>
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

.mode {
  display: flex;
  gap: 4px;
  padding: 5px;
  border-radius: 17px;
  background: var(--admin-tabs-bg);
}

/* Ne pousse pas les onglets, alignés sur le menu latéral */
@media (min-width: 900px) {
  .mode {
    margin-block: -8px;
  }
}

.mode__btn {
  display: flex;
  align-items: center;
  gap: 8px;
  height: 40px;
  padding: 0 15px;
  border: none;
  border-radius: 12px;
  background: transparent;
  color: var(--color-text);
  font-size: 0.9375rem;
  font-weight: 600;
  white-space: nowrap;
}

.mode__btn:hover:not(:disabled) {
  background: #E4E1DA;
}

.mode__btn:disabled {
  opacity: 0.45;
}

@media (max-width: 480px) {
  .mode__btn {
    gap: 6px;
    padding: 0 9px;
    font-size: 0.8125rem;
  }

  .mode__btn :deep(svg) {
    width: 15px;
  }
}

.mode__btn[aria-pressed='true'] {
  background: var(--color-surface);
  box-shadow: 0 1px 3px rgba(40, 36, 30, .24);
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
