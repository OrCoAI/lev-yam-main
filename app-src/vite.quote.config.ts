import { defineConfig, type Plugin } from 'vite'
import react from '@vitejs/plugin-react'

// The customer's page of a shared quote, served at levyam.com/quote/ — never under /app
// (ADR 0083: /app stays internal, and a deep /app link's first response is 404.html).
// Its own entry and its own build: nothing from the staff app is bundled into it; the
// boundary test in src/modules/quotes/link/ keeps the imports apart.

// The page's Content-Security-Policy, as a meta tag (GitHub Pages sets no headers).
// Build only: the dev server needs inline scripts and a websocket for hot reload.
// The page makes no network call at all, so connect-src is 'none'; a page that fetches
// its quote opens it to that one origin. Nothing inline is allowed, script or style: the
// page has no style attribute and no <style> block, and the one custom property it sets
// (--top-h) goes through the CSSOM, which a policy does not govern.
// Injected as a tag, first in <head>, so it cannot go missing with a placeholder and it
// is in force before any script or stylesheet tag is read.
const CSP =
  "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' data:; " +
  "font-src 'self'; connect-src 'none'; base-uri 'none'; form-action 'none'"

const cspMeta = (): Plugin => ({
  name: 'quote-csp-meta',
  apply: 'build',
  transformIndexHtml: () => [
    { tag: 'meta', attrs: { 'http-equiv': 'Content-Security-Policy', content: CSP }, injectTo: 'head-prepend' },
  ],
})

export default defineConfig({
  root: 'quote',
  base: '/quote/',
  publicDir: '../public', // the brand marks and the self-hosted fonts, shared with the staff app
  plugins: [react(), cspMeta()],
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
})
