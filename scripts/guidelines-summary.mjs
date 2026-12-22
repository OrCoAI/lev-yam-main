/**
 * The three-line summary atop the video-guidelines refresh PR (ADR 0064, amended 2026-12-21).
 *
 * Reads the refresh's diff of video/GUIDELINES.md and prints the PR body's "In short" block: the
 * Changed / Why / Check lines the research agent wrote right under its new Changelog heading, each
 * through clean(), or a visible fallback. The agent's text is data: a fetched page can steer the
 * agent, and the top of the PR is where a planted link would be clicked. The diff below the block
 * still shows the lines as written.
 *
 *   node scripts/guidelines-summary.mjs <whole-file diff>   (git diff -U9999)
 */
import { readFileSync } from 'node:fs'
import { pathToFileURL } from 'node:url'
import { clean } from './lib/scrub.mjs'

const LABELS = ['Changed', 'Why', 'Check']
const MAX = 200
// Read line by line, never one pattern over the whole diff: a pattern with a repeated group can
// backtrack for hours on a run of near-blank lines (the second re-review, 2026-12-21).
const HEADING = /^### \d{4}-\d{2}-\d{2} — weekly refresh[ \t]*$/
const GAP = /^[ \t]*(?:>[ \t]*)?$/ // a blank or bare-`>` line between the three
const LINE = Object.fromEntries(LABELS.map((k) => [k, new RegExp(`^[ \\t]*>[ \\t]+\\*\\*${k}:\\*\\* (.+)$`)]))

// The three values, or null. The job passes a whole-file diff (-U9999), so main's `## Changelog`
// is a context line; the first heading after it must be the new, added, dated one, with the three
// lines right under it (an indent or an extra space after `>` is tolerated). A raw CR or a Unicode
// line separator could fake a line start inside one git line, so either means no summary.
function entry(diff) {
  if (/[\r\u2028\u2029]/.test(diff)) return null
  const lines = diff.split('\n')
  if (lines.some((l) => /^[+-]## Changelog/.test(l))) return null
  let i = lines.findIndex((l) => /^ ## Changelog[ \t]*$/.test(l))
  if (i < 0) return null
  // Between main's Changelog line and the new heading: main's own non-heading lines and added blank
  // lines only. Any other added or deleted line (a heading of any shape, a fence) means no summary.
  for (i++; i < lines.length; i++) {
    const l = lines[i]
    if (l[0] === ' ' && !/^ \s{0,3}#/.test(l)) continue
    if (l[0] === '+' && HEADING.test(l.slice(1))) break
    if (l[0] === '+' && /^\+\s*$/.test(l)) continue
    return null
  }
  if (i >= lines.length) return null
  const vals = []
  for (const k of LABELS) {
    do i++; while (lines[i]?.[0] === '+' && GAP.test(lines[i].slice(1)))
    const m = lines[i]?.[0] === '+' ? LINE[k].exec(lines[i].slice(1)) : null
    if (!m) return null
    vals.push(m[1])
  }
  return vals
}

// clean() plus what GitHub would still render in prose (the reviews, 2026-12-21): `_` emphasis,
// an emoji or a shortcode that could fake a badge, a bare commit SHA it would link. Every step
// only removes or spaces characters, and clean() runs again last, so no step can join a link back
// together. A value with no letter or digit left counts as missing.
const plain = (v) => {
  // An allowlist, not a denylist (the third re-review, 2026-12-21): letters, non-enclosing marks,
  // decimal digits, spaces and plain punctuation, Hebrew and Arabic included; any symbol, emoji,
  // flag, box or check mark becomes a space. The Hangul fillers count as letters and draw nothing,
  // and CGJ and the variation selectors are marks that only steer how a glyph is drawn.
  const kept = v.replace(/[\u115F\u1160\u3164\uFFA0\u034F\uFE00-\uFE0F\u{E0100}-\u{E01EF}]/gu, ' ')
    .replace(/[^\p{L}\p{Mn}\p{Mc}\p{Nd}\s.,;:'"?%/+=\-–—→×…§’‘“”≥≤≈±°״׳־،؛؟٫٬٪]/gu, ' ')
  const out = clean(kept, MAX)
    .replace(/:([A-Za-z][A-Za-z0-9+-]*|[+-]1|100|1234|8ball):/g, ' $1 ')
    .replace(/\b[0-9a-f]{7,}\b/gi, (h) => h.replace(/(.{6})(?=.)/g, '$1 '))
  const again = out === '(empty)' ? '' : clean(out, MAX + 40) // clean() marks empty as "(empty)"
  return /[\p{L}\p{N}]/u.test(again) ? again : '(empty)'
}

// Counted by the job, no agent text: the reader can hold the summary against it. Hunk lines only,
// so the file headers are skipped and an added `++x` or a removed `---` rule still counts.
const counts = (diff) => {
  const body = diff.split('\n').slice(diff.split('\n').findIndex((l) => l.startsWith('@@')))
  const n = (c) => body.filter((l) => l[0] === c).length
  return `The diff adds ${n('+')} lines and removes ${n('-')}.`
}

export function summary(diff) {
  const vals = (entry(diff) ?? []).map(plain)
  const lines = ['## In short', '']
  if (vals.length === LABELS.length && !vals.includes('(empty)')) {
    vals.forEach((v, i) => lines.push(`**${LABELS[i]}:** ${v}  `))
    lines.push('', `<sub>The research agent's own words from its Changelog entry, not checked: plain text, links, mentions, HTML and code removed. ${counts(diff)} The diff is the record.</sub>`)
  } else {
    lines.push(`*No summary this week: the research run did not write the three lines under the Changelog. Read the Changelog entry first. ${counts(diff)}*`)
  }
  return lines.join('\n')
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  console.log(summary(readFileSync(process.argv[2], 'utf8')))
}
