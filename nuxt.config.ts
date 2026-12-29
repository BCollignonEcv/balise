// https://nuxt.com/docs/api/configuration/nuxt-config
import { defaultTokensCss } from './utils/theme'

export default defineNuxtConfig({
  compatibilityDate: '2025-07-15',

  // Application 100 % côté navigateur : la session Supabase vit dans le téléphone.
  ssr: false,

  devtools: { enabled: false },

  typescript: { strict: true },

  css: ['~/assets/css/base.css', '~/assets/css/player.css', '~/assets/css/admin.css', '~/assets/css/motion.css'],

  runtimeConfig: {
    public: {
      supabaseUrl: process.env.SUPABASE_URL ?? '',
      supabaseKey: process.env.SUPABASE_KEY ?? '',
    },
  },

  app: {
    head: {
      htmlAttrs: { lang: 'fr' },
      title: 'Balise',
      meta: [
        { name: 'viewport', content: 'width=device-width, initial-scale=1, viewport-fit=cover' },
        { name: 'theme-color', content: '#E4E1DA' },
      ],
      // Thème par défaut (tokens) inscrit dans le HTML : présent partout, page d'erreur comprise.
      style: [{ key: 'default-tokens', innerHTML: defaultTokensCss() }],
      link: [
        { rel: 'icon', type: 'image/svg+xml', href: '/favicon.svg' },
        { rel: 'preconnect', href: 'https://fonts.googleapis.com' },
        { rel: 'preconnect', href: 'https://fonts.gstatic.com', crossorigin: '' },
        {
          rel: 'stylesheet',
          href: 'https://fonts.googleapis.com/css2?family=Hanken+Grotesk:wght@400;500;600;700&family=Newsreader:opsz,wght@6..72,500&display=swap',
        },
      ],
    },
  },
})
