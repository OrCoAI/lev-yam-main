# Quotes — the shared quote

*Kickoff 2026-12-10 · **Gate 1 approved 2026-12-10** · branch `quotes-shared-document-kickoff` (this docs PR; one branch per PR
after it) · roadmap: a parallel track beside the Dec–Feb mandate, building since 2026-12-17 (ADR 0090)
([ADR 0082](../decisions/0082-quotes-shared-quote-runs-as-a-parallel-track-beside-the-dec-feb-mandate.md)) ·
tier: A (ADR 0015) — `supabase/`, the quotes module, `scripts/assemble-site.sh`,
`.github/workflows/` (smoke routes), `CLAUDE.md`*

## Why

A quote today is a document the owner sends. He types a flat list of lines onto a desktop-only
A4 sheet, the negotiation happens in a WhatsApp thread, the customer agrees by word, and a
contract is created by hand and marked "signed" after a PDF round trip. What that costs:

- **Booked events are closed outside the system.** The module log (2026-07-13) found that real
  approved quotes had no signed contract in the app — 0 of the 2 checked on production — so the
  flag that confirms an event was never set and those events never reached the shared calendar's
  data ([modules/quotes.md](../modules/quotes.md)).
- **The number the customer agrees to exists only in the browser.** Totals are computed in
  `QuotePage.tsx` and saved as given; the database checks none of it.
- **Nobody outside staff can reach a quote**, so every question and change goes through the
  owner's thumbs.
- **Nothing records what an event cost.** Finance can total income and expenses per event
  (`finance.event_pnl`), but no quote is linked to its costs and no screen shows the result.

The owner's concept (2026-12-10): the quote is a **working document shared with the customer**.
It is built from three verticals — מקום, אוכל, תוכן — shared by a private link, commented on by
the customer, edited by the owner, marked complete by both, and then turned automatically into a
contract the customer signs on the same link. The calendar shows every quote with its status.
Every approved quote carries its expenses per vertical, so the venue can see what each event earned.

## Outcome metric

| | |
|---|---|
| Metric | Deals closed through the link: (1) the share of quotes created after PR 9 ships that are published and shared by link; (2) contracts signed on the link (`sign_method = 'link'`) |
| Source | SQL counts over `quotes.quote_versions`, `quotes.share_links`, `quotes.contracts` and `quotes.approvals` — the query is written into this file in PR 11 |
| Baseline (today) | 0 and 0 on 2026-12-10 — no quote was ever shared by link, and the app never writes the signer columns |
| Target | (1) every new quote; (2) at least 1 contract, with no PDF round trip. Closed by the owner's fallback (approval by phone, paper signature) is counted separately, not as a miss |
| Check date | The day PR 9 reaches production + 28 days — the date is written here that day; `marketing-report` lists it when due |
| Verdict owner | owner |

Tracked beside it and judged at the next quarterly review, because a handful of quotes a month
cannot move them in four weeks: the quote-to-contract rate, days from sharing to signing, and the
share of held events that have expenses recorded.

## Scope

1. **Three verticals.** A new quote is built from מקום / אוכל / תוכן. Lines are picked from a
   saved list per vertical, kept in the database and managed in the module's settings, or typed
   as one-off lines.
