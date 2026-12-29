<script setup lang="ts">
import type { Participant } from '~/types/database'

const supabase = usePlayerSupabase()
const { game, me } = usePlayerSession()
const { data } = usePlayerGameData()
const { numbers } = usePlayerSessions(useGameClock())

useHead({ title: 'Mon équipe · Jeu de piste' })

/* ---- Membres ---- */
const members = ref<Pick<Participant, 'id' | 'name' | 'claimed_by'>[]>([])
const membersLoading = ref(true)
const membersError = ref<string | null>(null)

onMounted(async () => {
  if (!me.value) return
  const { data: rows, error } = await supabase
    .from('participants')
    .select('id, name, claimed_by')
    .eq('team_id', me.value.team_id)
    .order('name')
  if (error) membersError.value = friendlyError(error)
  else members.value = rows
  membersLoading.value = false
})

/* ---- Score détaillé ---- */
const score = computed(() => teamScore(data.value.missions, data.value.submissions, data.value.adjustments))

/** Points gagnés mission par mission (réponses validées uniquement). */
const breakdown = computed(() =>
  data.value.missions
    .map((mission) => {
      const validated = data.value.submissions.filter(s => s.mission_id === mission.id && validationsOf(s) > 0)
      const count = validated.reduce((sum, s) => sum + validationsOf(s), 0)
      const base = count * mission.base_points
      const bonus = validated.reduce((sum, s) => sum + s.bonus_count * (mission.bonus_points ?? 0), 0)
      const bonusPending = validated.some(s => s.bonus_state === 'pending')
      return { mission, count, base, bonus, total: base + bonus, bonusPending }
    })
    .filter(line => line.count > 0)
    .sort((a, b) => numbers.value.get(a.mission.id)! - numbers.value.get(b.mission.id)!),
)

const signed = (n: number) => (n > 0 ? `+${n}` : String(n))
const initial = (name: string) => name.trim().charAt(0).toUpperCase()
</script>

<template>
  <main v-if="game && me" class="page">
    <div class="page__in page__in--nav arrive team">
      <header class="team__head">
        <span class="team__dot" :style="{ background: me.team_color }" aria-hidden="true" />
        <div>
          <h1 class="team__title">{{ me.team_name }}</h1>
          <p class="muted">Tu joues en tant que {{ me.name }}</p>
        </div>
      </header>

      <section class="card block">
        <h2>Joueurs</h2>
        <p v-if="membersLoading" class="muted">Chargement…</p>
        <p v-else-if="membersError" class="form-error">{{ membersError }}</p>
        <ul v-else class="lines">
          <li v-for="m in members" :key="m.id" class="member">
            <span class="member__avatar" :style="m.claimed_by ? { background: me.team_color } : undefined" :class="{ 'is-off': !m.claimed_by }">{{ initial(m.name) }}</span>
            <span class="member__name">{{ m.name }}<template v-if="m.id === me.id">, toi</template></span>
            <span v-if="!m.claimed_by" class="muted">Pas encore connecté</span>
          </li>
        </ul>
      </section>

      <section class="card block">
        <h2>Détail des points</h2>
        <p v-if="!data.loaded" class="muted">Chargement…</p>
        <p v-else-if="!breakdown.length && !data.adjustments.length" class="muted">Aucun point pour l’instant : à toi de jouer !</p>
        <ul v-else class="lines">
          <li v-for="line in breakdown" :key="line.mission.id" class="line">
            <div class="line__text">
              <p>{{ numbers.get(line.mission.id) }}. {{ line.mission.title }}<template v-if="line.count > 1"> × {{ line.count }}</template></p>
              <p v-if="line.bonus || line.bonusPending" class="line__detail">
                <template v-if="line.bonus">dont {{ line.bonus }} de bonus</template>
                <template v-if="line.bonusPending">{{ line.bonus ? ', ' : '' }}bonus en cours de vérification</template>
              </p>
            </div>
            <strong>{{ line.total }}</strong>
          </li>
          <li v-for="a in data.adjustments" :key="a.id" class="line">
            <div class="line__text">
              <p>{{ a.reason }}</p>
              <p class="line__detail">Ajouté par l’organisateur à {{ formatTime(a.created_at).replace(':', 'h') }}</p>
            </div>
            <strong :class="{ 'is-minus': a.points < 0 }">{{ signed(a.points) }}</strong>
          </li>
          <li class="line line--total"><span>Total</span><strong>{{ score.total }} pts</strong></li>
        </ul>
      </section>
    </div>
  </main>
</template>

<style scoped>
.team {
  padding-top: calc(22px + env(safe-area-inset-top, 0px));
}

.team__head {
  display: flex;
  align-items: center;
  gap: 14px;
}

.team__dot {
  flex: none;
  width: 44px;
  height: 44px;
  border-radius: 50%;
}

.team__title {
  overflow-wrap: anywhere;
  font-size: 2.125rem;
}

.block {
  display: flex;
  flex-direction: column;
  gap: 8px;
  padding: 16px 18px 12px;
}

.block h2 {
  font-size: 1.4375rem;
}

.lines {
  margin: 0;
  padding: 0;
  list-style: none;
}

.lines > li {
  display: flex;
  align-items: center;
  gap: 12px;
  padding: 10px 0;
}

.lines > li + li {
  border-top: 1px solid var(--color-border);
}

.member__avatar {
  display: grid;
  flex: none;
  place-items: center;
  width: 40px;
  height: 40px;
  border-radius: 50%;
  color: #FFFFFF;
  font-weight: 700;
}

.member__avatar.is-off {
  background: var(--color-border);
  color: var(--color-text-muted);
}

.member__name {
  flex: 1;
  min-width: 0;
  overflow-wrap: anywhere;
  font-weight: 600;
}

.line__text {
  flex: 1;
  min-width: 0;
  overflow-wrap: anywhere;
}

.line__detail {
  color: var(--color-text-muted);
  font-size: 0.875rem;
}

.line strong {
  font-size: 1.1875rem;
  white-space: nowrap;
}

.line .is-minus {
  color: var(--status-refused-fg);
}

.line--total {
  justify-content: space-between;
  font-weight: 700;
}
</style>
