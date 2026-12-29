/**
 * Design system : tokens surchargeables par partie.
 *
 * DEFAULT_TOKENS est la source unique du thème par défaut. Chaque clé devient
 * une variable CSS (`color-primary` → `--color-primary`). Un thème de partie ne
 * stocke que les tokens qu'il surcharge ; les autres reprennent la valeur par défaut.
 */

export const DEFAULT_TOKENS = {
  // Couleurs de base
  'color-bg': '#E4E1DA',
  'color-surface': '#FBFAF8',
  'color-text': '#1C1B19',
  'color-text-muted': '#55524C',
  'color-border': '#E7E4DD',
  'color-primary': '#1C1B19',
  'color-on-primary': '#FFFFFF',
  // Repère « à traiter » : points en attente, contour de sélection
  'color-secondary': '#F0561D',
  'color-on-secondary': '#1C1B19',

  // Statuts (fond / texte)
  'status-todo-bg': '#E7E4DD',
  'status-todo-fg': '#A83200',
  'status-pending-bg': '#F6DCCF',
  'status-pending-fg': '#A83200',
  'status-validated-bg': '#FBFAF8',
  'status-validated-fg': '#1C1B19',
  'status-refused-bg': '#F6E4E1',
  'status-refused-fg': '#A3271B',

  // Typographies (nom de famille Google Fonts)
  'font-heading': 'Newsreader',
  'font-body': 'Hanken Grotesk',

  // Cartes mission (« var(…) » : suit automatiquement la couleur de base)
  'card-bg': 'var(--color-surface)',
  'card-bg-image': 'none',
  'card-border-width': '0px',
  'card-border-color': 'var(--color-border)',
  'card-radius': '20px',
  'card-shadow': '0 1px 2px rgba(40,36,30,.10), 0 8px 18px -8px rgba(40,36,30,.24)',

  // Page
  'page-bg-image': 'none',
  'page-bg-size': 'cover',
  'page-bg-repeat': 'no-repeat',
} as const

/** Valeurs par défaut des thèmes d'avant la nouvelle interface (version 1), là où elles diffèrent. */
const FIRST_TOKENS: ThemeTokens = {
  'color-bg': '#F4EFE6',
  'color-surface': '#FFFDF8',
  'color-text': '#1F2A24',
  'color-text-muted': '#5B625D',
  'color-border': '#DED6C7',
  'color-primary': '#C2410C',
  'color-secondary': '#0F5E63',
  'color-on-secondary': '#FFFFFF',
  'status-todo-bg': '#EAE4D8',
  'status-todo-fg': '#4A504C',
  'status-pending-bg': '#FDF0D5',
  'status-pending-fg': '#8A4B08',
  'status-validated-bg': '#DCEBEC',
  'status-validated-fg': '#0B4A4E',
  'status-refused-bg': '#F8E1E4',
  'status-refused-fg': '#9F1239',
  'font-heading': 'Fraunces',
  'font-body': 'Instrument Sans',
  'card-border-width': '1px',
  'card-radius': '16px',
  'card-shadow': 'none',
}

export type TokenName = keyof typeof DEFAULT_TOKENS
export type ThemeTokens = Partial<Record<TokenName, string>>

export interface PreviousTheme {
  tokens: ThemeTokens
  customCss: string
}

/** Thème d'une partie, tel que stocké en base (colonne games.theme). */
export interface GameTheme {
  /** 2 : pensé pour l'interface actuelle. Sinon, couleurs et polices ne s'appliquent plus. */
  version?: 2
  tokens?: ThemeTokens
  /** Thème d'avant la nouvelle interface, gardé en copie pour pouvoir le reprendre. */
  previous?: PreviousTheme
  logoUrl?: string | null
  headerImageUrl?: string | null
}

const FONT_FALLBACKS: Partial<Record<TokenName, string>> = {
  'font-heading': 'Georgia, serif',
  'font-body': 'system-ui, sans-serif',
}

function cssValue(name: TokenName, value: string): string {
  const fallback = FONT_FALLBACKS[name]
  return fallback ? `'${value}', ${fallback}` : value
}

/** Ne garde que les tokens qui diffèrent du thème par défaut (ce qui est stocké en base). */
export function tokenOverrides(tokens: Record<TokenName, string>): ThemeTokens {
  const overrides: ThemeTokens = {}
  for (const name of Object.keys(DEFAULT_TOKENS) as TokenName[]) {
    const value = tokens[name]?.trim()
    if (value && value !== DEFAULT_TOKENS[name]) overrides[name] = value
  }
  return overrides
}

