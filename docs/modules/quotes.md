# Quotes — module log

Live at `/app/quotes`. Schema: `supabase/schema/30_quotes.sql`. UI:
`app-src/src/modules/quotes/`. Background:
[plans/quotes-module.md](../plans/quotes-module.md).

See [README.md](README.md) for how this file works — bugs/small features only; anything
touching schema, permissions, or the events/finance spine graduates to a `docs/plans/` plan.

**Note:** `~/lev-yam-quotes` (the original local app) is archived read-only — don't revive
it for fixes; everything now happens in this module.

**Initiative open (2026-12-10):** the shared quote —
[plans/quotes-shared-document.md](../plans/quotes-shared-document.md). Everything left of it ships as
one PR from the branch `quotes-shared-quote` (ADR 0095); the stage table in the plan says how far it is.
The entries below dated "on the branch" are built and committed there, and reach `main` with that PR.

## Open bugs

- Lint warnings (oxlint, ratcheted at 15 total on 2026-12-22): a set-state-in-effect in ChecklistModal.tsx — see `npm run lint`

- A contract in print runs on for as many pages as its clauses need, with a white strip at the top and bottom of every page after the first (the page margin; Chrome paints none on the cream sheet). Read as a margin; left as is until the owner's look at the end.
- A very long quote in print (the new A4 sheet, about 25 lines and up): the pages after the first start at the top edge of the paper, with no top margin. Lines are never cut in half and the summary and footer stay whole. Chrome does not paint a page margin, so a margin there prints as a white strip on the cream sheet; left as is until someone prints such a quote.
- The quote screen, a save that failed with no connection (the red "not saved" line with "try again"): the back link asks before leaving and the browser asks on close or refresh, but the platform's own links (the logo, sign-out) and the browser's Back button leave without asking, and the kept change is dropped. Needs a navigation guard in the shell (the app's router has none) — on the shared-quote plan for stage 9 at the latest; found by stage 1's third review round, 2026-12-21.
- The quote screen's save line, two rare cases (stage 1's fourth review round, 2026-12-21): a change that was stored but whose answer was lost on a weak connection is shown as "the save failed, the quote was reloaded as stored" although the reloaded quote holds the change; and when one run of saves has both a refused change and a change kept for lack of a connection, only the kept one's reason is shown — the refused one just returns to its stored value on the screen.

## Open feature ideas

- A saved item is taken as "priced per person" from its wording ("לאדם", "للشخص" …): picking it starts the line's quantity at the number of participants. A checkbox on the saved item would say it outright; today the owner corrects the quantity on the line.
- The owner's A4 sheet is written in Hebrew only. Whether the document tab should show the customer page's own printed document — and with it the Arabic one — is decided in the sharing stage of the shared-quote plan (stage 3).

## Done

