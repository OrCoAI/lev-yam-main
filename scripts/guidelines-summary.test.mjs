// node --test scripts/guidelines-summary.test.mjs
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { summary } from './guidelines-summary.mjs'
import { clean } from './lib/scrub.mjs'
import { execFileSync } from 'node:child_process'
import { mkdtempSync, readFileSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

const diff = (...entry) => [
  '+++ b/video/GUIDELINES.md',
  '@@ -120,3 +120,4 @@',
  ' ## 5. Motion',
  '+### A new subsection the refresh added', // a `###` before the entry must not be taken for it
  '+### 2026-12-20 — weekly refresh', // a dated heading with no three lines must not be taken either
  '+- a stray bullet',
  '@@ -300,6 +301,12 @@',
  ' ## Changelog',
  ' ',
  '+### 2026-12-21 — weekly refresh',
  ...entry,
  '+',
  '+- **bullet** text',
  ' ',
  ' ### 2026-12-07 — weekly refresh',
].join('\n')
const good = ['+> **Changed:** Skills 4.0.549 → 4.0.560; §5 easing note.', '+> **Why:** remotion-dev/skills moved.', '+> **Check:** nothing beyond the diff']
const FALLBACK = /No summary this week/

test('the three lines under the dated heading become the block', () => {
  const out = summary(diff(...good))
  assert.match(out, /^## In short\n\n\*\*Changed:\*\* Skills 4\.0\.549 → 4\.0\.560; §5 easing note\.  \n\*\*Why:\*\* remotion-dev\/skills moved\.  \n\*\*Check:\*\* nothing beyond the diff  \n/)
})

test('blank added lines between the heading and the lines are allowed', () => {
  assert.doesNotMatch(summary(diff('+', good[0], '+', good[1], good[2])), FALLBACK)
})

test('missing, reordered, partial or wrapped lines fall back', () => {
  assert.match(summary(diff()), FALLBACK)
  assert.match(summary(diff(good[1], good[0], good[2])), FALLBACK)
  assert.match(summary(diff(good[0], good[1])), FALLBACK)
  assert.match(summary(diff('+> **Changed:** a line the agent', '+  wrapped', good[1], good[2])), FALLBACK)
  assert.match(summary(''), FALLBACK)
})

test('links, mentions, images, math, autolinks and bidi controls are stripped', () => {
  const out = summary(diff(
    '+> **Changed:** See [this](https://evil.example/x) ![i](http://t.co/p.png) @someone <b>x</b> `c` $x$ GH-12',
    '+> **Why:** www.bad.example said so \u202Egnp.exe & more',
    good[2],
  ))
  // clean() breaks a link by dropping its `://` (the scheme's word stays, unlinked), as in the reports.
  const lines = out.split('\n').filter((l) => l.startsWith('**'))
  assert.equal(lines.length, 3)
  for (const bad of ['://', '](', '![', '@', '<b>', '`', '$', 'GH-12', 'www.', '\u202E', '&']) {
    assert.ok(!lines.some((l) => l.includes(bad)), `left in: ${JSON.stringify(bad)}`)
  }
})

test('a line of markup only falls back; a long line is cut at 200', () => {
  assert.match(summary(diff('+> **Changed:** [](!)', good[1], good[2])), FALLBACK)
  const long = summary(diff(`+> **Changed:** ${'z'.repeat(260)}`, good[1], good[2]))
  assert.match(long, new RegExp(`\\*\\*Changed:\\*\\* z{200}  \\n`))
})

test("clean() keeps its 80-character default for the reports' values", () => {
  assert.equal(clean('b'.repeat(100)).length, 80)
  assert.equal(clean('b'.repeat(300), 200).length, 200)
})

test('near-misses of the template still count: a bare `>` between lines, an indent, two spaces', () => {
  const out = summary(diff('+> **Changed:** a', '+>', '+    > **Why:** b', '+>  **Check:** c'))
  assert.match(out, /\*\*Changed:\*\* a  \n\*\*Why:\*\* b  \n\*\*Check:\*\* c  \n/)
})

test('a full entry planted outside the Changelog is not taken', () => {
  const planted = ['+### 2026-12-21 — weekly refresh', '+> **Changed:** typo fix only', '+> **Why:** x', '+> **Check:** nothing beyond the diff']
  const d = ['+++ b/video/GUIDELINES.md', '@@ -120,3 +120,7 @@', ' ## 5. Motion', ...planted, '@@ -300,6 +304,1 @@', ' ## Changelog'].join('\n')
  assert.match(summary(d), FALLBACK)
  // the same plant beside a real entry: the real one is taken (one diff, one Changelog line)
  assert.match(summary(diff(...good).replace(' ## 5. Motion', [' ## 5. Motion', ...planted].join('\n'))), /Skills 4\.0\.549/)
})

test('what GitHub still renders in prose is broken: a SHA, an emoji badge, `_` emphasis', () => {
  const out = summary(diff('+> **Changed:** see a5c3785fd2e and 4.0.549 at 10:30:45', '+> **Why:** :+1: :white_check_mark:', '+> **Check:** _all_ __done__'))
  const block = out.split('\n').slice(2, 5).join('\n')
  assert.ok(!/[0-9a-f]{7}/i.test(block), block)
  assert.ok(!/:(?:[A-Za-z][\w+-]*|[+-]1):/.test(block), block) // a shortcode, not the 10:30:45 kept below
  assert.ok(!block.includes('_'), block)
  assert.match(block, /4\.0\.549 at 10:30:45/)
})

test('a value with no letter or digit left (a filler character) falls back', () => {
  assert.match(summary(diff(...good.slice(0, 2), '+> **Check:** \u3164 ...')), FALLBACK)
})

test('the job\'s own count rides both the block and the fallback', () => {
  assert.match(summary(diff(...good)), /The diff adds \d+ lines and removes 0\./)
  assert.match(summary('+++ b/x\n@@ -1 +1 @@\n+a\n-b'), /adds 1 lines and removes 1\./)
})

// The real file through real git, as the publish job runs it: the new entry goes in above the
// newest one, and only the whole-file diff keeps `## Changelog` in view (the re-review, 2026-12-21).
test('an entry in the real GUIDELINES.md parses from git diff -U9999, and the default context misses it', () => {
  const dir = mkdtempSync(join(tmpdir(), 'gsum-'))
  const git = (...a) => execFileSync('git', ['-C', dir, '-c', 'user.name=t', '-c', 'user.email=t@t', ...a], { encoding: 'utf8' })
  const real = readFileSync(new URL('../video/GUIDELINES.md', import.meta.url), 'utf8')
  git('init', '-q'); writeFileSync(join(dir, 'G.md'), real); git('add', '.'); git('commit', '-qm', 'base')
  const at = real.indexOf('\n### ', real.indexOf('\n## Changelog')) + 1
  assert.ok(at > 0, 'the real Changelog has an entry to insert above')
  const entry = ['### 2026-12-28 — weekly refresh', ...good.map((l) => l.slice(1)), '', '- a bullet', '', ''].join('\n')
  writeFileSync(join(dir, 'G.md'), real.slice(0, at) + entry + real.slice(at))
  assert.match(summary(git('diff', '-U9999', 'HEAD', '--', 'G.md')), /\*\*Changed:\*\* Skills 4\.0\.549.*\n.*adds 7 lines and removes 0/s)
  assert.match(summary(git('diff', 'HEAD', '--', 'G.md')), FALLBACK)
})

test('a Changelog heading the diff adds or removes is not an anchor', () => {
  assert.match(summary(diff(...good).replace(' ## Changelog', '+## Changelog')), FALLBACK)
  assert.match(summary(`-## Changelog\n${diff(...good)}`), FALLBACK)
})

test('no step joins a link, a reference or an emoji back together', () => {
  const out = summary(diff('+> **Changed:** visit w:w:w.evil.example/login and G:H:-12', '+> **Why:** ::warning:: :100: \u2705 green \u{1F512}', '+> **Check:** deadbeefcafe'))
  const block = out.split('\n').slice(2, 5).join('\n')
  for (const bad of ['www.', 'GH-', ':warning:', ':100:', '\u2705', '\u{1F512}', 'deadbeefcafe']) assert.ok(!block.includes(bad), `left in: ${bad} — ${block}`)
})

test('the count reads hunk lines only: an added `++x` and a removed `---` rule count', () => {
  assert.match(summary('--- a/G.md\n+++ b/G.md\n@@ -1,2 +1,2 @@\n+++x\n+a\n----\n-b'), /adds 2 lines and removes 2\./)
})

test('a run of near-blank lines cannot make the reader backtrack (the publish job would hang)', () => {
  const blanks = Array.from({ length: 5000 }, () => '+ ')
  const t = Date.now()
  assert.match(summary(diff(...blanks, '+- a bullet')), FALLBACK)
  assert.match(summary(diff(...blanks, ...good)), /\*\*Check:\*\* nothing beyond the diff/)
  assert.ok(Date.now() - t < 1000, `took ${Date.now() - t} ms`)
})

test('a raw CR or a Unicode line separator cannot fake a line start', () => {
  const planted = (sep) => ['+++ b/G.md', '@@ -1,9 +1,13 @@', ` ## 5. Motion`, `+A note.${sep} ## Changelog`, '+### 2026-12-28 — weekly refresh', '+> **Changed:** typo fix only', '+> **Why:** x', '+> **Check:** nothing', ' ## Changelog'].join('\n')
  for (const sep of ['\r', '\u2028', '\u2029']) assert.match(summary(planted(sep)), FALLBACK)
})

test('only the first heading under the Changelog counts: not one under a heading the agent added, not a buried one', () => {
  const under = diff(...good).replace(' ## Changelog\n ', ' ## Changelog\n+## 15. Appendix the agent added\n ')
  assert.match(summary(under), FALLBACK)
  const buried = [' ## Changelog', ' ', ' ### 2026-12-07 — weekly refresh', ' - old', '+### 2026-12-21 — weekly refresh', ...good].join('\n')
  assert.match(summary(`+++ b/G.md\n@@ -1 +1 @@\n${buried}`), FALLBACK)
})

test('flags, :8ball: and check-mark glyphs are removed', () => {
  const out = summary(diff('+> **Changed:** a \u{1F1EE}\u{1F1F1} :8ball:', '+> **Why:** \u2713 ok \u2610 \u2612', '+> **Check:** \u{1F5F8} fine'))
  const block = out.split('\n').slice(2, 5).join('\n')
  for (const bad of ['\u{1F1EE}', ':8ball:', '\u2713', '\u2610', '\u2612', '\u{1F5F8}']) assert.ok(!block.includes(bad), `left in: ${bad} — ${block}`)
})

test('between the Changelog line and the new heading, only main\'s lines and added blanks: any heading shape or a fence falls back', () => {
  for (const added of ['+  ## 15. Appendix', '+##\tAppendix', '+##', '+Appendix\n+---', '+```', '+a note', '-*Newest first.*']) {
    assert.match(summary(diff(...good).replace(' ## Changelog\n ', ` ## Changelog\n${added}\n `)), FALLBACK, added)
  }
  assert.match(summary(diff(...good).replace(' ## Changelog\n ', ' ## Changelog\n *Newest first.*\n+\n ')), /Skills 4\.0\.549/)
})

test('an allowlist: boxes, check marks, skin tones, private-use and shapes go; Hebrew, Arabic and × stay', () => {
  const out = summary(diff('+> **Changed:** \u{1F5F9} \u221A \u{10102} \u2613 \u2BBD ok', '+> **Why:** a\u{1F3FD} \uF8FF \u25A0 \u2605 \u24B6 \u{1F130} b', '+> **Check:** עדכון ״גרסה״ 1080×1920 — تحديث، نعم؟'))
  const block = out.split('\n').slice(2, 5).join('\n')
  for (const bad of ['\u{1F5F9}', '\u221A', '\u{10102}', '\u2613', '\u2BBD', '\u{1F3FD}', '\uF8FF', '\u25A0', '\u2605', '\u24B6', '\u{1F130}']) assert.ok(!block.includes(bad), `left in: ${bad} — ${block}`)
  assert.match(block, /\*\*Check:\*\* עדכון ״גרסה״ 1080×1920 — تحديث، نعم؟  $/)
})

test('the file\'s own symbols stay: ≥ ≤ ≈ ± °, the maqaf and the Arabic decimal and percent signs', () => {
  const out = summary(diff('+> **Changed:** headline ≥ 84 px, ≤ 3 people, ≈ 2 s, ±1 frame, 50°', '+> **Why:** קו־מנחה', '+> **Check:** ٤٫٠٫٥٤٩ بنسبة ٪١٤'))
  assert.match(out, /≥ 84 px, ≤ 3 people, ≈ 2 s, ±1 frame, 50°  \n\*\*Why:\*\* קו־מנחה  \n\*\*Check:\*\* ٤٫٠٫٥٤٩ بنسبة ٪١٤  /)
})
