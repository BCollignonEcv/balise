<script setup lang="ts">
definePageMeta({ layout: 'game' })
useHead({ title: 'Rejoindre une partie · Balise' })

const code = ref('')
const normalizedCode = computed(() => code.value.trim().toUpperCase().replace(/\s+/g, ''))

function join() {
  if (!normalizedCode.value) return
  navigateTo(`/j/${encodeURIComponent(normalizedCode.value)}`)
}
</script>

<template>
  <main class="home">
    <p class="home__logo"><span class="home__dot" aria-hidden="true" /> Balise</p>

    <h1 class="home__title">Jeu de piste</h1>
    <p class="home__lead">Saisis le code de la partie donné par l'organisateur.</p>

    <form class="home__form" @submit.prevent="join">
      <label for="code" class="home__label">Code de la partie</label>
      <input
        id="code"
        v-model="code"
        class="home__input"
        type="text"
        inputmode="text"
        autocapitalize="characters"
        autocomplete="off"
        spellcheck="false"
        placeholder="Ex. : TRAQUE24"
      >
      <AppButton type="submit" size="lg" block :disabled="!normalizedCode">Rejoindre</AppButton>
    </form>
  </main>
</template>

<style scoped>
.home {
  display: flex;
  flex-direction: column;
  max-width: 480px;
  margin: 0 auto;
  padding: 15vh var(--space-5) var(--space-8);
}

.home__logo {
  display: flex;
  align-items: center;
  gap: 9px;
  margin-bottom: var(--space-5);
  font-family: var(--font-heading);
  font-size: 1.5rem;
  font-weight: 500;
  letter-spacing: -.015em;
}

.home__dot {
  width: 14px;
  height: 14px;
  border-radius: 50%;
  background: var(--color-secondary);
}

.home__title {
  font-size: 2.5rem;
}

.home__lead {
  margin-top: var(--space-2);
  color: var(--color-text-muted);
  font-size: 1.125rem;
}

.home__form {
  display: flex;
  flex-direction: column;
  gap: var(--space-3);
  margin-top: var(--space-8);
}

.home__label {
  font-weight: 600;
}

.home__input {
  min-height: 56px;
  padding: 0 var(--space-4);
  border: 1px solid var(--control-line);
  border-radius: 17px;
  background: #FFFFFF;
  font-size: 1.25rem;
  font-weight: 600;
  letter-spacing: 0.08em;
  text-transform: uppercase;
}

.home__input::placeholder {
  color: var(--color-text-muted);
  font-weight: 400;
  letter-spacing: normal;
  text-transform: none;
}
</style>