- 2026-12-23 (on the branch, stage 8 of the shared quote) — **the home says what to do now.** The module opens on "מה עליך לעשות עכשיו", the quotes waiting for Lev Yam, late ones first; under it the calendar (dots on a phone, names on a computer, ● for our turn) beside the picked day's quotes or the coming events, and the table one tap away. Every quote carries its stage in colour, whose turn it is and its next step. The quote screen opens with that step on a card, with a button to where it is done or a WhatsApp reminder when it is the customer's, and under it the step the customer is at. The rule is the database's (`quotes.next_step`, `72_quotes_board.sql`). An agreed quote now holds its date in the events calendar; approving used to cancel it (`63_quotes_spine.sql`). The preparations list opens from the quote screen too, and "back" returns to the home as it was left.
- 2026-12-23 (on the branch, stage 7 of the shared quote) — **the money of a quote.** Once signed, the share tab opens with a payments card: the total, received and left, and a row for the deposit and the balance. Each is recorded once (amount, date, method, optional reference, and a tick that the money came in), posts to finance, and can be taken back, which writes a reversal. The quote becomes "paid" by itself when nothing is left; the status select no longer offers it. The customer's link follows: deposit due, balance left, all paid. A new tab, "רווח", for holders of `finance.view`: income, expenses and profit per vertical, expenses written here or attached from finance. Schema `71_quotes_money.sql`.
- 2026-12-23 (on the branch, stage 6 of the shared quote) — **the contract is signed.** Once both sides agreed, the link shows the contract with its parties and the customer's declaration, and a sign form: full name, ID or company number, a signature drawn with a finger or the mouse, and "I read it". The page turns signed only when the function says so: both signatures, the time, and the signed copy as a PDF; Lev Yam's signature is added at that moment, from settings. A contract or quote changed since the page read it is refused, as is signing while the quote holds changes not yet published — the contract screen says why. On the contract screen a signed contract shows its signing: who, when, how, and for the link the ID number, the version, the address, the device and the signature as drawn; the countersigned sheet carries both signatures. Without a link signing, "נחתם על נייר?" uploads the signed file (PDF, JPG or PNG, up to 10 MB) and records the signer — the status select no longer offers "signed". A signed or paid quote's lines and totals can no longer change, no total goes below zero and no deposit past 100%. Schema `68_quotes_signing.sql` and `50_storage.sql` (the signed files' bucket); the Edge Function `quote-link` gains the action `sign`.
- 2026-12-22 (on the branch, stage 5 of the shared quote) — **both sides agree on the quote.** The share tab has an approval card for the version the customer sees: "אישור מצדנו" for Lev Yam, and the customer's state — approved on the link (with the name they typed), approved by phone (recorded here with a required note of how), or waiting; the card says what stands in the way, in the database's words (something not yet published, the validity, an empty contract template). The two come in either order; when both have approved, the quote turns "approved" and its contract is built from the quote as it was published, and a contract card links to it. On the link the customer approves with their name, then sees "waiting for Lev Yam" or, once both agreed, the contract with its key facts (no phone or e-mail) and comments under its clauses; signing stays on WhatsApp until stage 6. Publishing a new version, after a confirm, voids both approvals and deletes a contract not yet signed. Schema `67_quotes_agreement.sql` (and small changes to `64`, `66`); the Edge Function `quote-link` gains the action `approve`.
- 2026-12-22 (on the branch, stage 4 of the shared quote) — **the customer and Lev Yam talk on the quote.** On the link the customer writes under a line or on the quote as a whole, and taps an event detail to ask for a change (customer, contact, type, date, hours, participants); a request can be taken back. The quote screen has a new tab, "שיחה", with a count of what waits: the change requests first, each beside the current value, with "אישור" (writes it into the quote — the customer sees it in the next published version) and "דחייה"; then a card per thread with a reply, "סימון כטופל" and the handled threads last. On the edit tab a requested detail carries a "הלקוח ביקש" tag and a line its message count; both open the conversation. A reply from Lev Yam is marked new on the link until the customer's next visit. Writing needs an open link and the latest version; a link writes ten times a minute; a quote holds 500 messages — the customer stops at 400 of theirs or 450 in all, so Lev Yam can always answer — and 200 requests; text that hides or turns around what Lev Yam reads is refused. Schema `66_quotes_comments.sql`; the Edge Function `quote-link` gains the actions `comment` and `request`.
- 2026-12-22 (on the branch, stage 3 of the shared quote) — **a quote can be shared by a private link.** The quote screen has a third tab, "שיתוף": "פרסום גרסה" copies the quote as it is stored into the next version (an optional note says what changed) — the customer sees only published versions, never the working copy; "יצירת קישור" makes the quote's link, which can be copied, sent by WhatsApp to the quote's phone, switched off and on, or replaced (the old address stops at once); the tab says whether the customer opened the latest version. Validity: the first publish sets it (14 days, changeable in settings); it can be extended at any time, also after it passed, which reopens the quote. Settings has one switch, "שיתוף הצעות בקישור", that closes every link at once — off by default. The customer page at `/quote/#<address>` reads the published version through the new Edge Function `quote-link`, read-only; approval is by WhatsApp until stage 5. Schema `65_quotes_share.sql`.
- 2026-12-22 (on the branch, stage 2 of the shared quote) — **the contract is built in the database.** "צור הסכם" calls `quotes.generate_contract`: the contract takes its clauses, its fee lines, the company, the signer and the declaration from the template, its event details from the quote, and keeps a copy of the quote as its appendix. The template is edited on its own page, "תבנית ההסכם" (`/app/quotes/template`, from settings). The contract screen is rebuilt phone-first: an edit tab (the lines of "עיקרי ההסכם" — those from the quote read-only, the template's with a value and note per contract — and the clauses: edit, add, delete, reorder), "refresh from the quote" (keeps the text), "build again from the template", and a document tab with the A4 contract and its appendix, printed to a PDF. The wording is the customer page's ("לב ים" / "הלקוח", "עיקרי ההסכם"); a contract written by the old page is shown as written and can only be rebuilt. Lev Yam's signature is not copied into the contract any more; "with Lev Yam's signature" adds it to a print. `contract-defaults.ts` is deleted. The save line, the retry and the leave guard are the quote screen's (`useSaveQueue.ts`, `SaveLine.tsx`). "צור הסכם" on a quote that already has a contract is refused rather than rebuilding it; building needs `quotes.view` as well as `quotes.contracts`.
- 2026-12-22 (on the branch) — lint cap lowered from 17 to 15: the old contract page's warnings went with it.

- 2026-12-21 (on the branch, stage 1 of the shared quote) — **the new quote screen replaces the old page.** `QuoteEditor` at `/app/quotes/:id`, phone-first: an event-details card, a card per vertical with lines picked from the saved lists or typed freely, and a price summary (discount, VAT, deposit); every change saves at once. The A4 sheet is a read-only tab that scales to the screen and prints on one page. A quote written before this (the flat layout) opens read-only in its old A4 design (`FlatSheet`): view, print, status and notes; its lines and prices are no longer editable (ADR 0095). The default terms, cancellation text and deposit percent moved from code into settings ("ברירות מחדל"). Each quote keeps its own terms and cancellation text, edited on the same tab. A vertical quote's quantities, prices and rates are read strictly by the database (`quotes.strict_num`, `quotes.strict_amount`): a value that is not a plain number, or one finer than its column stores (two decimals; the VAT rate three), is refused, not read as zero or rounded. A save that fails without a connection keeps what was typed, says it is not saved and offers "try again" (`save-queue.ts`). A saved PDF is named by the quote number, as before. `QuotePage.tsx` and `defaults.ts` are deleted.
- 2026-12-21 (on the branch) — closed by the new screen: *"Quote page at phone widths: the A4 document (798px) makes the whole page scroll sideways and the control pane sits far below it"* (open since 2026-09-09). The editor is cards at phone width and the sheet scales to fit; no sideways scroll at 360 / 390 / 1280 in either layout.
- 2026-12-21 (on the branch) — lint cap lowered from 22 to 17: the old page's warnings (incomplete effect deps, a ref read during render) went with the file.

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
