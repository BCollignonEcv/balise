import type { ComputedRef, Ref } from 'vue'
import type { AdminMissionGroup } from '~/composables/useAdminGame'
import type { Mission } from '~/types/database'

/** Déplacer une mission, dans sa section ou vers une autre : souris, doigt ou clavier. */
export function useMissionOrder<T extends Pick<Mission, 'id' | 'title' | 'session_id' | 'is_key'>>(options: {
  gameId: () => string
  missions: Ref<T[]>
  groups: ComputedRef<AdminMissionGroup<T>[]>
  /** Relit l'ordre réellement enregistré, après un échec. */
  reload: () => Promise<unknown>
}) {
  const supabase = useAdminSupabase()
  const { missions, groups } = options
  const saving = ref(false)
  const error = ref<string | null>(null)
  /** Annonce pour les lecteurs d'écran. */
  const announcement = ref('')

  /** Place une mission à l'index donné d'une section, puis enregistre l'ordre complet. */
  async function moveTo(missionId: string, groupKey: string, index: number) {
    const mission = missions.value.find(m => m.id === missionId)
    const target = groups.value.find(g => g.key === groupKey)
    const source = groups.value.find(g => g.missions.some(m => m.id === missionId))
    if (!mission || !target || !source || saving.value) return
    if (target === source && source.missions.findIndex(m => m.id === missionId) === index) return

    const changesGroup = target !== source
    const label = target.session?.label ?? 'Fil rouge'
    const size = target.missions.length + (changesGroup ? 1 : 0)
    if (changesGroup && mission.is_key && mission.session_id && !window.confirm(
      `« ${mission.title} » est la mission clé de sa session. En la déplaçant vers « ${label} », elle ne sera plus mission clé : sa session s’ouvrira alors sans condition.`,
    )) return

    const moved = changesGroup ? { ...mission, session_id: target.session?.id ?? null, is_key: false } : mission
    const next = groups.value.flatMap((g) => {
      const list = g.missions.filter(m => m.id !== missionId)
      if (g === target) list.splice(index, 0, moved)
      return list
    })

    missions.value = next
    saving.value = true
    error.value = null
    let failure: unknown = null
    if (changesGroup) {
      const { error: err } = await supabase
        .from('missions').update({ session_id: moved.session_id, is_key: false }).eq('id', missionId)
      failure = err
    }
    if (!failure) {
      const { error: err } = await supabase.rpc('reorder_missions', { p_game_id: options.gameId(), p_mission_ids: next.map(m => m.id) })
      failure = err
    }
    if (failure) {
      await options.reload()
      error.value = friendlyError(failure)
    }
    else announcement.value = `« ${mission.title} » : ${label}, position ${index + 1} sur ${size}`
    saving.value = false
  }

  /** D'un cran vers le haut (-1) ou le bas (1) ; en bout de section, passe à la section voisine. */
  async function moveBy(missionId: string, delta: -1 | 1): Promise<boolean> {
    const g = groups.value.findIndex(x => x.missions.some(m => m.id === missionId))
    const group = groups.value[g]
    if (!group || saving.value) return false
    const index = group.missions.findIndex(m => m.id === missionId) + delta
    const neighbour = groups.value[g + delta]
    if (index >= 0 && index < group.missions.length) await moveTo(missionId, group.key, index)
    else if (neighbour) await moveTo(missionId, neighbour.key, delta < 0 ? neighbour.missions.length : 0)
    else return false
    await nextTick()
    return true
  }

  return { saving, error, announcement, moveTo, moveBy }
}