2. **A phone-first editor** for the owner; the designed A4 sheet becomes a read-only output
   (PDF / print, and the contract's appendix).
3. **Published versions.** The customer sees only what the owner published, never the working copy.
4. **A private link, no login.** The owner switches it on and off and sends it by WhatsApp.
5. **The customer page** at `levyam.com/quote/`, working fully on a phone and on a PC, Hebrew
   and Arabic.
6. **Comments** per line, per section and per contract clause, from both sides; only the owner
   edits items, prices and clauses.
   **Change requests** on the event details: the customer can ask to change the customer name,
   the contact, the event type, the date, the hours or the number of participants. The request
   is shown beside the current value and takes effect only when the owner accepts it; nothing on
   the quote moves without the owner.
7. **Validity.** A "valid until" date per quote; the owner can extend it at any time, also after
   it passed.
8. **Two-sided approval** of one version, then **the contract generated automatically** from it.
9. **Signing on the link:** full name, ID or company number, a drawn signature; time, IP and
   device recorded; the owner's signature is added at that moment.
10. **The owner's fallback:** record the customer's approval with a note, or a paper signature
    with the signed file attached.
11. **"New" badges and WhatsApp by hand** for both sides; nothing is sent automatically.
12. **The calendar as the module's home screen,** every quote in its stage colour, with a legend
    and filters; the table is one tap away.
13. **A lead source** on each quote, picked at creation.
14. **Expenses per vertical** on every approved quote, saved once in the finance books and
    linked to the event; an expense already in finance can be attached instead of retyped.
15. **Profit on each quote:** income against expenses per vertical.
16. **The next step on every quote.** Each quote names one next step and whose turn it is — Lev Yam's,
    the customer's or nobody's. The home screen opens with the quotes waiting for Lev Yam; every row,
    the calendar and the quote screen show the same answer
    ([ADR 0091](../decisions/0091-a-signed-quote-is-paid-in-two-recorded-payments-and-every-quote-names-its-next-step.md)).
17. **Two recorded payments** on every signed quote: the deposit, then the balance. Each is recorded by
    the owner with the amount actually received, the date and the method; a quote is paid only when
    everything was received. The customer's page shows both as its third and fourth steps.

## Explicitly out of scope

- **Automatic messages** (WhatsApp API, email) — the notifications channel is Phase 4 work.
- **Customer accounts** — how people sign in is the community-tiers design's question (mandate
  step 2, ADR 0081); this work changes nothing about sign-up.
- **The venue-wide calendar** — stays in the deferred half of Phase 2; only its data is kept right.
- **An English customer page** — Hebrew and Arabic are the requirement (invariant 5).
- **Online deposit payment** — needs a payment provider and its own security work.
- **Re-sorting old quotes into verticals** — old quotes keep their flat list; signed contracts
  are never touched.
- **A server-side PDF** — the browser prints; a link-signed contract's record is the row
  ([ADR 0084](../decisions/0084-quotes-agreed-by-version-contract-generated-in-the-database-link-signed-record-is-the-row.md)).
- **Reports across quotes** — the data is stored in a form they can use; the reports are
  Dashboards v2 (Phase 5).
- **Estimated costs at quote time, and splitting one invoice across quotes** — an expense is
  actual money and belongs to one quote in full.
- **Moving "waiting for payment" onto `finance.expected` for old quotes** — quotes signed through this
  work are paid by fulfilling their two expectations (ADR 0091); old hand-approved quotes have no
  expectations to read and stay the open item in [modules/finance.md](../modules/finance.md).
- **Part-payments of the balance, and time-based reminders** — the balance is recorded in full, and a
  quote waiting on the customer returns to Lev Yam's list only when it expires.

## Schema, RLS, permissions

All new work goes into new numbered files. `30_quotes.sql` and `40_events.sql` are not edited
and not re-applied on a live tier. **No new permission keys** — the four `quotes.*` keys and the
existing `finance.*` keys cover everything. Every new table has RLS on; grants go to
`authenticated` only, except the link functions, which are granted to `service_role` only
([ADR 0083](../decisions/0083-a-customer-reaches-one-quote-through-a-private-link-own-surface-capability-access-through-one-function.md)).

| Object (file) | Purpose | Who |
|---|---|---|
| `quotes.catalog_items`, `quotes.lead_sources`; `quotes.quotes.lead_source_id` (62) | The saved list per vertical; lead-source options | read `quotes.view`, write `quotes.settings` |
| `quotes.compute_totals(content)` + trigger (62) | Totals computed in Postgres; the editor's preview is a tested mirror | — |
| `content.items[]` gains optional `vertical`, `name`, `catalog_id`; `content.layout = 'verticals'` | New quotes are vertical; anything else renders as today's flat list | existing policies |
| `quotes.project_quote` v2, `quotes.quote_board` view (63, 69) | An agreed quote holds its date in the events spine; the derived stage `draft · sent · agreed · signed · deposit paid · paid · declined · expired`, unseen counts, and **the next step with whose turn it is** — the one place that rule lives — for the calendar, the table and the quote screen | `quotes.view` |
| `settings.contract_template`, `quotes.generate_contract` (64) | The contract is built in the database from a template the owner edits | `quotes.settings` / `quotes.contracts` |
| `quotes.quote_versions`, `quotes.share_links`, `quotes.link_rate`; `valid_until`; `quotes.extend_validity` (65) | Immutable published versions; one link per quote; rate limits; validity | read `quotes.view` / `quotes.manage`; writes through functions only |
| `quotes.comments`, `quotes.change_requests` (66) | Comments anchored to a line, a section or a contract clause; a customer's requested change to one event detail (field, requested value, who asked, pending / accepted / declined, who decided) | read `quotes.view`; writes through functions |
| `quotes.approvals` (67) | Per version and side; method `link · owner · owner_manual` (note required) | read `quotes.view`; append-only through functions |
| `quotes.contract_signatures`; policies on the `quotes-docs` bucket (68, `50_storage.sql`) | Signer name, ID, drawn signature, time, IP, device; the uploaded signed file | read `quotes.contracts` only; immutable |
| `quotes.expenses`, `quotes.profit_by_quote` view; three quotes-owned finance categories (71) | One row per expense, each posted once to `finance.entries` with the event's id; income, expense and profit per quote and vertical | write `quotes.manage` **and** `finance.manage`; the money view needs `finance.view` |
| `quotes.payments`, `quotes.record_payment`, `quotes.void_payment` (71) | The deposit and the balance of a signed quote, each recorded once: amount received, date, method, reference. Recording fulfils the matching `finance.expected` row that signing planned and posts to the books; the quote becomes `paid` when nothing is left | write `quotes.manage` **and** `finance.manage`; read `finance.view` |
| Lockdown (72) | Contracts are born only through functions; "signed" requires a signature record or an uploaded file | — |

