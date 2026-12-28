<script setup lang="ts">
import type { Game } from '~/types/database'

const props = defineProps<{ game: Pick<Game, 'status' | 'starts_at' | 'deadline_at' | 'archived_at'> }>()

const now = ref(Date.now())
let timer: ReturnType<typeof setInterval> | undefined
onMounted(() => (timer = setInterval(() => (now.value = Date.now()), 15_000)))
onBeforeUnmount(() => clearInterval(timer))
// Dates modifiées : l'heure est relue tout de suite
watch(() => props.game, () => (now.value = Date.now()), { deep: true })

const state = computed(() => (props.game.archived_at ? 'archived' : gameState(props.game, now.value)))
</script>

<template>
  <span class="pill" :class="`pill--${state}`">
    <span v-if="state === 'live'" class="pill__dot" aria-hidden="true" />
    {{ state === 'archived' ? 'Archivée' : GAME_STATE_LABELS[state] }}
  </span>
</template>

<style scoped>
.pill {
  display: inline-flex;
  flex: none;
  align-items: center;
  gap: 6px;
  padding: 4px 12px;
  border-radius: var(--radius-pill);
  font-size: 0.8125rem;
  font-weight: 600;
  white-space: nowrap;
}

.pill__dot {
  width: 8px;
  height: 8px;
  border-radius: 50%;
  background: currentColor;
}

.pill--preparing {
  background: var(--status-pending-bg);
  color: var(--status-pending-fg);
}

.pill--live {
  background: var(--admin-live-bg);
  color: var(--admin-live-fg);
}

.pill--upcoming,
.pill--finished,
.pill--archived {
  background: var(--status-todo-bg);
  color: var(--status-todo-fg);
}
</style>
