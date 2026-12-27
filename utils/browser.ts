/** iPhone et iPad (un iPad récent se présente comme un Mac, mais avec un écran tactile). */
export function isIos(): boolean {
  return /iPhone|iPad|iPod/.test(navigator.userAgent)
    || (/Macintosh/.test(navigator.userAgent) && navigator.maxTouchPoints > 1)
}

/** Applications dont le navigateur intégré se reconnaît à sa signature. */
const EMBEDDED_BROWSERS: [RegExp, string][] = [
  [/Qwant/i, 'Qwant'],
  [/WhatsApp/i, 'WhatsApp'],
  [/Instagram/i, 'Instagram'],
  [/Messenger/i, 'Messenger'],
  [/FBAN|FBAV|FB_IAB/, 'Facebook'],
  [/Snapchat/i, 'Snapchat'],
  [/musical_ly|BytedanceWebview|TikTok/i, 'TikTok'],
]

/**
 * Sur iPhone, nom de l'application qui affiche la page si ce n'est pas un vrai navigateur
 * (ou si on le sait peu fiable pour l'ajout de photos). Null dans Safari, Chrome, Firefox…
 * Certaines applications se présentent exactement comme Safari : elles ne sont pas repérables.
 */
export function embeddedIosBrowser(): string | null {
  if (!isIos()) return null
  const known = EMBEDDED_BROWSERS.find(([pattern]) => pattern.test(navigator.userAgent))
  if (known) return known[1]
  // Une page affichée dans une application n'annonce pas « Safari/ »… tout comme un site
  // ajouté à l'écran d'accueil, qui lui fonctionne normalement.
  const installed = (navigator as Navigator & { standalone?: boolean }).standalone === true
  return !installed && !/Safari\//.test(navigator.userAgent) ? 'cette application' : null
}