Rules the database enforces: a published version never changes; an approval belongs to one
version, so publishing a new one voids it; a quote with a published version becomes `approved`
only when both sides approved that version; signing writes the signature record, the status, the
signer fields, the content hash and the owner's signature in one statement, and a hash that does
not match what the customer was shown is refused; a change request never writes to the quote — accepting it is the owner's edit, and it reaches
the customer in the next published version; an expense posts exactly one finance entry and
a correction is a reversal, never an edit; the balance is recorded only after the deposit and only in full, a payment above what is left is refused, and `paid` is reached only through the payment that completes the total. The six stored status values do not change, so an old
client and old quotes keep working through every step.

`supabase/tests/rls_matrix.sql` gains, PR by PR: staff and anon denied on every new table; anon
and authenticated cannot execute any `link_*` function; the working copy is invisible through
the link; a switched-off link answers like an unknown one; rate limits hold; a new version voids
approvals; a change request cannot alter a quote and only a `quotes.manage` holder can decide one; extending reopens an expired quote; a direct flip to `approved` is refused for a
versioned quote; signing locks and a second signature is refused; the storage path prefix holds;
an expense needs both permissions and an approved quote, posts one entry, and a void nets to zero;
a payment needs both permissions and a signed quote, the balance is refused before the deposit and
refused in part, a second deposit is refused, and the next step of a quote in each stage is the
expected one.

## UI surface

- **Owner, `/app/quotes`:** `QuotesHome` (calendar by default) and `QuotesTable`; a phone-first
  `QuoteEditor` with a card per vertical and tabs for editing, the conversation, sharing and
  closing, the document, and — from approval on — expenses and profit. Settings gain the saved
  lists, the contract template, lead sources and the defaults. Old flat quotes keep today's page
  until PR 11.
- **Customer, `/quote/`:** a second Vite entry in `app-src/`, never under `/app`. One column on
  a phone; from about 1024px the document sits beside a fixed conversation-and-actions panel.
  The signature pad takes a finger or a mouse. No analytics, `noindex`, not in the sitemap.
- **Hebrew and Arabic** for all fixed text on both surfaces, through `makeDictHook`; document
  content stays as the owner entered it, and the contract text stays Hebrew.
- **Step zero screenshots:** 360 / 390 / 1280 for every owner screen, plus 1440 for the customer
  page, in both languages. **The owner approves a mock of the customer page on a real phone and
  on a PC before anything else is built** (PR 1).

## Build sequence

One PR at a time. PR 0 is documents only; PRs 1–11 are Tier A, each through the full gate
and staging.

