// ADR 0083 §8: the customer's page imports nothing from the staff client. This reads every
// file under link/ — code and stylesheets, comments set aside and checked on their own — and fails on an import of
// lib/supabase, lib/auth, anything under shell/, or the Supabase SDK; and, more strictly, on
// anything that reaches out of this folder other than React itself: an import, an
// `import.meta.glob`, a `new URL(…)`, a CSS `@import` or `url()`. It also refuses, anywhere in
// the folder, the handful of browser features this page has no business with: writing HTML
// from strings, running strings as code, and keeping anything in the browser (the page shares
// its origin with the staff app's session). The page's entry (app-src/quote/main.ts) and its
// HTML shell (app-src/quote/index.html) sit outside this folder and are read too: the entry
// may import from this folder only, and the shell may load that entry and nothing else.
//
// Every rule is fed a sample it must refuse, so a pattern that stopped matching fails here.
import { describe, expect, it } from 'vitest'

const SCANNED = ['ts', 'tsx', 'js', 'jsx', 'mjs', 'cjs', 'css']
const sources = import.meta.glob<string>('./**/*.{ts,tsx,js,jsx,mjs,cjs,css}', { query: '?raw', import: 'default', eager: true })
// names only (never loaded): a file this test does not read must not be able to hide here
const everything = Object.keys(import.meta.glob('./**/*'))
const shell = import.meta.glob<string>('../../../../quote/{main.ts,index.html}', { query: '?raw', import: 'default', eager: true })

const ENTRY = '../../../../quote/main.ts'
const HTML = '../../../../quote/index.html'
const LINK_FROM_ENTRY = '../src/modules/quotes/link/'
const ROBOTS = 'noindex, nofollow, noarchive, nosnippet'

