#!/usr/bin/env node
/**
 * Content freshness — content PR D (docs/plans/content-media-foundation.md §Outcome metric; the
 * freshness numbers of open question 3, set per channel in content/channels.json `freshness`).
 *
 *   node scripts/content-freshness.mjs     writes .reports/freshness.json (FRESHNESS_OUT overrides)
 *
 * Numbers computed from the repo's records only — no credential, no network: the post records'
 * `posted:` dates, content/media.json, content/backlog.md and the story pairs' dates in
 * sitemap.xml (gen-stories-index writes them: `levyam:updated`, else `published`; noindex skipped).
 * The marketing report reads the file (its queries.md §3).
 * A `paused` block in channels.json (the owner paused the weekly pack — ADR 0081) switches off
 * the flags that chase it: the cadence, each channel's overdue, the stale idea cards. A record
 * with `retired:` was withdrawn unposted and leaves the unposted counts.
 * Never fails the job: a record it cannot read is reported in `errors`, and the exit code stays 0.
 */

import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import { ROOT, ID, readPosts, addDays, daysBetween, isDate } from './lib/content.mjs'
import { writeJson } from './lib/snapshot.mjs'

const OUT = process.env.FRESHNESS_OUT || join(ROOT, '.reports/freshness.json')
const TODAY = new Date().toISOString().slice(0, 10)
const WEEKS = 4          // the outcome metric reads "3 of the first 4 weeks"
const CARD_STALE_DAYS = 56 // a card older than 8 weeks is proposed for the archive (content-week §2)
const errors = {}
const attempt = (name, fn, fallback) => { try { return fn() } catch (e) { errors[name] = String(e.message).slice(0, 200); return fallback } }

const config = attempt('channels', () => JSON.parse(readFileSync(join(ROOT, 'content/channels.json'), 'utf8')), {})
const channels = config.channels ?? []
const posts = attempt('posts', () => readPosts(), [])
const paused = config.paused && isDate(config.paused.from) && config.paused.from <= TODAY ? config.paused : null
// a block that is there but unreadable would bring every paused flag back silently — say so
if (config.paused && !isDate(config.paused.from)) errors.paused = 'paused.from is not a YYYY-MM-DD date'
const posted = posts.filter((p) => isDate(p.fm.posted) && p.fm.posted <= TODAY)
// the pack's channels: every live one with a pack cadence in channels.json (the site has none)
const packChannels = channels.filter((c) => c.status === 'live' && c.freshness?.pack_days != null)

// ISO weeks, Monday first; the last WEEKS whole weeks before the current one
const monday = (date) => addDays(date, -((new Date(`${date}T00:00:00Z`).getUTCDay() + 6) % 7))
const isoWeek = (start) => {
  const thursday = new Date(`${addDays(start, 3)}T00:00:00Z`)
  const jan1 = Date.UTC(thursday.getUTCFullYear(), 0, 1)
  return `${thursday.getUTCFullYear()}-W${String(Math.ceil(((thursday - jan1) / 86_400_000 + 1) / 7)).padStart(2, '0')}`
}
const weekRow = (start) => {
  const end = addDays(start, 6)
  const on = [...new Set(posted.filter((p) => p.fm.posted >= start && p.fm.posted <= end).map((p) => p.fm.channel))]
  const every = packChannels.length > 0 && packChannels.every((c) => on.includes(c.id))
  return { week: isoWeek(start), start, end, channels_posted: on.sort(), every_channel: every }
}
const weeks = Array.from({ length: WEEKS }, (_, i) => weekRow(addDays(monday(TODAY), -7 * (WEEKS - i))))

// The marketing report's cadence (ADR 0073), against the dated target in channels.json `cadence`.
// A different reel counts once, in the week it first went out, whatever the number of channels.
const firstPosted = new Map()
for (const p of [...posted].sort((a, b) => a.fm.posted.localeCompare(b.fm.posted))) {
  if (p.fm.reel && !firstPosted.has(p.fm.reel)) firstPosted.set(p.fm.reel, p.fm.posted)
}
const cadenceOf = (target) => {
  // A week counts from the day it ends: the Sunday session marks it, the report goes out that evening.
  const rows = Array.from({ length: target.weeks }, (_, i) => weekRow(addDays(target.from, 7 * i)))
    .filter((w) => w.end <= TODAY)
    .map((w) => {
      const reels = [...firstPosted].filter(([, d]) => d >= w.start && d <= w.end).map(([slug]) => slug).sort()
      return { ...w, reels, met: w.every_channel && reels.length >= target.reels_per_week }
    })
  return {
    reels_per_week: target.reels_per_week,
    weeks: rows,
    met: rows.filter((w) => w.met).length,
    of: target.weeks,
    reels_total: { reels: target.reels, by: target.by, posted: [...firstPosted.values()].filter((d) => d >= target.reels_from && d <= target.by).length },
  }
}

