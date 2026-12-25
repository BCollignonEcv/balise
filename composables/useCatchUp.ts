/**
 * Rattrapage après une absence : retour sur l'onglet (téléphone en veille) ou retour du
 * réseau. Le temps réel ne rejoue pas les événements manqués entre-temps, il faut donc
 * recharger. À compléter par un rechargement à chaque (ré)abonnement du canal temps réel.
 */
export function useCatchUp(refresh: () => void) {
  function onVisible() {
    if (document.visibilityState === 'visible') refresh()
  }

  onMounted(() => {
    document.addEventListener('visibilitychange', onVisible)
    window.addEventListener('online', refresh)
  })
  onBeforeUnmount(() => {
    document.removeEventListener('visibilitychange', onVisible)
    window.removeEventListener('online', refresh)
  })
}
