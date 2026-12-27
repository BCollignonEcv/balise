/** Socle commun aux mises en page du back-office : polices, fond, tokens des aperçus joueurs. */
export function useAdminShell() {
  useHead({
    bodyAttrs: { class: 'is-admin' },
    link: [{
      key: 'admin-fonts',
      rel: 'stylesheet',
      href: 'https://fonts.googleapis.com/css2?family=Hanken+Grotesk:wght@400;500;600;700&family=Newsreader:opsz,wght@6..72,500&display=swap',
    }],
    style: [{ key: 'admin-themed', innerHTML: defaultTokensCss('.admin .themed') }],
  })
}
