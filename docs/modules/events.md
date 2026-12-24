# Events — module log

Live at `/app/events` (staff) and `/happening/` (public, "יוזמות" / "مبادرات"). Schema:
`supabase/schema/40_events.sql`, `58_events_public.sql`, `59_events_landing.sql`,
`60_events_cost.sql`, `61_events_module_label.sql`. UI: `app-src/src/modules/events/`;
public surface: `happening/`, `js/happening*.js`, `css/happening.css`,
`scripts/gen-happening.mjs`. Background:
[plans/events-whats-happening.md](../plans/events-whats-happening.md) (ADRs 0054–0060).

See [README.md](README.md) for how this file works — bugs/small features only; anything
touching schema, permissions, or the events/finance spine graduates to a `docs/plans/` plan.

## Open bugs

- The `/happening/` hub's month calendar takes no space until the feed answers, so the page
  below it jumps when it renders: reserve its height first. Tier B. Logged 2026-11-25 from
  [plans/site-redesign-business-first.md](../plans/site-redesign-business-first.md).
- `friendlyError`'s fallback shows raw PostgREST text (table and constraint names, no data) for an unmapped
  error, e.g. an RLS refusal: map the RLS message to `errNotWritten` and fall back to a generic bilingual line.
  Tier B. Moved 2026-12-20 from [plans/events-whats-happening.md](../plans/events-whats-happening.md) (its PR-2 review).
- `events.tasks` is readable with `events.view` alone, so staff without `quotes.view` could see the task rows of
  quote events they cannot see. Empty today (the quotes checklists live in quotes); close it when checklists move
  into `events.tasks` — the same `quotes.view` rule through the parent event. Tier A (schema). Moved 2026-12-20
  from the same plan (logged at its gate, 2026-09-28).

## Open feature ideas

- Copy the initiative photos into `_site/` at build time instead of serving them from Supabase Storage
  (`js/happening-render.js`): egress is what breaks first at 5× traffic (architecture audit, 2026-12-10). Read the
  usage page first — roadmap Phase 2b, step 1.
- Make the photo upload's metadata strip explicit (`api.ts` resizes through a canvas, which drops
  EXIF only as a side effect); once `content/channels.json` exists, `check-content.mjs` asserts the
  upload's two size constants agree with the preset row (the app never reads `content/`, ADR 0069
  §5) — ADR 0069 §6 binds every upload path; logged 2026-10-12 from
  [plans/content-media-foundation.md](../plans/content-media-foundation.md).
- One shared drawer script (e.g. `js/nav-drawer.js`) for story pages, the hubs and landing
  pages: `js/happening.js` carries a copy of `js/stories.js`'s drawer (minus the WhatsApp
  matcher), gated on `data-happening-slug`. Needs the assemble allowlist (Tier A) and the
  templates' script tags. Raised by the 2026-10-01 simplify pass.
- A header that comes back on scrolling up (phones) — built for the initiative pages on
  2026-09-30 and reverted on the owner's call for consistency with story pages (ADR 0059 §6).
  If wanted, one change for story pages and initiative pages together.
- Arabic native reader's pass on the public wording: the CTA line, "مبادرات", the about
  paragraph, the new labels ("شوفوا مبادرات كمان", the calendar's day count). Shipped without
  it on the owner's call (2026-09-30).
- Test data: staging holds 15 planted initiatives (ids `5eed0000-0000-4000-8000-0000000002NN`,
  `notes = 'planted test item 2026-09-30'`, photos under those id prefixes) kept on the owner's
  call; remove when no longer useful. Never on prod.

## Done

- 2026-12-23 (on the branch `quotes-shared-quote`, stage 8 of [the shared quote](../plans/quotes-shared-document.md)) —
  an agreed or paid quote holds its date as a confirmed event, archived or not; a declined or expired one lets go
  of it, and a done or settled event stays as it is (`63_quotes_spine.sql`, over 40's `quotes.project_quote`).
  `quotes.backfill_events()` is no longer callable from the app.
- 2026-11-23 — Landing-page photos are square (owner's call): the slideshow frame was 4:3 on
  phones, 16:10 from 800px, 16:9 from 1024px; now 1:1 everywhere, capped at 600px and 85% of
  the screen height (landscape phones), 60% of the page in print. CSS only (`css/happening.css`).

- 2026-10-01 — A landing page's phone menu is wired before the feed-config guard in
  `js/happening.js` (works when the config or renderer fails to load; hubs keep
  `js/stories.js`'s drawer); the staff list holds a time range left-to-right (LRI/PDI), like
  `hours()` in the renderer. Both found 2026-09-30.

- 2026-09-30 — The staff module is "יוזמות" / "مبادرات" (ADR 0060): launcher tile via
  `61_events_module_label.sql` (hand-applied on staging and prod 2026-09-30;
  `select label from core.modules where key = 'events'` → `יוזמות` on both), page heading and
  the Users & Permissions name via the module dictionaries (PR #98).

- 2026-09-30 — PR #97: landing pages, calendar hub, cost + booking, paged hub, small photo
  copies for cards and WhatsApp previews, "יוזמות נוספות" by nearest date (ADRs 0056–0059).
