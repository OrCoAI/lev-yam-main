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
 *     policy, placed before the first <script> or <link>;
 *   - it loads exactly one script and one stylesheet, and says noindex;
 *   - no built script contains a way to talk to a network, to keep something in the browser,
 *     the staff app's client, or an analytics tag.
 *
 * Exits 1 with one line per failure.
 */

import { readFileSync, readdirSync, statSync } from 'node:fs'
import { dirname, join, relative, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..')

// The twin of `CSP` in app-src/vite.quote.config.ts — change both together. Kept as a second
// copy on purpose: a check that imported the config's constant would agree with any edit to it.
const EXPECTED_CSP =
  "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' data:; " +
  "font-src 'self'; connect-src 'none'; base-uri 'none'; form-action 'none'"

// What the page's scripts must not contain. The page makes no network call and stores nothing;
// when the link PR gives it one fetch to one function, that token leaves this list in the same PR.
const FORBIDDEN_IN_JS = [
  'fetch(', 'XMLHttpRequest', 'sendBeacon', 'WebSocket', 'EventSource',
  'localStorage', 'sessionStorage',
  'supabase',
  'gtag', 'dataLayer', 'fbq', 'dtrum',
]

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
    if (csp[0].attrs.get('content') !== EXPECTED_CSP) {
      fail(`the Content-Security-Policy is not the expected one\n      found:    ${csp[0].attrs.get('content')}\n      expected: ${EXPECTED_CSP}`)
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
  for (const file of scriptsBuilt) {
    const code = readFileSync(file, 'utf8')
    for (const token of FORBIDDEN_IN_JS) {
      if (code.includes(token)) fail(`${relative(dir, file)} contains "${token}"`)
    }
  }
}

if (failures.length) {
  console.error(`check-quote-build: ${shown} FAILED`)
  for (const f of failures) console.error(`  - ${f}`)
  process.exit(1)
}
console.log(`check-quote-build: ${shown} ok — one CSP meta with the expected policy, one script, one stylesheet, noindex, no network or storage in the bundle`)