const FORBIDDEN: ReadonlyArray<readonly [string, RegExp]> = [
  ['lib/supabase', /(^|\/)lib\/supabase(\.|\/|$)/],
  ['lib/auth', /(^|\/)lib\/auth(\.|\/|$)/],
  ['shell/', /(^|\/)shell(\/|$)/],
  ['@supabase/supabase-js', /^@supabase\//],
]

const ALLOWED_PACKAGES = new Set(['react', 'react-dom/client', 'vitest'])

/** What no file of this page may contain: HTML from strings, code from strings, browser storage. */
const BANNED: ReadonlyArray<readonly [string, RegExp]> = [
  ['dangerouslySetInnerHTML', /dangerouslySetInnerHTML/],
  ['innerHTML', /\binnerHTML\b/],
  ['outerHTML', /\bouterHTML\b/],
  ['insertAdjacentHTML', /\binsertAdjacentHTML\b/],
  ['document.write', /\bdocument\s*\.\s*write(ln)?\b/],
  ['localStorage', /\blocalStorage\b/],
  ['sessionStorage', /\bsessionStorage\b/],
  ['indexedDB', /\bindexedDB\b/],
  ['document.cookie', /\bdocument\s*\.\s*cookie\b/],
  ['eval(', /\beval\s*\(/],
  ['new Function', /\bnew\s+Function\b/],
]

/** Public files the stylesheet may name by absolute URL; Vite's `base` puts them under /quote/. */
const PUBLIC_URL = /^\/(fonts|brand)\/[^?#]*$/

/** A relative path that stays inside the folder of the file that names it. */
const staysInside = (path: string): boolean => path.startsWith('./') && !path.split('/').includes('..')

/** Words after which a `/` opens a regex, not a division. */
const BEFORE_REGEX = /\b(?:return|typeof|case|in|of|void|delete|do|else|yield|await)$/

/**
 * Script source split into its code (strings kept) and the comments taken out of it. A small
 * scanner, not a parser: it knows string, template and regex literals in the common places, but
 * JSX text holding `//` or `/*`, a template nested in a template, or a regex in a place it does
 * not expect can make it take real code for a comment. So nothing it drops is trusted: the
 * caller checks the dropped text as well, and code hidden behind a mistaken "comment" still fails.
 */
function splitComments(code: string): { code: string; dropped: string[] } {
  let out = ''
  const dropped: string[] = []
  let i = 0
  let last = '' // the last character kept that is not white space: decides whether `/` opens a regex
  const keep = (text: string) => {
    out += text
    const t = text.trimEnd()
    if (t) last = t[t.length - 1]
  }
  while (i < code.length) {
    const c = code[i]
    const next = code[i + 1]
    if (c === '/' && next === '*') {
      const found = code.indexOf('*/', i + 2)
      const end = found === -1 ? code.length : found + 2
      dropped.push(code.slice(i, end))
      i = end
      out += ' '
    } else if (c === '/' && next === '/') {
      const found = code.indexOf('\n', i)
      const end = found === -1 ? code.length : found
      dropped.push(code.slice(i, end))
      i = end
    } else if (c === '"' || c === "'" || c === '`') {
      let j = i + 1
      while (j < code.length && code[j] !== c && (c === '`' || code[j] !== '\n')) j += code[j] === '\\' ? 2 : 1
      keep(code.slice(i, j + 1))
      i = j + 1
    } else if (c === '/' && (last === '' || '(,=:[!&|?{};>'.includes(last) || BEFORE_REGEX.test(out.trimEnd().slice(-10)))) {
      let j = i + 1
      let inClass = false
      while (j < code.length && code[j] !== '\n' && (inClass || code[j] !== '/')) {
        if (code[j] === '\\') j++
        else if (code[j] === '[') inClass = true
        else if (code[j] === ']') inClass = false
        j++
      }
      keep(code.slice(i, j + 1))
      i = j + 1
    } else {
      keep(c)
      i++
    }
  }
  return { code: out, dropped }
}

const stripComments = (code: string): string => splitComments(code).code

/** Every module specifier a file imports: static (however it is spaced), side-effect, re-export and dynamic. */
function specifiers(code: string): string[] {
  const found: string[] = []
  const patterns = [
    // import x from '…' · import{a}from'…' · import*as x from'…' · export*from'…' · import { "a-b" as c } from '…'
    /\b(?:import|export)\b[^;]*?\bfrom\s*(['"])([^'"\n]+)\1/g,
    /\bimport\s*(['"])([^'"\n]+)\1/g,
    /\bimport\s*\(\s*(['"])([^'"\n]+)\1\s*\)/g,
    /\brequire\s*\(\s*(['"`])([^'"`\n]+)\1/g,
  ]
  for (const re of patterns) for (const m of code.matchAll(re)) found.push(m[2])
  return found
}

/** What a script file does that reaches out of link/. `inside` says whether a relative path is allowed. */
function codeViolations(source: string, inside: (path: string) => boolean = staysInside): string[] {
  const { code, dropped } = splitComments(source)
  const bad = textViolations(code, inside)
  // fail closed: what was set aside as a comment may not name a way out or a banned feature either
  for (const chunk of dropped) {
    for (const found of [...importViolations(chunk, inside), ...bannedIn(chunk)]) bad.push(`${found} — in a comment, or in code read as one: ${chunk.slice(0, 60).replace(/\s+/g, ' ')}`)
  }
  return bad
}

const bannedIn = (text: string): string[] => BANNED.filter(([, re]) => re.test(text)).map(([name]) => `uses ${name}`)

/** Imports that leave the folder or bring in a package other than React. */
function importViolations(code: string, inside: (path: string) => boolean): string[] {
  const bad: string[] = []
  for (const spec of specifiers(code)) {
    for (const [name, re] of FORBIDDEN) if (re.test(spec)) bad.push(`imports ${spec} (${name})`)
    if (spec.startsWith('.')) {
      if (!inside(spec)) bad.push(`imports ${spec}, outside link/`)
    } else if (!ALLOWED_PACKAGES.has(spec)) {
      bad.push(`imports the package ${spec}`)
    }
  }
  return bad
}

function textViolations(code: string, inside: (path: string) => boolean): string[] {
  const bad = importViolations(code, inside)
  // import(…) of anything but one plain string cannot be checked, so it is refused
  for (const call of code.matchAll(/\bimport\s*\(\s*(?!(['"])[^'"\n]+\1\s*\))/g)) {
    bad.push(`a dynamic import that is not a plain string, at ${code.slice(call.index, call.index + 40).replace(/\s+/g, ' ')}`)
  }
  // import.meta.glob('…') / import.meta.glob(['…', '…']): every pattern must stay inside
  for (const call of code.matchAll(/\bimport\s*\.\s*meta\s*\.\s*glob(?:<[^>]*>)?\s*\(\s*(\[[^\]]*\]|[^,)]*)/g)) {
    const patterns = [...call[1].matchAll(/['"`]([^'"`]*)['"`]/g)].map((m) => m[1])
    if (patterns.length === 0) bad.push('import.meta.glob with a pattern that is not a plain string')
    for (const p of patterns) if (!inside(p.replace(/^!/, ''))) bad.push(`import.meta.glob reaches ${p}, outside link/`)
  }
  // new URL('…', import.meta.url): a plain relative string that stays inside, or it is refused
  for (const call of code.matchAll(/\bnew\s+URL\s*\(\s*([^,)]*)/g)) {
    const literal = /^['"`]([^'"`$]*)['"`]$/.exec(call[1].trim())
    if (!literal) bad.push(`new URL(${call[1].trim()}) is not a plain string`)
    else if (!inside(literal[1])) bad.push(`new URL reaches ${literal[1]}, outside link/`)
  }
  return [...bad, ...bannedIn(code)]
}

/** What a stylesheet loads from outside link/: any `@import` or `url()` that is not a sibling file, a data: URL or a public font / brand file. */
function cssViolations(css: string): string[] {
  const bad: string[] = []
  const body = css.replace(/\/\*[\s\S]*?\*\//g, '')
  for (const m of body.matchAll(/@import\s*(?:url\(\s*)?['"]?([^'")\s;]+)/gi)) {
    if (!staysInside(m[1])) bad.push(`@import ${m[1]}, outside link/`)
  }
  for (const m of body.matchAll(/\burl\(\s*['"]?([^'")]*)['"]?\s*\)/gi)) {
    const target = m[1].trim()
    if (!(staysInside(target) || target.startsWith('data:') || PUBLIC_URL.test(target))) bad.push(`url(${target}), outside link/`)
  }
  return bad
}

/** A tag's attributes by name (lower case), so `data-src` is never read as `src`. */
function attributes(tag: string): Map<string, string> {
  const attrs = new Map<string, string>()
  const inner = tag.replace(/^<\s*[^\s>/]+/, '').replace(/\/?>$/, '')
  for (const m of inner.matchAll(/([^\s"'<>/=]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+)))?/g)) {
    attrs.set(m[1].toLowerCase(), m[2] ?? m[3] ?? m[4] ?? '')
  }
  return attrs
}

/** The shell loads one thing that runs: the module entry beside it. No other script, stylesheet, frame or redirect. */
function htmlViolations(html: string): string[] {
  const bad: string[] = []
  const body = html.replace(/<!--[\s\S]*?-->/g, '')
  const tags = (name: string) => [...body.matchAll(new RegExp(`<${name}\\b[^>]*>`, 'gi'))].map((m) => attributes(m[0]))
  const scripts = tags('script')
  if (scripts.length !== 1) bad.push(`${scripts.length} <script> tags, expected exactly one`)
  for (const attrs of scripts) {
    const extra = [...attrs.keys()].filter((k) => k !== 'type' && k !== 'src')
    if (attrs.get('type') !== 'module' || attrs.get('src') !== './main.ts' || extra.length) {
      bad.push(`a <script> that is not exactly the module entry ./main.ts (${[...attrs].map(([k, v]) => `${k}="${v}"`).join(' ')})`)
    }
  }
  for (const attrs of tags('link')) {
    if (/\bstylesheet\b/i.test(attrs.get('rel') ?? '')) bad.push(`a stylesheet link to ${attrs.get('href')}`)
  }
  const metas = tags('meta')
  for (const attrs of metas) {
    if ((attrs.get('http-equiv') ?? '').trim().toLowerCase() === 'refresh') bad.push('a <meta http-equiv="refresh">')
  }
  const robots = metas.filter((attrs) => attrs.get('name') === 'robots').map((attrs) => attrs.get('content'))
  if (robots.length !== 1 || robots[0] !== ROBOTS) bad.push(`robots meta is ${JSON.stringify(robots)}, expected one "${ROBOTS}"`)
  for (const tag of ['style', 'iframe', 'frame', 'object', 'embed', 'base']) {
    if (new RegExp(`<${tag}\\b`, 'i').test(body)) bad.push(`a <${tag}> tag`)
  }
  return bad
}

const SHELL_OK = `<meta name="robots" content="${ROBOTS}" /><script type="module" src="./main.ts"></script>`

describe('the quote link code is self-contained', () => {
  // this file quotes what it refuses as test input and reads the two files outside link/, so it is not scanned itself
  const files = Object.entries(sources).filter(([path]) => path !== './boundary.test.ts')

  it('finds the link sources, the stylesheet, the entry and the shell', () => {
    const names = files.map(([path]) => path)
    expect(names).toContain('./main.tsx')
    expect(names).toContain('./QuoteLinkApp.tsx')
    expect(names).toContain('./link.css')
    expect(names.length).toBeGreaterThan(10)
    expect(shell[ENTRY]).toBeTruthy()
    expect(shell[HTML]).toBeTruthy()
  })

  it('reads every file in the folder: none has an extension it does not scan', () => {
    expect(everything.length).toBe(Object.keys(sources).length)
    const unread = everything.filter((path) => !SCANNED.includes(path.split('.').pop() ?? ''))
    expect(unread).toEqual([])
    // and the check itself refuses a file it would not read
    expect(['./a.ts', './notes.md', './x.html', './y.svg', './z'].filter((path) => !SCANNED.includes(path.split('.').pop() ?? ''))).toEqual([
      './notes.md',
      './x.html',
      './y.svg',
      './z',
    ])
  })

  it('the scanner sees every import form', () => {
    const code = [
      "import a from 'x1'",
      "import { b, type C } from \"x2\"",
      "import type { D } from 'x3'",
      "import 'x4'",
      "export { e } from 'x5'",
      "const f = await import('x6')",
      "import {\n  g,\n} from 'x7'",
      "import{h}from'x8'",
      "import*as i from'x9'",
      "export*from'x10'",
      "import { 'j-k' as l } from 'x11'",
      "import'x12'",
    ].join('\n')
    expect(specifiers(code).sort()).toEqual(['x1', 'x10', 'x11', 'x12', 'x2', 'x3', 'x4', 'x5', 'x6', 'x7', 'x8', 'x9'])
  })

  it('comments are stripped, strings and regexes are not', () => {
    const code = [
      "// import a from '../../lib/supabase'",
      "/* import b from '../shell/Layout' */",
      "const url = 'https://wa.me/1' // a comment after a string with slashes",
      'const re = /\\//g',
      "const s = '/* not a comment */'",
    ].join('\n')
    const out = stripComments(code)
    expect(out).not.toContain('supabase')
    expect(out).not.toContain('Layout')
    expect(out).not.toContain('a comment after')
    expect(out).toContain("'https://wa.me/1'")
    expect(out).toContain('/\\//g')
    expect(out).toContain("'/* not a comment */'")
    // an import hidden behind a comment marker inside a string is still seen
    expect(codeViolations("const a = '//'; import x from '../../lib/supabase'").length).toBeGreaterThan(0)
    expect(codeViolations("const a = /[/]/; import('../x')").length).toBeGreaterThan(0)
  })

  it('a regex after an arrow or a return is not taken for a comment', () => {
    expect(stripComments('const f = (s) => /\\/\\//.test(s); go()')).toContain('go()')
    expect(stripComments('function f(s) { return /\\/\\//.test(s) }; go()')).toContain('go()')
  })

  // Places where the scanner can take code for a comment. Whatever it drops is checked too.
  const HIDERS: ReadonlyArray<readonly [string, string]> = [
    ['a regex after an arrow', 'const f = (s) => /\\/\\//.test(s); '],
    ['a regex after return', 'function f(s) { return /\\/\\//.test(s) } '],
    ['JSX text with //', 'const a = <a>http://example.test</a>; '],
    ['JSX text with /*', 'const a = <p>/* </p>; '],
    ['a template nested in a template', 'const s = `a ${ `b // c` } d`; '],
    ['a plain comment', '// '],
    ['a block comment', '/* '],
  ]
  it.each(HIDERS)('nothing hides behind %s', (_name, before) => {
    expect(codeViolations(`${before}import x from '../../lib/supabase'`).length).toBeGreaterThan(0)
    expect(codeViolations(`${before}localStorage.setItem('t', token)`).length).toBeGreaterThan(0)
    // and the same line with nothing wrong on it passes
    expect(codeViolations(`${before}import x from './i18n'`)).toEqual([])
  })

  it.each([
    ['an import that climbs out', "import { supabase } from '../../../lib/supabase'"],
    ['an import of the staff shell', "import { Layout } from '../../../shell/Layout'"],
    ['a package that is not React', "import { createClient } from '@supabase/supabase-js'"],
    ['an import with no spaces', "import{supabase}from'../../../lib/supabase'"],
    ['a namespace import with no spaces', "import*as s from'../../../lib/auth'"],
    ['a star re-export', "export*from'../defaults'"],
    ['a string-named import', "import { 'default' as s } from '../../../lib/supabase'"],
    ['a side-effect import with no space', "import'../quotes.css'"],
    ['a dynamic import that climbs out', "const m = await import('../QuotePage')"],
    ['a dynamic import of a template string', 'const m = await import(`./${name}`)'],
    ['a dynamic import of a variable', 'const m = await import(path)'],
    ['a dynamic import of a joined string', "const m = await import('./a' + b)"],
    ['a glob that climbs out', "const m = import.meta.glob('../*.ts')"],
    ['a typed glob that climbs out', "const m = import.meta.glob<string>('../../lib/*.ts', { eager: true })"],
    ['a glob list with one pattern outside', "const m = import.meta.glob(['./*.ts', '../defaults.ts'])"],
    ['a glob of a computed pattern', 'const m = import.meta.glob(pattern)'],
    ['a URL that climbs out', "const u = new URL('../contract-defaults.ts', import.meta.url)"],
    ['a URL to another origin', "const u = new URL('https://example.com/x.js')"],
    ['a computed URL', 'const u = new URL(path, import.meta.url)'],
    ['dangerouslySetInnerHTML', 'const a = <p dangerouslySetInnerHTML={{ __html: text }} />'],
    ['innerHTML', 'el.innerHTML = text'],
    ['outerHTML', 'el.outerHTML = text'],
    ['insertAdjacentHTML', "el.insertAdjacentHTML('beforeend', text)"],
    ['document.write', 'document.write(text)'],
    ['localStorage', "localStorage.setItem('t', token)"],
    ['sessionStorage', "window.sessionStorage.getItem('t')"],
    ['indexedDB', "indexedDB.open('q')"],
    ['document.cookie', 'document.cookie = `t=${token}`'],
    ['eval(', 'eval(text)'],
    ['new Function', "const f = new Function('return 1')"],
  ])('refuses %s', (_name, code) => {
    expect(codeViolations(code).length).toBeGreaterThan(0)
  })

  it.each([
    ['an @import that climbs out', "@import '../quotes.css';"],
    ['an @import with no space', '@import"../quotes.css";'],
    ['an @import url() of another origin', '@import url(https://fonts.example.com/css);'],
    ['a url() that climbs out', ".a { background: url('../../assets/pay-qr.jpg'); }"],
    ['a url() of another origin', '.a { background: url(https://example.com/x.png); }'],
    ['a protocol-relative url()', '.a { background: url(//example.com/x.png); }'],
    ['an absolute url() outside the public font and brand folders', ".a { background: url('/app/assets/x.png'); }"],
  ])('refuses %s', (_name, css) => {
    expect(cssViolations(css).length).toBeGreaterThan(0)
  })

  it.each([
    ['a second script', `${SHELL_OK}<script src="https://example.com/a.js"></script>`],
    ['an inline script', '<meta name="robots" content="noindex, nofollow, noarchive, nosnippet" /><script>alert(1)</script>'],
    ['a different entry', SHELL_OK.replace('./main.ts', '../src/main.tsx')],
    ['a real src beside a decoy data-src', SHELL_OK.replace('src="./main.ts"', 'data-src="./main.ts" src="https://example.com/a.js"')],
    ['only a data-src', SHELL_OK.replace('src="./main.ts"', 'data-src="./main.ts"')],
    ['an extra attribute on the entry', SHELL_OK.replace('<script ', '<script nonce="x" ')],
    ['a stylesheet link', `${SHELL_OK}<link rel="stylesheet" href="https://example.com/a.css">`],
    ['an inline style block', `${SHELL_OK}<style>body{}</style>`],
    ['an iframe', `${SHELL_OK}<iframe src="https://example.com"></iframe>`],
    ['a meta refresh', `${SHELL_OK}<meta http-equiv="Refresh" content="0; url=https://example.com">`],
    ['a base tag', `${SHELL_OK}<base href="https://example.com/">`],
    ['a weaker robots line', SHELL_OK.replace(ROBOTS, 'noindex, nofollow')],
    ['no robots line', '<script type="module" src="./main.ts"></script>'],
    ['no script at all', '<meta name="robots" content="noindex, nofollow, noarchive, nosnippet" /><div id="root"></div>'],
  ])('the shell check refuses %s', (_name, html) => {
    expect(htmlViolations(html).length).toBeGreaterThan(0)
  })

  it('and lets through what the page really uses', () => {
    expect(codeViolations("import { useT } from './i18n'\nimport { useState } from 'react'\n// nothing is kept in the browser")).toEqual([])
    expect(cssViolations("@font-face { src: url('/fonts/Heebo-hebrew.woff2') format('woff2'); } .a { background: url(data:image/png;base64,AAAA); }")).toEqual([])
    expect(htmlViolations(`<link rel="preload" href="/fonts/a.woff2" as="font" />${SHELL_OK}`)).toEqual([])
  })

  it('the entry file imports from link/ and nothing else', () => {
    const code = shell[ENTRY] ?? ''
    expect(specifiers(stripComments(code)).length).toBeGreaterThan(0)
    const inLink = (path: string) => path.startsWith(LINK_FROM_ENTRY) && !path.slice(LINK_FROM_ENTRY.length).split('/').includes('..')
    expect(codeViolations(code, inLink)).toEqual([])
  })

  it('the HTML shell loads the entry and nothing else', () => {
    expect(htmlViolations(shell[HTML] ?? '')).toEqual([])
  })

  it.each(files)('%s reaches nothing outside link/', (path, code) => {
    expect(path.endsWith('.css') ? cssViolations(code) : codeViolations(code)).toEqual([])
  })
})
