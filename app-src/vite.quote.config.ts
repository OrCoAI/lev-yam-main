import { defineConfig, loadEnv, type Plugin } from 'vite'
import react from '@vitejs/plugin-react'

// The customer's page of a shared quote, served at levyam.com/quote/ — never under /app
// (ADR 0083: /app stays internal, and a deep /app link's first response is 404.html).
// Its own entry and its own build: nothing from the staff app is bundled into it; the
// boundary test in src/modules/quotes/link/ keeps the imports apart.

// app-src/: the staff app's .env files serve this build too (the root below is quote/)
const APP_DIR = decodeURIComponent(new URL('.', import.meta.url).pathname)

/** The one origin the page may call: this tier's Supabase project, where the quote-link function
 *  runs. A build without it would be a page that can open no quote, so it fails instead. */
function supabaseOrigin(mode: string): string {
  // loadEnv reads the .env files and the environment, the environment first (as CI and the deploy set it)
  const raw = loadEnv(mode, APP_DIR, 'VITE_').VITE_SUPABASE_URL
  if (!raw) throw new Error('vite.quote.config: VITE_SUPABASE_URL is not set — the quote page needs its tier\'s Supabase URL')
  const url = new URL(raw)
  if (url.protocol !== 'https:' && !['localhost', '127.0.0.1'].includes(url.hostname)) {
    throw new Error('vite.quote.config: VITE_SUPABASE_URL must be https (or a local stack)')
  }
  return url.origin
}

// The page's Content-Security-Policy, as a meta tag (GitHub Pages sets no headers).
// Build only: the dev server needs inline scripts and a websocket for hot reload, so the
// page's policy is checked against `vite preview` (npm run preview:quote).
// connect-src is the one origin above, exact: the page's single call goes to the quote-link
// function there. Nothing inline is allowed, script or style: the page has no style attribute
// and no <style> block, and the one custom property it sets (--top-h) goes through the CSSOM,
// which a policy does not govern.
// Injected as a tag, first in <head>, so it cannot go missing with a placeholder and it
// is in force before any script or stylesheet tag is read.
// scripts/check-quote-build.mjs holds its own copy of this policy — change both together.
const csp = (origin: string) =>
  "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' data:; " +
  `font-src 'self'; connect-src ${origin}; base-uri 'none'; form-action 'none'`

const cspMeta = (origin: string): Plugin => ({
  name: 'quote-csp-meta',
  apply: 'build',
  transformIndexHtml: () => [
    { tag: 'meta', attrs: { 'http-equiv': 'Content-Security-Policy', content: csp(origin) }, injectTo: 'head-prepend' },
  ],
})

export default defineConfig(({ command, mode }) => ({
  root: 'quote',
  base: '/quote/',
  envDir: APP_DIR,
  publicDir: '../public', // the brand marks and the self-hosted fonts, shared with the staff app
  plugins: [react(), ...(command === 'build' ? [cspMeta(supabaseOrigin(mode))] : [])],
  build: {
    outDir: '../dist-quote',
    emptyOutDir: true,
    modulePreload: { polyfill: false }, // one script and no dynamic import: nothing to preload, and the polyfill carries a fetch()
  },
  server: {
    port: 5174,
    strictPort: true, // the documented address, or an error: never a silent move to another port
    fs: { allow: ['..'] }, // the entry imports ../src
  },
  // the built page with its policy, on the origin the quote-link function allows locally
  preview: { port: 4174, strictPort: true },
}))
