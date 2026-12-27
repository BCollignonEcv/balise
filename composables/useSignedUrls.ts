import type { MaybeRefOrGetter } from 'vue'

/** Liens temporaires vers des fichiers privés, demandés une seule fois par fichier. */
export function useSignedUrls(paths: MaybeRefOrGetter<string[]>, client: 'player' | 'admin') {
  const supabase = client === 'admin' ? useAdminSupabase() : usePlayerSupabase()
  const urls = ref<Record<string, string>>({})
  const failed = ref(false)

  watch(() => toValue(paths).join('|'), async () => {
    const missing = toValue(paths).filter(p => !urls.value[p])
    if (!missing.length) return
    const { data, error } = await supabase.storage.from(SUBMISSIONS_BUCKET).createSignedUrls(missing, 6 * 60 * 60)
    failed.value = !!error
    if (error) return
    const next = { ...urls.value }
    for (const item of data) if (item.path && item.signedUrl) next[item.path] = item.signedUrl
    urls.value = next
  }, { immediate: true })

  return { urls, failed }
}