| PR | Ships | Schema / function |
|---|---|---|
| 0 | This plan, ADRs 0082–0084, the roadmap line, the module log | — |
| 1 | The customer page as a mock with made-up data, built to the look approved on 2026-12-17 and with four steps (page shell, deploy allowlist, smoke check, signature pad, read-only A4 sheet, totals mirror); preview fixtures swapped to invented names | — |
| 2 | Saved lists and lead sources in settings; lead source at creation; totals in the database | `62_quotes_catalog.sql` |
| 3 | The vertical editor for new quotes; sample prices leave `defaults.ts` | — |
| 4 | Calendar home, stage colours, the next step on every quote and the "waiting for you" list, the projection fix | `63_quotes_spine.sql`, `69_quotes_board.sql` |
| 5 | Contract template in settings; generation in the database; fee figures leave `contract-defaults.ts`; the template wording is aligned with the customer page ("לב ים" and "עיקרי ההסכם" in place of "המשכיר" / "השוכר" / "טבלת הפרטים למילוי") — owner, 2026-12-17 | `64_quotes_contract_template.sql` |
| 6 | Publish, the share link, the read-only customer page, validity and extending it, WhatsApp buttons | `65_quotes_share.sql`, function `quote-link` |
| 7 | Comments, change requests on the event details, and "new" badges, both sides | `66_quotes_comments.sql` |
| 8 | Two-sided approval, the manual fallback, the contract on the link | `67_quotes_agreement.sql` |
| 9 | Signing on the link, the signed-file fallback, the countersigned copy | `68_quotes_signing.sql`, `50_storage.sql` |
| 10 | The two payments (deposit, balance) and the customer page's payment steps; expenses per vertical in the finance books; profit on each quote | `71_quotes_expenses.sql` |
| 11 | Lockdown, the old page and defaults files retired, close-out | `72_quotes_lockdown.sql` |

PR 10 depends only on PRs 3–4 and can be pulled forward if the owner wants to start recording
costs sooner. Each schema PR: `node supabase/tests/build-baseline.mjs --write`, apply to staging
by hand, `notify pgrst, 'reload schema'`, the grant audit, the staging sign-off, then production
on the owner's go-ahead. PRs 6–9 deploy the function on each tier after the schema and before the
client. Documents that change on the way: `CLAUDE.md` (the surface table and the smoke list, PR 1),
`docs/ARCHITECTURE.md` §1 / §2 / §6b, `docs/MODULE-TEMPLATE.md`, `supabase/README.md`,
`scripts/check-tier.mjs` (a rule for `app-src/quote/`), [modules/quotes.md](../modules/quotes.md),
[modules/finance.md](../modules/finance.md) (PR 10).

## Prerequisites and checkpoints

| When | What | Who |
|---|---|---|
| Before PR 2's staging apply | The staging database password reset — the management API cannot log in to staging (found 2026-12-10; the first task of the mandate's hygiene step). PRs 0–1 do not need it | owner, hygiene step |
| Before PR 6, the first link PR | A re-check against the community-tiers design (mandate step 2), which plans a customer-facing link of its own and decides how people sign in. If its ADR identifies customers differently, that is raised before PR 6 is built. The signed and closed states of the customer page are where a tier's "next step" would go | Claude raises, owner decides |
| Before PR 9 reaches production | A lawyer's word on the drawn signature, on storing ID numbers and on the privacy line shown before signing | owner |
| At the first link-signed contract | PITR revisited ([ADR 0002](../decisions/0002-pitr-deferred-until-20-signed-contracts.md)) | owner |

## Product defaults