/** Thème complet : valeurs par défaut + surcharges. */
export function resolveTokens(overrides: ThemeTokens = {}): Record<TokenName, string> {
  return { ...DEFAULT_TOKENS, ...overrides }
}

/** Surcharges réellement appliquées aux pages des joueurs. */
export function activeTokens(theme: GameTheme | null | undefined): ThemeTokens {
  return theme?.version === 2 ? theme.tokens ?? {} : {}
}

/** Thème de l'ancienne interface : celui de la partie s'il n'a pas été refait, sinon la copie gardée. */
export function previousTheme(theme: GameTheme | null | undefined, customCss: string | null | undefined): PreviousTheme | null {
  if (theme?.version === 2) return theme.previous ?? null
  const tokens = theme?.tokens ?? {}
  return Object.keys(tokens).length || customCss?.trim() ? { tokens, customCss: customCss ?? '' } : null
}

/** Valeurs complètes d'un thème de l'ancienne interface. */
export function resolvePreviousTokens(previous: PreviousTheme): Record<TokenName, string> {
  return { ...DEFAULT_TOKENS, ...FIRST_TOKENS, ...previous.tokens }
}

/** Neutralise une éventuelle balise </style> dans le CSS personnalisé. */
export function sanitizeCustomCss(css: string | null | undefined): string {
  return (css ?? '').replace(/<\/?style/gi, '')
}

/** Variables CSS à appliquer pour un ensemble de tokens (surcharges uniquement si `tokens` est partiel). */
export function tokensToCssVars(tokens: ThemeTokens): Record<string, string> {
  const vars: Record<string, string> = {}
  for (const [name, value] of Object.entries(tokens) as [TokenName, string | undefined][]) {
    if (value) vars[`--${name}`] = cssValue(name, value)
  }
  return vars
}

/** Bloc `:root { … }` du thème par défaut (ou un autre sélecteur). */
export function defaultTokensCss(selector = ':root'): string {
  const body = Object.entries(tokensToCssVars(DEFAULT_TOKENS))
    .map(([k, v]) => `${k}:${v};`)
    .join('')
  return `${selector}{${body}}`
}

/**
 * Polices Google proposées dans l'éditeur de thème, avec leurs graisses
 * disponibles (Google refuse toute la requête si une graisse n'existe pas).
 */
export const FONT_CATALOG: Record<string, { category: 'serif' | 'sans' | 'display' | 'hand'; weights: number[] }> = {
  'Newsreader': { category: 'serif', weights: [500] },
  'Hanken Grotesk': { category: 'sans', weights: [400, 500, 600, 700] },
  'Fraunces': { category: 'serif', weights: [400, 500, 600, 700, 800] },
  'Instrument Sans': { category: 'sans', weights: [400, 500, 600, 700] },
  'Playfair Display': { category: 'serif', weights: [400, 500, 600, 700, 800] },
  'Merriweather': { category: 'serif', weights: [400, 700] },
  'Lora': { category: 'serif', weights: [400, 500, 600, 700] },
  'Inter': { category: 'sans', weights: [400, 500, 600, 700, 800] },
  'Nunito': { category: 'sans', weights: [400, 500, 600, 700, 800] },
  'Poppins': { category: 'sans', weights: [400, 500, 600, 700, 800] },
  'Work Sans': { category: 'sans', weights: [400, 500, 600, 700, 800] },
  'Baloo 2': { category: 'display', weights: [400, 500, 600, 700, 800] },
  'Bebas Neue': { category: 'display', weights: [400] },
  'Righteous': { category: 'display', weights: [400] },
  'Luckiest Guy': { category: 'display', weights: [400] },
  'Caveat': { category: 'hand', weights: [400, 500, 600, 700] },
  'Permanent Marker': { category: 'hand', weights: [400] },
}

/** URL Google Fonts pour les polices d'un thème qui diffèrent des polices par défaut. */
export function themeFontsHref(tokens: ThemeTokens = {}): string | null {
  const defaults: string[] = [DEFAULT_TOKENS['font-heading'], DEFAULT_TOKENS['font-body']]
  const families = [tokens['font-heading'], tokens['font-body']]
    .filter((f): f is string => !!f && !defaults.includes(f))
  if (!families.length) return null
  const params = [...new Set(families)]
    .map((f) => {
      const name = encodeURIComponent(f).replace(/%20/g, '+')
      const weights = FONT_CATALOG[f]?.weights
      return weights && weights.length > 1 ? `family=${name}:wght@${weights.join(';')}` : `family=${name}`
    })
    .join('&')
  return `https://fonts.googleapis.com/css2?${params}&display=swap`
}