const perChannel = Object.fromEntries(packChannels.map((c) => {
  const mine = posted.filter((p) => p.fm.channel === c.id).map((p) => p.fm.posted).sort()
  const last = mine.at(-1) ?? null, days = last ? daysBetween(last, TODAY) : null
  const limit = c.freshness.pack_days
  return [c.id, {
    last_posted: last,
    days_since: days,
    pack_days: limit,
    overdue: !paused && (days === null || days > limit),
    posted_last_28_days: mine.filter((d) => d > addDays(TODAY, -28)).length,
  }]
}))

// drafted, never marked posted — the "posted" step to chase. Named only inside the outcome window,
// counted before it, so the lists stay the size of a month however long the history grows.
const since = weeks[0].start
const notPosted = posts.filter((p) => !p.fm.posted)
const unposted = notPosted.filter((p) => !isDate(p.fm.retired))
const recent = (list) => ({ count: list.length, recent: list.filter((p) => p.date >= since).map((p) => p.id) })
const unmarked = recent(unposted.filter((p) => p.date < addDays(TODAY, -7)))
const expiredUnposted = recent(unposted.filter((p) => isDate(p.fm.expires) && p.fm.expires < TODAY))

// media.json `published` is a month; photos per month is the finest the records hold
const media = attempt('media', () => JSON.parse(readFileSync(join(ROOT, 'content/media.json'), 'utf8')).media ?? [], [])
const thisMonth = TODAY.slice(0, 7), lastMonth = addDays(`${thisMonth}-01`, -1).slice(0, 7)
const published = (m) => media.filter((r) => r.published === m && r.kind === 'image').length

// live cards only: the "## Shaped" section, never "## Archive"
const backlog = attempt('backlog', () => readFileSync(join(ROOT, 'content/backlog.md'), 'utf8'), '')
  .split(/^## /m).find((s) => s.startsWith('Shaped')) ?? ''
const cards = [...backlog.matchAll(/^###\s+(\S+)\s*$([\s\S]*?)(?=^###\s|(?![\s\S]))/gm)]
  .filter((m) => ID.card.test(m[1]))
  .map((m) => ({ id: m[1], added: m[2].match(/^- added:\s*(\d{4}-\d{2}-\d{2})\s*$/m)?.[1] ?? null }))

// story facts are re-checked every N days; one date per pair, as the generator writes it into the
// sitemap (the twins share their facts) — hubs and the homepage are not story pages
const recheck = channels.find((c) => c.id === 'site')?.freshness?.story_facts_recheck_days ?? null
const sitemap = attempt('sitemap', () => readFileSync(join(ROOT, 'sitemap.xml'), 'utf8'), '')
const storyPages = [...sitemap.matchAll(/<loc>https:\/\/[^<]*?(\/stories\/(?!ar\/)[a-z0-9-]+\/)<\/loc>\s*<lastmod>(\d{4}-\d{2}-\d{2})<\/lastmod>/g)]
  .map((m) => ({ page: m[1], updated: m[2] }))

const out = {
  generated_at: new Date().toISOString(),
  today: TODAY,
  outcome: {
    channels: packChannels.map((c) => c.id),
    weeks,
    count: weeks.filter((w) => w.every_channel).length,
    of: WEEKS,
  },
  paused,
  cadence: config.cadence && !paused ? attempt('cadence', () => cadenceOf(config.cadence), null) : null,
  channels: perChannel,
  posts: { drafted: posts.length, posted: posted.length, retired: notPosted.length - unposted.length, unposted: unposted.length, unmarked_past_a_week: unmarked, expired_unposted: expiredUnposted },
  photos_published: { [thisMonth]: published(thisMonth), [lastMonth]: published(lastMonth) },
  backlog: {
    cards: cards.length,
    older_than_8_weeks: paused ? [] : cards.filter((c) => c.added && daysBetween(c.added, TODAY) > CARD_STALE_DAYS).map((c) => c.id),
    undated: cards.filter((c) => !c.added).map((c) => c.id),
  },
  stories: {
    recheck_days: recheck,
    pairs: storyPages.length,
    overdue: recheck === null ? [] : storyPages.filter((p) => daysBetween(p.updated, TODAY) > recheck),
  },
  ...(Object.keys(errors).length && { errors }),
}

writeJson(OUT, out)
const overdue = Object.entries(perChannel).filter(([, c]) => c.overdue).map(([id]) => id)
console.log(`content freshness: outcome ${out.outcome.count} of ${WEEKS} weeks · cadence ${paused ? `paused since ${paused.from}` : out.cadence ? `${out.cadence.met} of ${out.cadence.of}` : 'n/a'} · overdue channels: ${overdue.join(', ') || 'none'} · stories to re-check: ${out.stories.overdue.length}${out.errors ? ` · errors: ${Object.keys(errors).join(', ')}` : ''} → ${OUT}`)