Approved with this plan: validity starts at 14 days, set at the first publish, and the number is
a setting; an expired link shows the last version read-only with a WhatsApp button; a declined,
archived or switched-off link shows a closed card with no data; a link lives until the event
date + 30 days; a typed name is required to comment or to approve; the customer cannot withdraw
an approval and has no decline button; after signing nothing changes — a change is a new quote;
the customer never sees the working copy, older versions, the stored phone or email, or anything
about expenses; a quote becomes `paid` when the owner records the payment that completes the total (two
records, deposit then balance; no online payment), and collecting the balance becomes Lev Yam's task
on the event day; the two approvals come in either order; the contract's clauses open folded and
the customer may sign without opening them (owner, 2026-12-17); an old flat quote keeps the manual `paid` step; the fallback upload accepts PDF, JPG or PNG up to
10 MB; profit is income before VAT (the quote's discount spread across the verticals) less the
expenses as entered.

## Rollback

Per quote: the link switch. For everything: `settings.sharing_enabled = false`, with no deploy;
the hard stop is deleting the `quote-link` function, which leaves no outside path to quotes at
all. The module then works as the owner editing, a PDF sent by hand, and the two fallbacks. Every
PR reverts on its own. The version, approval, signature and expense tables are never dropped,
and posted finance entries stay in the books.

## Checks

- **Roadmap:** not in the mandate (ADR 0081). The conflict was raised at kickoff;
  the owner decided it runs in parallel (ADR 0082) and it is listed as a parallel track. ADR 0087 then
  held the build until March; on 2026-12-17 the owner started it now (ADR 0090). The
  deferred Phase 2 line "confirmed quote events in the same calendar" stays deferred — this work
  fixes only the projection gap under it.
- **Architecture:** invariants walked. (1) RLS on every new table; the link tables have no client
  policy at all. (2) The service role appears only in the `quote-link` function, with
  function-scoped grants. (3) Tokens, signatures and ID numbers live in the database only; the
  sample prices and fee figures now in the repo are removed by this work. (4) Totals, version
  immutability, approvals, signing and expense posting are enforced in Postgres. (5) Hebrew and
  Arabic on both surfaces; document content as entered. (6) No public content table; quote
  events stay internal. (7) Old quotes, the old page and the six statuses keep working until
  PR 11. (8) The roadmap line is added. §6: money through the finance spine, lifecycle through
  the events spine. **Verdict: holds,** with ARCHITECTURE §1 / §2 amended to describe the new
  surface and the link holder (ADR 0083).
- **Vision:** serves **Operate** (run the venue: quotes, contracts, what an event earned) and is
  the first step of **Join** — a guest acts on the platform. Principle 7 (evolution, not
  revolution) shapes the build order; principle 6 (real numbers, tightly guarded) is why profit
  needs `finance.view`; principle 3 (one login, roles decide) is not touched — no account is
  created. **Verdict: aligned,** with one named touch-point: the community-tiers design.

## Open questions

- **Blocking:** none.
- **Non-blocking:** the four checkpoints above; and three things only real devices answer, planned
  for PR 1 — whether WhatsApp keeps the `#` part of a link on iOS and Android, whether print works in
  the browser WhatsApp opens, and which forwarded-IP header the function can trust. PR 1 shipped
  (2026-12-21) without them: the mock has no real link and no function. They are checked in PR 6,
  the first PR with a real link.

## Decisions made on the way

| Date | Decision | ADR |
|---|---|---|
| 2026-12-10 | Runs in parallel with the Dec–Feb mandate | [0082](../decisions/0082-quotes-shared-quote-runs-as-a-parallel-track-beside-the-dec-feb-mandate.md) |
| 2026-12-10 | Private link, no login; its own surface at `/quote/`; access through one function; no analytics on the page | [0083](../decisions/0083-a-customer-reaches-one-quote-through-a-private-link-own-surface-capability-access-through-one-function.md) |
| 2026-12-10 | Agreed version by version; contract generated in the database; the link-signed record is the row; the owner's signature added at the customer's signing; fallbacks recorded as the owner's | [0084](../decisions/0084-quotes-agreed-by-version-contract-generated-in-the-database-link-signed-record-is-the-row.md) |
| 2026-12-10 | The customer comments, only the owner edits; saved lists per vertical in the database; calendar as home; badges and WhatsApp by hand; the customer page works on a phone and on a PC; a valid-until date the owner can extend; comments per contract clause; lead source in; expenses in the finance books with profit per quote | this plan |
| 2026-12-10 | On the mock: the event details are six tidy tiles, and a customer's edit to one is a **request the owner accepts** — chosen over saving at once, over per-person lines following the count, and over keeping the details read-only | this plan |
| 2026-12-17 | The build starts now, beside the mandate, not from March; the mandate's deadline and "mandate first" stand | [0090](../decisions/0090-quotes-track-builds-now-beside-the-mandate-not-from-march.md) |
| 2026-12-17 | On the two mocks, approved that day: every quote names its next step and whose turn it is; two recorded payments, deposit then balance, through the finance spine; "deposit paid" is a derived stage; the balance is Lev Yam's task on the event day; approvals in either order; four steps on the customer's page; the customer page's look | [0091](../decisions/0091-a-signed-quote-is-paid-in-two-recorded-payments-and-every-quote-names-its-next-step.md) |
| 2026-12-20 | On PR 1's review rounds: after the signing every section of the page folds to its heading; the PDF is its own designed A4 document, not a print of the screen — a first page per document, then each section on a new page, no block cut across two pages, and the word "נספח" nowhere | this plan |
| 2026-12-21 | A document's first page always prints as one page: Chromium, which prints the A4 page asked for and reports its height, keeps the full first page and fills it; every other browser (Safari, every iPhone browser) gets a compact first page that fits Letter paper and added margins | this plan |
| 2026-12-21 | PR 2: the totals of a quote are computed by the database (`quotes.compute_totals`, a trigger on every write of the content or a total); a quote's stored total is always its lines' total. Old flat quotes keep the old page's rule (the total to the whole shekel), computed exactly — so the rare quote whose total lands on half a shekel, where the old page's floating point rounded down, gains ₪1 on its next save, and the deposit shown on an old quote is now taken from the rounded total (as the events spine plans it), so it can move by up to ₪1; a value of more than 200 characters, twelve whole digits or twenty decimals is refused; new vertical quotes round every amount to the agora. The owner screens show a mirror held to the same vectors as the database. Removing a saved item or a lead source archives it. The lead source is required on a new quote whenever one exists. The saved lists are their own screen, `/quotes/lists`, as on the mock. The expenses and lockdown files become `71_` and `72_`: the hygiene step took `70_` | this plan |
| 2026-12-10 | The names in the preview fixtures are invented; the sample prices and fee figures in `defaults.ts`, `contract-defaults.ts` and `dev/fixtures.ts` are removed inside this work | this plan |

## Verification

Per PR: the local Supabase stack (`supabase start && supabase db reset`), `supabase functions
serve` from PR 6 on, Node 22 `npm run dev`; `npm run lint`, `npm test`, `npm run build`;
`scripts/verify/screenshot.mjs` on the owner routes and on `localhost:5174/quote/#<token>`;
the RLS matrix to `RLS MATRIX: ALL ASSERTIONS PASSED`; the gateway by curl (no Origin 403, GET
405, unknown token 404, oversize 413, rate limit 429, stale version 409); then the gate and a
staging click-list on two phones and a PC browser — the owner logged in, the customer on the link.

### Carried into later PRs (from PR 1's reviews)

- **PR 6** — `connect-src` is derived per tier from `VITE_SUPABASE_URL`: the exact origin, and the
  build fails if the variable is unset.
- **PR 6** — the gate's verify for this surface runs against `vite preview`, because the dev server
  serves no CSP.
- **PR 6** — the demo is compiled out of the production build once real links exist.
- **PR 6** — rate limits per IP and per link.
- **PR 6** — `sealed` gates the fetch itself: a framed page never calls the function.
- **PR 6** — a `hashchange` on a real link closes the page or reloads it from scratch; it never
  swaps in the demo.
- **PR 6** — when the page gains its `fetch` and a `connect-src`, the expected policy and the
  forbidden-token list in `scripts/check-quote-build.mjs` change in the same PR.
- **PR 7** — never `dangerouslySetInnerHTML` or markdown on this page: it shares an origin with the
  staff session.
- ~~**PR 2** — credit lines or three-decimal quantities need the rounding edges of the totals revisited.~~ Done in PR 2: the database and its mirror compute in exact decimals, round half up (as `Math.round`, negatives included), and the shared vectors cover a fractional quantity and a sub-agora price.
- **PR 6** — the page never rewrites a real link's fragment and never puts the token in the title,
  the WhatsApp text, an error message or telemetry.
- **PRs 8–9** — the approved, signed and deposit states render only from the function's response,
  never optimistically.
- **PR 9** — the function accepts a signature only as a size-capped `data:image/png;base64,…` and
  re-encodes it; the owner's view never puts a stored URL in `<img src>`.
- **PR 9** — the ID number is never logged, and its format is validated server-side.
- **PR 9** — the drawn signature is cleared from memory once the server confirms it.
- **PR 3** — the vertical layout reads quantities and prices strictly: a value that is not a
  number (or a plain numeric string) is refused, not read as 0 the way `quotes.num` reads an old
  flat quote's text (from PR 2's review).
- **PR 6** — the customer page shows the totals the database computed for the published version;
  `link/totals.ts` stays the display mirror only.
- **PR 11** — the five total columns of `quotes.quotes` become unwritable by clients (column
  grants), so the totals trigger keys on the content alone; consider requiring a lead source on
  insert in the database at the same time, and range checks on the stored totals (a deposit
  percent between 0 and 100, no negative total — none exist today; check the live rows first).
- **Open** — a keyboard alternative for the signature pad; an Arabic web font.

## Close-out

*(appended when done — CLAUDE.md "Roadmap item close-out")*

## Outcome check

*(appended on the check date: metric value vs target, verdict, what it changes)*
