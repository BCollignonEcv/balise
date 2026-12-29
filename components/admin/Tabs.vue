<script lang="ts">
/** Dernière place du trait, par barre d'onglets : il repart de là quand l'onglet est une autre page. */
const lastPlace = new Map<string, { left: number; width: number; at: number }>()
</script>

<script setup lang="ts">
import type { RouteLocationRaw } from 'vue-router'

/** Onglets soulignés, sous le titre d'une page. Le trait glisse vers l'onglet choisi. */
const props = defineProps<{
  label: string
  tabs: { label: string; to: RouteLocationRaw; active: boolean; count?: number }[]
  /** Change d'onglet sans ajouter d'étape au bouton Retour. */
  replace?: boolean
}>()

const nav = ref<HTMLElement | null>(null)
const line = ref<{ left: number; width: number } | null>(null)
const moving = ref(false)

function place() {
  const tab = nav.value?.querySelector<HTMLElement>('.tab.is-active')
  if (!tab?.offsetWidth) return
  line.value = { left: tab.offsetLeft, width: tab.offsetWidth }
  lastPlace.set(props.label, { ...line.value, at: Date.now() })
}

watch(() => props.tabs.findIndex(t => t.active), () => {
  moving.value = true
  place()
}, { flush: 'post' })

let observer: ResizeObserver | undefined
onMounted(() => {
  const from = lastPlace.get(props.label)
  // On vient tout juste de l'autre onglet : le trait part de l'ancien.
  if (from && Date.now() - from.at < 1500 && nav.value?.offsetWidth) {
    line.value = { left: from.left, width: from.width }
    requestAnimationFrame(() => requestAnimationFrame(() => {
      moving.value = true
      place()
    }))
  }
  else place()
  // Police chargée, compteur qui apparaît : le trait garde la largeur de l'onglet.
  observer = new ResizeObserver(() => {
    if (!from || moving.value) place()
  })
  nav.value?.querySelectorAll('.tab').forEach(tab => observer!.observe(tab))
})
onBeforeUnmount(() => {
  observer?.disconnect()
  if (line.value) lastPlace.set(props.label, { ...line.value, at: Date.now() })
})
</script>

<template>
  <nav ref="nav" class="tabs" :aria-label="label">
    <NuxtLink v-for="t in tabs" :key="t.label" :to="t.to" :replace="replace" class="tab" :class="{ 'is-active': t.active }" :aria-current="t.active ? 'page' : undefined">
      {{ t.label }}
      <span v-if="t.count" class="tab__count">{{ t.count }}<span class="visually-hidden"> à vérifier</span></span>
    </NuxtLink>
    <span v-if="line" class="tabs__line" :class="{ 'is-moving': moving }" :style="{ width: `${line.width}px`, transform: `translateX(${line.left}px)` }" aria-hidden="true" />
  </nav>
</template>

<style scoped>
.tabs {
  position: relative;
  display: flex;
  gap: 26px;
  border-bottom: 1px solid #C9C3B6;
}

/* À côté du menu latéral : onglets à la hauteur du titre « Missions » */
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

.tabs__line {
  position: absolute;
  bottom: -1px;
  left: 0;
  height: 3px;
  background: var(--color-text);
}

.tabs__line.is-moving {
  transition: transform .34s var(--glide), width .34s var(--glide);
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
</style>
