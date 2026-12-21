# Quotes — module log

Live at `/app/quotes`. Schema: `supabase/schema/30_quotes.sql`. UI:
`app-src/src/modules/quotes/`. Background:
[plans/quotes-module.md](../plans/quotes-module.md).

See [README.md](README.md) for how this file works — bugs/small features only; anything
touching schema, permissions, or the events/finance spine graduates to a `docs/plans/` plan.

**Note:** `~/lev-yam-quotes` (the original local app) is archived read-only — don't revive
it for fixes; everything now happens in this module.

**Initiative open (2026-12-10):** the shared quote —
[plans/quotes-shared-document.md](../plans/quotes-shared-document.md). It rebuilds the editor
phone-first and makes the A4 sheet a read-only output, which closes the phone-width bug below by
design (its PRs 3–4); the entry stays open here until that ships.

## Open bugs


- Quote page at phone widths: the A4 document (798px) makes the whole page scroll sideways and the control pane sits far below it (seen on `main` 2026-09-09 via `screenshot.mjs`, pre-existing — the editor is desktop-first). Decide: scale the document to fit, or accept and document.

- Lint warnings (oxlint, ratcheted at 24 total on 2026-09-09): incomplete effect deps in QuotePage.tsx/ContractPage.tsx, a ref read during render — see `npm run lint`

## Open feature ideas

- (none logged)

## Done

- 2026-12-21 — the customer quote page at `/quote/` ships with demo data only (PR 1 of [the shared-quote plan](../plans/quotes-shared-document.md), #242, started 2026-12-17): the page a customer will reach through a private link — quote, contract, signing, deposit and expired states — shown from a made-up quote at `/quote/#demo`; nothing is saved or sent. Its code (`app-src/src/modules/quotes/link/`) uses its own HE+AR i18n hook rather than the shell's `makeDictHook`, because it may import nothing from the staff app (ADR 0083; `link/boundary.test.ts` enforces it). Its PDF is its own A4 layout (`link/PrintDoc.tsx`), not a print of the screen: a first page per document that always fits one page on any paper, then a page per section, no block cut across two pages.
- 2026-12-17 — prices out of the public repo (step 0, task A): the four default quote lines open with empty prices (a new quote totals ₪0 until priced), the contract's cleaning- and late-fee defaults and the cleaning-fee note are empty, "add line" seeds an empty price, and the dev-preview fixtures carry plainly made-up quote money. Git history still holds the old values (public since 2026-07-08); not rewritten. The POS menu prices in `51_pos_menu.sql` (and the fixtures mirroring them) stay — the POS needs them.
- 2026-10-07 — `new Date()` was read during render in `Calendar.tsx` and `QuotesModule.tsx`'s day chip; oxlint 1.86's `react/purity` flagged both, taking the total to 26 and failing dependabot PR #111 against the cap of 24. Now one `useToday()` hook (read outside render; re-read just after midnight and when the tab becomes visible again) feeds the header chip and the calendar's today highlight (a prop). Total back to 24 under both 1.85 and 1.86. Not changed: the calendar's shown month does not follow a month rollover, and row chips / the waiting-payment split still read the live clock inside `format.ts` / `types.ts` helpers (both pre-existing).

- 2026-09-09 — `Toggle` in QuotePage.tsx was declared inside render (a new component identity per keystroke remounted the three toggles and dropped keyboard focus); hoisted to module scope. Found by the Step 3 lint pass.

- **2026-07-13 — follow-up: fixed the actual root cause of "confirmed" never matching
  real quotes, and reworked item reorder as real drag-and-drop** (same branch/PR cycle
  as the batch below, shipped as a second commit after user-reported regressions):
  - Root cause of both the calendar "confirmed only" filter and "waiting for payment"
    still not matching real quotes: `isConfirmed()` checked `event_confirmed`, a flag
    that's only ever set by the in-app contract-sign trigger — verified against
    production that 0 of 2 real `approved` quotes had it set, since staff approve
    quotes without generating/signing a contract in the app. Fixed `isConfirmed()` to
    check `status` (`approved`/`paid`) directly, with declined/expired always losing
    confirmed status regardless of a stale flag. This also fixes the "הכנות" prep-
    checklist chip, which had never shown on any real quote for the same reason.
  - Reworked line-item reorder from tiny up/down buttons to real pointer-based
    drag-and-drop (touch + mouse, no library) — row height unaffected by design (the
    handle fills the row's own height rather than adding to it); verified with real
    touch events (not just mouse) via CDP. Gate review caught and fixed an off-by-one
    in the insertion-index math on downward drags before ship.
- **2026-07-13 — batch of 9 bug fixes/small features** (branch
  `fix/quotes-batch-2026-07-13`), full gate run (simplify, code-review high, security-review,
  browser-verified in the preview harness):
  - Fixed calendar "confirmed only" filter showing nothing — it was always fed `liveQuotes`
    (excludes `status='paid'`), so a confirmed event vanished from the calendar the moment it
    was marked paid; now fed `activeQuotes` (excludes only archived)
  - PDF export now uses the quote number as the filename (sets `document.title` while the
    doc page is open)
  - Added a derived "waiting for payment" status (confirmed + event date passed + not paid,
    excluding declined/expired) — row tint, badge, and filter chip; see the note in
    [finance.md](finance.md) about superseding it with `finance.expected` later
  - New quotes auto-open the document page after the basic-info step instead of staying on
    the dashboard
  - Added up/down reorder for quote line items (mirrors the prep-checklist convention);
    extracted a shared `swapAdjacent()` helper used by both
  - Quotes table gained sortable date/price columns and a search box (customer/contact/
    phone/email/quote number)
  - New-quote creation warns (proceed/cancel) if another *active* quote already has that
    event date, regardless of status
  - Quotes table columns center-aligned except לקוח (customer) and הערות (notes), desktop
    only
