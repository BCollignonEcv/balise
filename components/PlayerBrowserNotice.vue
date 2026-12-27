<script setup lang="ts">
import { Check, Copy, TriangleAlert } from '@lucide/vue'

/**
 * Sur iPhone, invite à ouvrir la partie dans Safari quand la page est affichée par une
 * autre application. Rien ne s'affiche ailleurs.
 * Safari ne connaît pas le nom choisi ici : il faudra l'y reprendre.
 */
const props = defineProps<{
  code: string
  /** Le joueur a déjà choisi son nom dans ce navigateur. */
  joined?: boolean
}>()

const browser = embeddedIosBrowser()
const link = computed(() => `${window.location.origin}/j/${props.code}`)
const copied = ref(false)
const copyFailed = ref(false)

async function copy() {
  copied.value = await copyText(link.value)
  copyFailed.value = !copied.value
}
</script>

<template>
  <aside v-if="browser" class="notice">
    <p class="notice__title"><TriangleAlert :size="18" aria-hidden="true" /> Ouvre ce lien dans Safari</p>
    <p v-if="joined">
      L’ajout de photos peut ne pas marcher dans {{ browser }}. Si c’est le cas, ouvre le lien dans Safari
      et appuie sur ton nom pour le reprendre.
    </p>
    <p v-else>
      L’ajout de photos peut ne pas marcher dans {{ browser }}. Avant de choisir ton nom,
      copie le lien, ouvre Safari et colle-le dans la barre d’adresse.
    </p>
    <AppButton variant="outline" block @click="copy">
      <component :is="copied ? Check : Copy" :size="18" aria-hidden="true" />
      {{ copied ? 'Lien copié' : 'Copier le lien' }}
    </AppButton>
    <p v-if="copyFailed" class="notice__link">Copie impossible. Le lien : {{ link }}</p>
  </aside>
</template>

<style scoped>
.notice {
  display: flex;
  flex-direction: column;
  gap: var(--space-3);
  padding: var(--space-4);
  border-radius: var(--radius-md);
  background: var(--status-pending-bg);
  color: var(--status-pending-fg);
}

.notice__title {
  display: flex;
  align-items: center;
  gap: var(--space-2);
  font-weight: 700;
}

.notice__link {
  overflow-wrap: anywhere;
  user-select: all;
}
</style>
