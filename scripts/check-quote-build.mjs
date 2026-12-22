#!/usr/bin/env node
/**
 * Checks the built customer quote page (ADR 0083) before it can be deployed.
 *
 *   node scripts/check-quote-build.mjs            # checks app-src/dist-quote/
 *   node scripts/check-quote-build.mjs <dir>      # checks another copy of the build
 *
 * Run by `npm run build` in app-src, right after the quote build, so local, CI, staging and
 * production builds all pass through it. The page's protections are things a build can lose
 * without any test noticing — the CSP is a meta tag written by a Vite plugin, "no network call"
 * is a property of the bundle — so they are asserted on the files that will be served:
 *
 *   - index.html carries exactly one Content-Security-Policy meta, with exactly the expected
 *     policy, placed before the first <script> or <link>. Its connect-src is one origin, the
 *     tier's Supabase project; where the build's environment names it (CI, staging and
 *     production builds), it must be exactly that origin;
 *   - it loads exactly one script and one stylesheet, and says noindex;
 *   - the built script makes one network call, to the quote-link function, and holds no other
 *     way to talk to a network, to keep something in the browser, the staff app's client, an
 *     analytics tag, or the made-up demo quote (a built page has no demo).
 *
 * Exits 1 with one line per failure.
 */

import { readFileSync, readdirSync, statSync } from 'node:fs'
import { dirname, join, relative, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..')

// The twin of `csp` in app-src/vite.quote.config.ts — change both together. Kept as a second
// copy on purpose: a check that imported the config's function would agree with any edit to it.
const expectedCsp = (origin) =>
  "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' data:; " +
  `font-src 'self'; connect-src ${origin}; base-uri 'none'; form-action 'none'`

// one origin: https on a public host, or plain http on this machine (the local stack)
const ORIGIN = /^(https:\/\/[a-z0-9-]+(\.[a-z0-9-]+)+|http:\/\/(localhost|127\.0\.0\.1)(:\d+)?)$/
const envOrigin = process.env.VITE_SUPABASE_URL ? new URL(process.env.VITE_SUPABASE_URL).origin : null

// What the page's scripts must not contain. It stores nothing and makes one call — `fetch(` is
// counted below, not listed — and the staff app's Supabase client never reaches it.
const FORBIDDEN_IN_JS = [
  'XMLHttpRequest', 'sendBeacon', 'WebSocket', 'EventSource',
  'localStorage', 'sessionStorage',
  '@supabase', 'createClient', 'GoTrueClient', 'PostgrestClient', 'RealtimeClient',
  'gtag', 'dataLayer', 'fbq', 'dtrum',
  // the demo (link/demo.ts) is the dev server's alone
  'LY-DEMO', 'demo-contract', 'חברת הדגמה',
]
const FUNCTION_PATH = '/functions/v1/quote-link'

const dir = process.argv[2] ? resolve(process.argv[2]) : join(ROOT, 'app-src', 'dist-quote')
const shown = relative(process.cwd(), dir) || '.'
const failures = []
const fail = (msg) => failures.push(msg)

const decode = (s) => s.replace(/&#39;|&apos;/g, "'").replace(/&quot;/g, '"').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&')

/** A tag's attributes by lower-case name, values entity-decoded. */
function attributes(tag) {
  const attrs = new Map()
  const inner = tag.replace(/^<\s*[^\s>/]+/, '').replace(/\/?>$/, '')
  for (const m of inner.matchAll(/([^\s"'<>/=]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+)))?/g)) {
    attrs.set(m[1].toLowerCase(), decode(m[2] ?? m[3] ?? m[4] ?? ''))
  }
  return attrs
}

function filesUnder(root) {
  const out = []
  for (const name of readdirSync(root)) {
    const path = join(root, name)
    if (statSync(path).isDirectory()) out.push(...filesUnder(path))
    else out.push(path)
  }
  return out
}

let html = null
try {
  html = readFileSync(join(dir, 'index.html'), 'utf8')
} catch {
  fail(`${shown}/index.html is missing — build the quote page first (npm run build in app-src)`)
}

if (html !== null) {
  const body = html.replace(/<!--[\s\S]*?-->/g, '')
  const tags = (name) => [...body.matchAll(new RegExp(`<${name}\\b[^>]*>`, 'gi'))].map((m) => ({ at: m.index, attrs: attributes(m[0]) }))

  const metas = tags('meta')
  const csp = metas.filter((m) => (m.attrs.get('http-equiv') ?? '').toLowerCase() === 'content-security-policy')
  if (csp.length !== 1) {
    fail(`index.html has ${csp.length} Content-Security-Policy meta tags, expected exactly one`)
  } else {
    const found = csp[0].attrs.get('content') ?? ''
    const origin = /connect-src (\S+);/.exec(found)?.[1] ?? ''
    if (!ORIGIN.test(origin)) fail(`the policy's connect-src is not one origin: ${JSON.stringify(origin)}`)
    else if (envOrigin && origin !== envOrigin) fail(`the policy's connect-src is ${origin}, but this build's VITE_SUPABASE_URL is ${envOrigin}`)
    if (found !== expectedCsp(origin)) {
      fail(`the Content-Security-Policy is not the expected one\n      found:    ${found}\n      expected: ${expectedCsp(origin)}`)
    }
    const firstLoad = Math.min(...[...tags('script'), ...tags('link')].map((t) => t.at), Infinity)
    if (csp[0].at > firstLoad) fail('the Content-Security-Policy meta comes after a <script> or <link>: it must be in force before anything loads')
  }
  if (metas.some((m) => (m.attrs.get('http-equiv') ?? '').toLowerCase() === 'refresh')) fail('index.html has a <meta http-equiv="refresh">')

  const scripts = tags('script')
  if (scripts.length !== 1) fail(`index.html has ${scripts.length} <script> tags, expected exactly one`)
  for (const s of scripts) {
    if (s.attrs.get('type') !== 'module' || !s.attrs.get('src')) fail('the <script> in index.html is not a module with a src (an inline script would be refused by the policy anyway)')
  }
  const sheets = tags('link').filter((l) => /\bstylesheet\b/i.test(l.attrs.get('rel') ?? ''))
  if (sheets.length !== 1) fail(`index.html has ${sheets.length} stylesheet links, expected exactly one`)
  if (/<style\b/i.test(body)) fail('index.html has an inline <style> block')

  const robots = metas.filter((m) => m.attrs.get('name') === 'robots').map((m) => m.attrs.get('content') ?? '')
  if (robots.length !== 1 || !/\bnoindex\b/.test(robots[0])) fail(`index.html must carry one robots meta with noindex (found ${JSON.stringify(robots)})`)

  const scriptsBuilt = filesUnder(dir).filter((f) => /\.(m?js|cjs)$/.test(f))
  if (scriptsBuilt.length === 0) fail(`no built script under ${shown}`)
  let fetches = 0
  let endpoint = false
  for (const file of scriptsBuilt) {
    const code = readFileSync(file, 'utf8')
    for (const token of FORBIDDEN_IN_JS) {
      if (code.includes(token)) fail(`${relative(dir, file)} contains "${token}"`)
    }
    fetches += code.split('fetch(').length - 1
    endpoint ||= code.includes(FUNCTION_PATH)
  }
  if (fetches !== 1) fail(`the built scripts call fetch( ${fetches} times, expected exactly once (net.ts)`)
  if (!endpoint) fail(`the built scripts do not name ${FUNCTION_PATH}`)
}

if (failures.length) {
  console.error(`check-quote-build: ${shown} FAILED`)
  for (const f of failures) console.error(`  - ${f}`)
  process.exit(1)
}
console.log(`check-quote-build: ${shown} ok — one CSP meta with the expected policy${envOrigin ? ' (connect-src = VITE_SUPABASE_URL)' : ''}, one script, one stylesheet, noindex, one call to the quote-link function, no storage, no demo`)
