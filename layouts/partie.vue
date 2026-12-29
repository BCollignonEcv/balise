<script setup lang="ts">
/** Pages d'une partie du back-office : menu latéral sur ordinateur, barre en bas sur téléphone. */
useAdminShell()

const route = useRoute()
const { start, stop, scheduleRefresh } = useAdminGame()

// Gardé en mémoire : pendant la sortie vers une autre page, l'adresse n'a déjà plus d'id.
const gameId = ref('')
watch(() => route.params.id, (id) => {
  if (typeof id !== 'string' || !id) return
  gameId.value = id
  start(id)
}, { immediate: true })

// En changeant de page, on relit le menu : les suppressions ne sont pas toutes signalées en direct.
watch(() => route.path, scheduleRefresh)
useCatchUp(scheduleRefresh)
onBeforeUnmount(stop)
</script>

<template>
  <div class="admin shell">
    <a href="#contenu" class="shell__skip">Aller au contenu</a>
    <header class="shell__phone-top">
      <AdminBrand :to="`/admin/parties/${gameId}`" />
      <NuxtLink to="/admin" class="shell__all">Mes parties</NuxtLink>
    </header>
    <aside class="shell__menu"><AdminGameMenu :game-id="gameId" /></aside>
    <main id="contenu" class="shell__main" tabindex="-1"><slot /></main>
    <AdminPhoneBar class="shell__bar" :game-id="gameId" />
  </div>
</template>

<style scoped>
.shell {
  min-height: 100dvh;
  background: var(--color-bg);
  color: var(--color-text);
  font-family: var(--font-body);
}

.shell__main {
  min-width: 0;
  padding-bottom: calc(76px + env(safe-area-inset-bottom, 0px));
  outline: none;
}

.shell__menu {
  display: none;
}

.shell__phone-top {
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 6px var(--space-4) 0;
}

.shell__all {
  display: inline-flex;
  align-items: center;
  min-height: var(--tap-min);
  color: var(--color-text-muted);
  font-size: 0.875rem;
}

.shell__skip {
  position: fixed;
  top: 8px;
  left: 8px;
  z-index: 50;
  padding: 12px 16px;
  border-radius: var(--radius-md);
  background: var(--color-text);
  color: #FFFFFF;
  transform: translateY(-200%);
}

.shell__skip:focus {
  transform: none;
}

@media (min-width: 900px) {
  .shell {
    display: grid;
    grid-template-columns: 296px minmax(0, 1fr);
  }

  .shell__phone-top,
  .shell__bar {
    display: none;
  }

  /* Liste longue : le menu défile de son côté, la place de la barre est toujours réservée */
  .shell__menu {
    position: sticky;
    top: 0;
    display: block;
    height: 100dvh;
    overflow-y: scroll;
  }

  .shell__main {
    padding: 12px 18px 32px 8px;
  }
}
</style>
