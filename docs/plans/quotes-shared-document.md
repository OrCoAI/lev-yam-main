# Quotes — the shared quote

*Kickoff 2026-12-10 · **Gate 1 approved 2026-12-10** · **live 2026-12-24** (#257), customer links on in
production since 2026-12-24 ([ADR 0101](../decisions/0101-customer-links-stay-on-in-production-before-the-community-tiers-decision.md)) · shipped as **one PR**, built in gated stages with one owner check at the end
([ADR 0095](../decisions/0095-the-rest-of-the-shared-quote-ships-as-one-pr-one-owner-check-at-the-end.md)) · roadmap: a parallel track beside the Dec–Feb mandate, building since 2026-12-17 (ADR 0090)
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
| Metric | Deals closed through the link: (1) the share of quotes created after sharing is switched on in production that are published and shared by link; (2) contracts signed on the link (`quotes.contract_signatures.method = 'link'`) |
| Source | The query under this table, over `quotes.quotes`, `quote_versions`, `share_links`, `contract_signatures` and `approvals` |
| Baseline (today) | 0 and 0 on 2026-12-10 — no quote was ever shared by link, and the app never writes the signer columns |
| Target | (1) every new quote; (2) at least 1 contract, with no PDF round trip. Closed by the owner's fallback (approval by phone, paper signature) is counted separately, not as a miss |
| Check date | 2027-01-21 (sharing on since 2026-12-24, ADR 0101); `marketing-report` lists it when due |
| Verdict owner | owner |

The query — `since` is the day sharing was switched on in production, and the counts leave no customer's name:

```sql
with since as (select date 'YYYY-MM-DD' as d),
     made as (select q.id from quotes.quotes q, since where q.created_at >= since.d and quotes.is_vertical(q.content)),
     shared as (select m.id from made m
                where exists (select 1 from quotes.quote_versions v where v.quote_id = m.id)
                  and exists (select 1 from quotes.share_links l where l.quote_id = m.id)),
     signed as (select s.quote_id, s.method from quotes.contract_signatures s, since where s.signed_at >= since.d)
select (select count(*) from made)                                                          as quotes_made,
       (select count(*) from shared)                                                        as shared_by_link,
       (select count(*) from signed where method = 'link')                                  as signed_on_link,
       (select count(*) from signed where method = 'paper')                                 as signed_on_paper,
       (select count(distinct a.quote_id) from quotes.approvals a, since
         where a.side = 'customer' and a.method <> 'link' and a.created_at >= since.d)      as approved_outside_the_link;
```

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
| `quotes.project_quote` v2, `quotes.quote_board` view (63, 72) | An agreed quote holds its date in the events spine; the derived stage `draft · sent · agreed · signed · deposit paid · paid · declined · expired`, unseen counts, and **the next step with whose turn it is** — the one place that rule lives — for the calendar, the table and the quote screen | `quotes.view` |
| `settings.contract_template`, `quotes.generate_contract` (64) | The contract is built in the database from a template the owner edits | `quotes.settings` / `quotes.contracts` |
| `quotes.quote_versions`, `quotes.share_links`, `quotes.link_rate`; `valid_until`; `quotes.extend_validity` (65) | Immutable published versions; one link per quote; rate limits; validity | read `quotes.view` / `quotes.manage`; writes through functions only |
| `quotes.comments`, `quotes.change_requests` (66) | Comments anchored to a line, a section or a contract clause; a customer's requested change to one event detail (field, requested value, who asked, pending / accepted / declined, who decided) | read `quotes.view`; writes through functions |
| `quotes.approvals` (67) | Per version and side; method `link · owner · owner_manual` (note required) | read `quotes.view`; append-only through functions |
| `quotes.contract_signatures`; a content-hash column on `quotes.contracts`; policies on the `quotes-docs` bucket (68, `50_storage.sql`) | Signer name, ID, drawn signature, time, IP, device; the uploaded signed file | read `quotes.contracts` only; immutable |
| `quotes.expenses`, `quotes.quote_money` (a function, not a view: the tables have no reader but the functions); three quotes-owned finance categories (71, `71_quotes_money.sql`) | One row per expense, each posted once to `finance.entries` with the event's id; income, expense and profit per quote and vertical | write `quotes.manage` **and** `finance.manage`; the money view needs `finance.view` |
| `quotes.payments`, `quotes.record_payment`, `quotes.void_payment` (71) | The deposit and the balance of a signed quote, each recorded once: amount received, date, method, reference. Recording fulfils the matching `finance.expected` row that signing planned and posts to the books; the quote becomes `paid` when nothing is left | write `quotes.manage` **and** `finance.manage`; read `finance.view` |
| Lockdown (73) | Contracts are born only through functions; "signed" requires a signature record or an uploaded file | — |

Rules the database enforces: a published version never changes; an approval belongs to one
version, so publishing a new one voids it; a quote with a published version becomes `approved`
only when both sides approved that version; signing writes the signature record, the status, the
signer fields, the content hash and the owner's signature in one statement, and a hash that does
not match what the customer was shown is refused; a change request never writes to the quote — accepting it is the owner's edit, and it reaches
the customer in the next published version; an expense posts exactly one finance entry and
a correction is a reversal, never an edit; the balance is recorded only after the deposit and only in full, a payment above what is left is refused, and `paid` is reached only through the payment that completes the total. The six stored status values do not change, so an old
client and old quotes keep working through every step.

`supabase/tests/rls_matrix.sql` gains, stage by stage: staff and anon denied on every new table; anon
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
  lists, the contract template, lead sources and the defaults. Old flat quotes open read-only in the
  new screen (view, print, status, notes, the manual `paid` step) through `FlatSheet`, which keeps
  their A4 design; the old page (`QuotePage.tsx`) and `defaults.ts` were deleted in stage 1 (ADR 0095).
- **Customer, `/quote/`:** a second Vite entry in `app-src/`, never under `/app`. One column on
  a phone; from about 1024px the document sits beside a fixed conversation-and-actions panel.
  The signature pad takes a finger or a mouse. No analytics, `noindex`, not in the sitemap.
- **Hebrew and Arabic** for all fixed text on both surfaces, through `makeDictHook`; document
  content stays as the owner entered it, and the contract text stays Hebrew.
- **Step zero screenshots:** 360 / 390 / 1280 for every owner screen, plus 1440 for the customer
  page, in both languages. **The owner approves a mock of the customer page on a real phone and
  on a PC before anything else is built** (PR 1).

## Build sequence

PR 0 (documents) and PR 1 (the customer page as a mock) shipped one at a time. **Everything after them
ships as one PR** ([ADR 0095](../decisions/0095-the-rest-of-the-shared-quote-ships-as-one-pr-one-owner-check-at-the-end.md)):
one branch, `quotes-shared-quote`; one commit per stage; every stage commit through the full gate on its
own diff; `main` merged in at the start of each stage; one stage per session. The owner checks once, at
the end. Tick a stage here when its commit lands.

| # | Stage (the old PR) | Ships | Schema / function | Done |
|---|---|---|---|---|
| 0 | Prepare | `main` merged in; ADR 0095; this section | — | 2026-12-21 |
| — | Saved lists (2) | Saved lists and lead sources; lead source at creation; totals in the database | `62_quotes_catalog.sql` | 2026-12-21 |
| 1 | New quote screen (3) | `QuoteEditor`, phone-first: the event-details card, a card per vertical, the picker from the saved lists, free lines, the price summary; `content.layout = 'verticals'`, read strictly; the read-only A4 document tab; default texts move from `defaults.ts` into `settings.quote_defaults` (editable in settings); old flat quotes open read-only through `FlatSheet`; `QuotePage.tsx` and `defaults.ts` deleted | `62` amended (`strict_num`, `strict_amount`, the vertical discount and VAT-switch rules, the defaults seed) | 2026-12-21 |
| 2 | Contract (5) | The contract template on its own page, `/quotes/template` (reached from settings); generation in the database (`quotes.generate_contract`) with the quote as it stood as its appendix; one contract's text edited through `quotes.save_contract_text`; the contract screen rebuilt phone-first (edit tab, document tab with the appendix, print); `contract-defaults.ts` deleted; wording aligned with the customer page ("לב ים" / "הלקוח" and "עיקרי ההסכם" in place of "המשכיר" / "השוכר" / "טבלת הפרטים למילוי" — owner, 2026-12-17) | `64_quotes_contract_template.sql` | 2026-12-22 |
| 3 | Sharing (6) | Publish; the share link (on / off, replace, copy, WhatsApp); validity and extending it; the customer page reads a real link, read-only | `65_quotes_share.sql`, function `quote-link` (`view`, `seen`) || 2026-12-22 |
| 4 | Conversation (7) | Comments, change requests on the event details, "new" badges, both sides | `66_quotes_comments.sql`; actions `comment`, `request` || 2026-12-22 |
| 5 | Agreement (8) | Two-sided approval in either order, the manual fallback, the contract on the link | `67_quotes_agreement.sql`; action `approve` | 2026-12-22 |
| 6 | Signing (9) | Signing on the link, the signed-file fallback, the countersigned copy | `68_quotes_signing.sql`, `50_storage.sql`; action `sign` | 2026-12-23 |
| 7 | Money (10) | The two payments (deposit, balance) and the customer page's payment steps with a real "paid" state; expenses per vertical in the finance books; profit on each quote | `71_quotes_money.sql` | 2026-12-23 |
| 8 | Home (4) | The calendar as the home, the table one tap away, the "what you need to do now" list, stage colours, the next step on every quote, the projection fix | `63_quotes_spine.sql`, `72_quotes_board.sql` | 2026-12-23 |
| 9 | Close (11) | The lockdown with its tested undo script: contracts written only through functions, "signed" only with its record, a quote's writable columns named one by one, and what a client may write in them checked in the database; a navigation guard in the shell; the module's dictionary on `makeDictHook`; the grant audit reads `service_role` on `quotes`; the documents below | `73_quotes_lockdown.sql`, `supabase/undo/73_quotes_lockdown_undo.sql` | 2026-12-23 |

**Carried from stage 1's security review (2026-12-21):** "locked after signing or payment" is a rule of the
screen only until the lockdown, and the database still takes a negative quantity, a discount or deposit
above 100% and a VAT rate above 1 through the API (the screen refuses to open such a quote for editing,
and no screen shows a number the database did not compute). Stage 9 closes all of it; the parts that
feed money — a signed or paid quote's lines unchangeable, the deposit percent at most 100, a total of
zero or more — are built **no later than stage 6 (signing)**, so signing and the payments of stage 7
never rest on a rule the database does not hold. The second review round added one line for stage 9: no screen writes a
flat body any more, yet the API still takes one under the old page's lenient rule (a rate rounded, not
refused) — the lockdown refuses a write that sets or keeps a flat body's lines. The third round added one for the
shell: a save that failed with no connection is kept on the quote screen and guarded by the back link and
the browser's close, but the platform's own links and the browser's Back button leave without asking —
a navigation guard in the shell, built **no later than stage 9**. All of it is closed: the money parts in stage 6, the
rest in stage 9.

The home comes late on purpose: its stage and next-step rules read versions, links, approvals, signatures
and payments, which stages 3–7 create — which is also why the board file is numbered after them. `69_` is
left unused; `70_` is the hygiene step's.

**After stage 9, in this order:** (1) a review of the whole branch against `main` for what crosses stages
— the link function end to end, the money path from signing to the books, the lockdown against every
writer **(done 2026-12-23**, ADR 0096 and the decisions table**)**; (2) the owner's localhost check — one quote through its whole life, then the calendar, an old
quote, Arabic and the PDFs; (3) staging — files 62–73 and the changed `50_storage.sql` by the management API, one call per file, in the
order of `supabase/README.md`,
`notify pgrst, 'reload schema'`, the grant audit, the function, the branch onto `staging`, the owner's
click-list on two phones and a PC with sharing on; (4) production on the owner's go-ahead, at a quiet
hour — files 62–72 and `50_storage.sql`, the function, `sharing_enabled` confirmed false, file 73, the grant audit, then the
merge, all in one sitting. From 68 until the client's deploy the old page cannot save a signed quote; from 73, about ten
minutes, it can save no quote's details or lines and make or sign no contract. Reading, printing, statuses and notes keep
working. **Between the first file and the merge no other production deploy may run:** `main` does not have these files yet,
so its grant audit would fail. Stay clear of the nightly run (22:30 UTC), publish no event meanwhile (it starts a deploy),
and re-run any deploy that failed in between; a counts-only dry run of the projection fix is shown to the owner first; (5) the close-out.

**One rehearsal on staging after stage 3,** Claude's own: files 62–65, the function and the branch go to
staging to learn what only a real tier shows — the function deploy, the page's `connect-src`, CORS from
`staging.levyam.com`, which forwarded-IP header can be trusted, and whether WhatsApp keeps the `#` part
of a link on iOS and Android (one tap by the owner on his phone).

Documents that change on the way: `docs/ARCHITECTURE.md` §1 / §2 / §6b, `docs/MODULE-TEMPLATE.md`,
`supabase/README.md` (deploying a function), `CLAUDE.md` (the surface row), [modules/quotes.md](../modules/quotes.md),
[modules/finance.md](../modules/finance.md).

## Prerequisites and checkpoints

| When | What | Who |
|---|---|---|
| ~~Before the first staging apply~~ | ~~The staging database password reset~~ — done in the hygiene step (2026-12-21) | — |
| Before sharing is switched on in production *(now owed while it is on, ADR 0101)* | A re-check against the community-tiers design (mandate step 2), which plans a customer-facing link of its own and decides how people sign in. The link is built now and stays off in production (`settings.sharing_enabled = false`) until that ADR is written (ADR 0095); if it identifies customers differently, that is raised before the switch. The signed and closed states of the customer page are where a tier's "next step" would go | Claude raises, owner decides |
| ~~Before signing reaches production~~ | ~~A lawyer's word on the drawn signature, on storing ID numbers and on the privacy line shown before signing~~ — the owner has it (2026-12-21, ADR 0095) | — |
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
all. The module then works as the owner editing, a PDF sent by hand, and the two fallbacks. The one PR
is taken back by a commit that reverts `app-src/` alone, removes `supabase/schema/73_quotes_lockdown.sql` and regenerates
the baseline, after the undo script of 73 was run. Reverting everything, or keeping 73 in the repo, fails the deploy's grant
audit. Files 62–72 are additive and stay. The steps are in `supabase/README.md`, "The way back"; rehearsed locally on
2026-12-23 (the audit reported 0 drift). On the old page, contracts the new system built can be read and not changed.
The version, approval, signature, payment and expense tables are never dropped,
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
  events stay internal. (7) Old quotes and the six statuses keep working throughout; the old page went
  in stage 1, and old quotes open read-only in the new screen. (8) The roadmap line is added. §6: money through the finance spine, lifecycle through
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
  (2026-12-21) without them: the mock has no real link and no function. They are checked in the
  staging rehearsal after stage 3, the first stage with a real link.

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
| 2026-12-21 | Everything left ships as one PR, built in gated stages, with one owner check at the end; the link is built now and stays off in production until the community-tiers decision; signing goes live with the merge (the owner has the lawyer's word); old quotes are read-only in the new screen; the files are renumbered `71` money, `72` board, `73` lockdown | [0095](../decisions/0095-the-rest-of-the-shared-quote-ships-as-one-pr-one-owner-check-at-the-end.md) |
| 2026-12-21 | Stage 1, the new quote screen: (a) the old page and `defaults.ts` are deleted now, not in the last stage — old quotes open read-only on their own A4 sheet (`FlatSheet`); (b) a vertical quote has no discount switch: its discount is `discountPct` itself (0 or absent = none), in the database and on every screen, and the old page's `tweaks.showDiscount` is read for old flat quotes only; (c) a vertical quote's numbers are read strictly: quantities, prices and rates must be plain numbers (`quotes.strict_num`) at the precision their columns store (`quotes.strict_amount`: a quantity, a price, the discount and the deposit two decimals, the VAT rate three) — a finer value would be rounded by the database but read differently by a browser, so the stored total and the shown one could part, and is refused instead; and a stored vertical body the screen could not show exactly as it is (a line outside the three verticals, a negative number, a rate out of range or finer than its column) opens with a note instead of being edited — the screen never rewrites what it did not read; (d) a quote line's name and description are as long as a saved item's (120 / 500); (e) saving returns the stored row, so the totals and the dates on the screen are the database's once a run of saves ends; (f) each quote keeps its own terms and cancellation text, editable on the edit tab as on the old page (they start from the settings' defaults); (g) hours are two time fields, and an end before the start is an event that runs past midnight — only an end equal to the start is refused; (h) a save that fails and cannot be read back keeps what was typed on the screen, says so, and offers "try again" — the rules of the write queue live in `save-queue.ts` with their own tests, and the screen is built afresh per quote so a kept change can never reach another quote; (i) "includes VAT" on the list and in the contract reads the switch the way the totals rule does (`showsVat`), and a vertical quote's switch is true, false or absent — the database refuses anything else; (j) the owner's A4 sheet is Hebrew, with the customer page's wording — whether it becomes the customer page's own printed document is decided in stage 3. | [0095](../decisions/0095-the-rest-of-the-shared-quote-ships-as-one-pr-one-owner-check-at-the-end.md) |
| 2026-12-22 | Stage 2, the contract: (a) the template is a jsonb in `quotes.settings.contract_template`, the shape checked by a trigger that refuses and never repairs (company, signer, declaration, 1–60 clauses with ids, up to 30 template lines whose keys may not be one the quote fills); it lives on a page of its own, `/quotes/template`, not in the settings dialog; (b) a new contract is version 2 (`"v": 2`), written in the customer page's words — "לב ים" and "הלקוח", defined in the parties line, "עיקרי ההסכם"; the 18 standing clauses are seeded into a template nobody filled, reworded to match, and the fee lines are seeded empty (no prices in the repo); (c) the appendix is a copy of the quote as it stood when the contract was built, drawn on its own sheet by layout; (d) the lines the quote fills (customer, phone, e-mail, date, hours, type, guests, price, payment terms) are not editable on the contract — the quote is, then "refresh from the quote" — while the clauses and the template lines' value and note are, for that one contract; (e) any change of text, refresh or rebuild returns a sent contract to draft; (f) a contract the old page wrote is shown as written, read-only, and can only be built again from the template; (g) Lev Yam's signature is no longer copied into a contract (ADR 0084 decision 7): a holder of the settings permission can print with it, read from `owner_secrets` at print time and accepted only as a PNG data URL — the paper round trip until stage 6; (h) on paper the contract runs on from page to page with a top and bottom margin (Chrome paints no margin, so the strips are white), and its appendix starts a page; (i) direct writes to `quotes.contracts` by a holder of `quotes.contracts` still work until the lockdown (the status select) — stage 9 makes the functions the only writers; (j) building has three modes — `create` (refused when the quote already has a contract, so a screen that had not seen it cannot overwrite it), `rebuild`, `refresh` — and needs `quotes.view` as well as `quotes.contracts`, because the appendix is the whole quote (the gate's security review) — and so does editing a contract's text, which returns it whole; reading a contract is `quotes.view`'s alone (ARCHITECTURE §2): `30_quotes.sql`'s FOR ALL write policy, which also let a contracts-only role read every contract, is split by `64` into insert / update / delete; (k) the template's rules are held to one set of boundary vectors that the RLS matrix runs against the database's check and `contract.test.ts` against the screen's, and the quote's line keys are one SQL list (`quotes.contract_quote_keys`), the stage-1 pattern for the money math; (l) on the contract screen nothing replaces the contract — a build, a status change — while a change is on its way or kept unsaved, and a list being edited stands still while one item's form is open. | [0095](../decisions/0095-the-rest-of-the-shared-quote-ships-as-one-pr-one-owner-check-at-the-end.md) |
| 2026-12-22 | Stage 3, sharing: (a) a version is a copy of the quote as stored, built in the database (`quotes.version_doc`), with the totals the database computed and without the phone, e-mail, notes or lead source; it never changes (a trigger refuses an update); (b) publishing needs the vertical layout and at least one line, is refused once the quote is archived, declined, paid or signed, or its validity has passed, or when the built version holds something the customer's page could not read (a negative amount or total, a line id missing or twice, a text past the page's limits — `quotes.version_doc_problem`, the limits of `link/read.ts`, counted in characters on both sides); it carries the version the screen showed, so two screens cannot both publish over each other; it sets the quote to "sent", an approved one too (a new version is a new offer; stage 5 voids the approval with it); (c) the first publish sets the validity to today plus `settings.validity_days` (14 unless changed); a sent quote with a validity expires the day after it (Israel's date), one without keeps the seven-day rule, and the link shows "expired" by the same rule — an approved, signed or paid quote never runs out; extending takes a day from today to 365 days on, reopens an expired quote, and is refused once signed, paid, declined or archived; (d) one link per quote, a random 22-character address made only after a first version; off and on; "replace" stops the old address at once and clears "seen"; (e) a link that is off, a quote archived or declined, an event more than 30 days past, a quote with no version and `settings.sharing_enabled = false` all answer exactly as an unknown address does; `sharing_enabled` is one switch for every link, in settings, off by default (and off on production until the community-tiers decision); (f) the Edge Function `quote-link` takes only POST from an allowed origin, a body up to 1 KB and the actions `view` and `seen`; it limits 30 requests a minute per caller, then 60 per address asked for — counted only once the caller was let through, and whether the address exists or not, so a switched-off link cannot be told from an unknown one by its limit; there is no limit in all, so a flood of guesses can never shut a real link — against guessing, the address's 122 random bits are the defence; old counters are cleared a bounded batch at a time; a caller is read from `sb-forwarded-for`, which the platform sets and a caller cannot (measured on staging; the last `X-Forwarded-For` hop on the local stack only), a header holding more than one address is not counted per caller, and is an IPv4 address (a port dropped, its numbers normalised) or an IPv6 /64, and an address that cannot be read is not counted as a caller at all (only per address asked for), never one caller shared by every such ask, and the database receives only an HMAC of it keyed with the function's secret (the gate's security review); and calls `quotes.link_view` / `quotes.link_seen`, which only the service role can run — the service role reads no table of the module directly (the matrix checks it); JWT verification is off for this function in `supabase/config.toml`, so `serve` and `deploy` cannot forget it; (g) "seen" records that the customer opened the latest version; a "seen" for an older one is refused, so the owner never reads an old opening as the new one; (h) the customer page reads only through the function, shows the database's totals, and stays read-only: until stage 5 its approve button opens WhatsApp and it shows no approval ticks (publishing is not Lev Yam's approval); a failed read, or none within 15 seconds, offers "try again" and WhatsApp; the demo exists in the dev build only; (i) the page's `connect-src` is the tier's Supabase origin, and the build fails without `VITE_SUPABASE_URL`; CI builds with a placeholder origin when the secret is missing (Dependabot's and a fork's runs get no secrets), `deploy.yml` never; (j) a stored validity date must lie between 2020 and 2999 (a check on `quotes.valid_until`), and a version is refused when its text, dates, lines or totals are out of shape (`quotes.version_doc_problem`), so the page never receives what it cannot show. | [0095](../decisions/0095-the-rest-of-the-shared-quote-ships-as-one-pr-one-owner-check-at-the-end.md) |
| 2026-12-22 | Stage 4, the conversation: (a) a message hangs on the quote as a whole (`general`) or on one of its lines (`line:<id>`); contract clauses join in stage 5, when the link shows the contract — until then the customer page names a thread by the line's id and sends `line:` back, and stage 5 keys the page's threads by the full anchor; a message is never edited or deleted; (b) the customer gives a name once (one line, up to 80 characters), a message is up to 2,000 characters; text with nothing visible in it is empty; control characters and the characters that turn text around or hide it (bidi overrides and isolates, zero-width space, word joiners, tag characters, a byte-order mark) are refused — the right-to-left and left-to-right marks and the emoji joiner are kept — so Lev Yam reads what is stored (the gate's security review); text is always shown as text; (c) a change request is one of six details (customer, contact, type, date, hours, participants), checked as the page's form allows it (a date from today to three years on, hours with the end after the start, 1–999 participants); one waits per detail — asking again replaces it, asking for the value the version shows or for none takes it back; (d) a request never writes to the quote: Lev Yam's "אישור" writes it into the working copy (`quotes.decide_request`), "דחייה" changes nothing, and the customer sees the new value in the next published version, told meanwhile that it was accepted; a signed or closed quote takes no accepted change; (e) the customer writes only on an open link and the version on the screen (otherwise `stale` / `closed`), and asks for a change only while the quote waits for an answer (`sent`); a write passes the link's checks and limits first, then waits its turn on the quote and checks again what may have changed meanwhile (the link, sharing, the version, a closed quote), so what it found still holds when it is stored, and a refused call never touches the quote; on top of stage 3's limits a link writes ten times a minute (a refusal says so, not "check the connection"); a quote holds at most 500 messages, the customer stopping at 400 of theirs or 450 in all so Lev Yam can always answer, and 200 requests; messages are numbered within the quote on the link, never by the table's ids; (f) "new": to the customer, a reply from Lev Yam after the page last reported the version shown (`share_links.seen_at`), so since their last visit; to Lev Yam, a customer message after the thread was last answered or marked handled; a new customer message reopens a handled thread; messages, handlings, decisions and versions are stamped by the clock under the quote's lock, so none can land unseen between two others; a reply opened on the page stays read until the next visit, through later writes and reloads; (g) the owner's approved mock had "approve" beside a requested detail on the edit tab — it became a tag there that opens the conversation tab, where the requests are decided, so a decision is taken in one place with the threads in view; the tab carries a count of what waits; (h) re-applying `65` alone brings back stage 3's `link_view` without the conversation: `66` must be applied after it again (like `30` and `65`). | [0095](../decisions/0095-the-rest-of-the-shared-quote-ships-as-one-pr-one-owner-check-at-the-end.md) |
| 2026-12-23 | Stage 6, signing: (a) the customer signs on the link with a full name, an ID or company number and a drawn signature; the record (`quotes.contract_signatures`, never changed or removed) keeps them with the time, the address and the device, the version signed, the hash of what was signed and Lev Yam's signature as it stood at that moment — copied only if it is a PNG data URL of up to 400 KB, else none; (b) **the signature is strokes, not a picture**: the page sends its pad's strokes, thinned to the database's limits (1–80 strokes, 6–4,000 numbers, each 0–1), and the database rebuilds them from their numbers alone — this replaces the carried "re-encode the PNG" item; (c) the ID or company number must be an Israeli one with a right check digit, 5–9 digits (spaces, dashes, dots dropped; Arabic-Indic and Persian digits read as digits); a signer without one signs on paper; (d) **what is signed is what the link shows**: `quotes.contract_terms` — the parties, Lev Yam's signer, the key facts without the customer's phone and e-mail or an empty line, the clauses and the customer's declaration — is both the link's contract and what the hash covers; the page now shows the parties line, the declaration over the "I read it" tick and Lev Yam's signer (the gate's security review: the declaration was signed unseen), and a copy signed on the link prints the same lines (a paper for signing by hand keeps every line, the phone and e-mail included); terms changed since the page read them are refused as stale; (e) **nothing is signed but what was agreed**: while the quote holds changes not published (an edit, a change request accepted) or the contract's appendix is not the agreed version, signing is refused on both sides (`quotes.sign_blocker`) and the contract screen says why (`quotes.contract_sign_blocker`) — otherwise signing would plan the money from, and then freeze, lines the customer never agreed to (the gate's code review); (f) signing is one call that locks the quote, then the contract, writes the record, then the contract — the order every writer keeps; a second signature is answered with the signing that stands; (g) reading a signing record, and the signed files of `quotes-docs`, needs `quotes.contracts` and `quotes.view` together — this settles the schema table's "contracts" against the review's "view" by asking both; the address and the device are kept on the record only, not on `quotes.contracts` (which `quotes.view` alone reads), and the rate limits still receive only the keyed hash; (h) the paper fallback: the signed file (PDF, JPEG or PNG, up to 10 MB — the bucket's own limits now) is uploaded under the quote's folder as a new file, never overwritten or deleted, then `quotes.mark_signed_paper` records it with the signer's name and the moment the screen read the contract (a contract changed since is refused); the status select no longer offers "signed", which also closes stage 5's deadlock path for the screen; (i) the money of a quote: no total below zero and no deposit past 100% (NOT VALID checks, with a bilingual refusal by a trigger that runs after the totals are worked out), and a signed or paid quote's content and totals never change — a total written by hand is worked out again from the lines; (j) the countersigned copy draws the customer's strokes and the Lev Yam signature the record kept, never today's; (k) the address and the device are cleaned by the database alone; the function only caps the size it sends. | [0095](../decisions/0095-the-rest-of-the-shared-quote-ships-as-one-pr-one-owner-check-at-the-end.md) |
| 2026-12-23 | Stage 7, the money: (a) **"paid" is a fact, not a choice**: a vertical quote is `paid` exactly while it is signed and its recorded payments cover its total; the status select no longer offers it, and taking a payment back returns the quote to `approved`. An old flat quote keeps its manual step and `40`'s settling; (b) a payment is recorded once, with what came in: a deposit other than the planned one moves the difference to the balance (never above the total), the balance comes after the deposit and only in full, and a quote with no deposit has the one payment — its page shows three steps, not four; (c) the plan in `finance.expected` is laid out again from the quote's total and its live payments after every recording, so the plan, the books and the quote agree; recording such a row from finance's own screen is refused and points to the quote; (d) taking back is a reversal in the books, in the period of what it reverses, never an edit or a delete, and the balance goes back before the deposit; (e) an expense is written once — its amount lives in `finance.entries` alone, under one of three categories the quotes module owns — or one typed in finance is attached; an attached entry cannot be deleted there while a quote holds it, and letting go of it leaves it in finance; expenses open once both sides agreed; (f) profit per vertical is before VAT and after the discount, the discount's agorot shared so the verticals add up to the quote; (g) `quotes.payments` and `quotes.expenses` have no client reader or writer: seven functions are the only doors, writing needs `quotes.view`, `quotes.manage`, `finance.view` and `finance.manage` together, reading the two views; (h) the customer's page gets four numbers once signed — the deposit, its due date, received, left — and never a method, a reference or an expense; its view (deposit due, balance left, all paid) follows from them; the price summary and the PDF keep the payments as agreed; (i) recording asks for a tick that the money really came in; (j) from the gate's reviews: the paid rule reads the total the database worked out, never one sent with the status; a signed quote that comes to 0 is paid at once; an expense is sent under its form's own id, so a lost answer never posts it twice; what was taken back can no longer be corrected in finance; a quote whose money is in the books is archived, not deleted; a vertical quote never leaves the vertical layout. | [0091](../decisions/0091-a-signed-quote-is-paid-in-two-recorded-payments-and-every-quote-names-its-next-step.md) |
| 2026-12-23 | Stage 8, the home: (a) **one rule, in the database**: `quotes.next_step` gives a quote its stage, its step and whose turn it is; the home, the calendar, the table and the quote screen show the answer and hold only its words; amounts come only with `finance.view`; (b) over the mock's 13 rules: the balance is Lev Yam's from the event day and late the day after (ADR 0091), and nobody's between the deposit and that day; a customer's message comes before their signature; an agreed quote whose contract is missing or no longer matches is Lev Yam's to fix; a draft or sent quote whose event day passed asks for a new date or closing, an expired one is left alone; with sharing off for everyone the link is not a step; a paid quote asks for its expenses from the event day; (c) **old flat quotes**: sent waits for the customer, approved waits for the event day and is then collected and marked paid by hand, paid is closed; an old quote with only its totals counts as one; (d) **an agreed quote holds its date** (`63`): `approved` and `paid` confirm the event, `declined` and `expired` let it go, and a signed quote approved again gets back the planned rows that declining cancelled, as they were (`finance.expected.let_go`): what finance corrected or cancelled stays; the expiry sweep (`65`) leaves a signed quote alone; an event made late takes the money already written for the quote; a finished event stays finished when its quote is declined; a signed quote cannot be marked draft, sent or expired by hand, nor a published one draft again (each led to a step nobody could do); an agreed quote still unsigned on its event day is Lev Yam's, late the day after; `quotes.backfill_events()` is no longer callable from the app; (e) `quotes.view` alone sees every quote's stage and step, and so that a deposit came, its due day and that expenses were written, never an amount: the shipped roles hold quotes and finance together or neither, and a step without its day would mislead; (f) the home's place (view, month, day, filter) is in the address; a paid quote stays among the live ones until its expenses are in; the table keeps every action the old home had; the "waiting for payment" and "confirmed only" filters are replaced by "your turn" and the stages |
| 2026-12-23 | Stage 9, the close: (a) a contract is written by functions alone (`generate_contract`, `save_contract_text`, `set_contract_status`, `sign_contract`), and "signed" needs its row in `contract_signatures` whoever updates it; (b) a quote keeps direct writes, on the columns the screens edit, granted by name: the totals, the stamped dates, the validity, `event_confirmed`, the number, the author and a new quote's first status are the database's; (c) what a client writes into those columns is checked by one trigger that runs **only for a client's own statement** (`current_user = 'authenticated'`): nothing of the offer after signing or payment, nothing of an old quote but its status and notes (nor back to an empty draft), no new flat lines, and a vertical body the editor can open again (known verticals, ids, nothing below zero, percents 0–100, VAT 0–1); the functions keep their own rules; (d) a line below zero is refused, so a credit is given as a discount — the editor never offered one; (e) status stays the owner's to pick, inside the guards of 63, 67 and 71, and the database does not require a lead source; (f) the shell asks before an unsaved change is lost, on every way out (its links, Back, sign-out, close): the app moved to React Router's data router for it, with the same routes; (g) a contract for a quote never published is signed only while it holds the quote as it stands (the security review: a price changed after the contract was built would have been frozen and planned, over a paper with the old one); (h) a permission read that fails keeps the screen open; (i) the undo script takes back 73 alone and was run locally: the old page's writes work after it, and 73 applied again restores the same state | stage 9's build and gate |
| 2026-12-22 | Stage 5, the agreement: (a) an approval is one side's, of one published version, never changed (`quotes.approvals`): Lev Yam's on the share tab, the customer's on the link with the name they type, or the customer's given outside the link and recorded by Lev Yam with a required note of how (up to 140 characters, the conversation's text rules); the two come in either order, and an approval counts only while its version is the latest — publishing voids every earlier one by itself, no row is deleted; (b) when both sides approved the latest version, in the same statement the quote becomes "approved" and its contract is built — from the quote **as it stood when that version was published**, never the working copy: publishing keeps that copy (`quote_versions.appendix`, the phone and e-mail included for the paper), and `generate_contract` builds a published quote's contract from it alone (the `contract_basis` hook of `64`, which `67` redefines); a version published before `67` kept no copy and must be published again; (c) publishing deletes a contract that was not signed (the owner's approved mock), after a confirm on the share tab that says so; (d) a published quote becomes "approved" only by the two approvals, and an agreed quote never waits for an answer again (draft, sent, expired) from any status — declined and back would otherwise put it back with its contract on the link (both gate reviews); a quote never published keeps the status select; (e) Lev Yam approves only the version the customer sees with nothing unpublished on the quote (a line, a price, a detail the version shows; notes, phone and e-mail do not count — the agreed contract keeps the published phone and e-mail), and only while the quote waits for an answer within its validity with a contract template filled; the share tab reads the reason from the database (`quotes.approve_blocker`, in the screen's language), the same one approving would refuse with (`quotes.approve_refusal`); (f) the customer approves on an open link only, through the link's checks and its turn on the quote; once both agreed the link opens on the contract: its clauses and "עיקרי ההסכם" without the phone, the e-mail or a line left empty (`quotes.link_contract`), and the customer comments under a clause (`clause:<id>`); the page's threads are keyed by the full anchor; (g) the contract the agreement builds and the one a new version deletes are the agreement's, not a user's edit: a holder of `quotes.manage` + `quotes.view` without `quotes.contracts` completes the agreement and publishes, while building or editing a contract by hand still needs `quotes.contracts` (the gate's security review asked; the matrix pins it); (h) asking for changes stays open after the customer approved — the agreement stands until Lev Yam publishes again; (i) until signing on the link is built (stage 6) a real link's contract is signed through WhatsApp: the page shows no signature form outside the demo (the gate's code review); (j) the demo's clauses and key facts are copied from `64`'s template wording; (k) `67` redefines `contract_basis` (`64`), `anchor_shown` and `link_view` (`66`): re-applying `64` or `66` alone brings back their earlier forms, so `67` is applied after them again. | [0095](../decisions/0095-the-rest-of-the-shared-quote-ships-as-one-pr-one-owner-check-at-the-end.md) |
| 2026-12-10 | The names in the preview fixtures are invented; the sample prices and fee figures in `defaults.ts`, `contract-defaults.ts` and `dev/fixtures.ts` are removed inside this work | this plan |
| 2026-12-23 | The whole-branch review: the contract's guest limit follows the quote, the quote's cancellation rules win, empty fee amounts only warn, and Lev Yam's own approval needs the contracts permission too | [0096](../decisions/0096-the-contract-follows-the-quote-on-guests-and-cancellation-empty-fees-only-warn.md) |
| 2026-12-23 | A contract the customer will not sign can close with Lev Yam's signature alone (`method = 'owner'`), by the owner role only, on the customer's approval of the quote; it says everywhere that the customer did not sign | [0097](../decisions/0097-a-contract-can-close-with-lev-yams-signature-alone-owner-role-only.md) |
| 2026-12-24 | The owner's staging check: preparations leave the quotes module (the data stays, no screen reads it); a version, and a contract refresh, only when something changed; the default cancellation text says the full charge is of the deposit | [0098](../decisions/0098-preparations-leave-the-quotes-module-a-version-needs-a-change.md) |
| 2026-12-24 | The owner's second staging check: a paid quote is closed by hand, after the event, and only then moves to the satisfied customers; closed, its status and money are locked until it is opened again; a recorded payment is corrected in one step | [0099](../decisions/0099-a-paid-quote-is-closed-by-hand-and-a-recorded-payment-can-be-corrected.md) |

## Verification

Per stage: the local Supabase stack (new files applied through `psql` in the database container while
other sessions share the stack; `supabase db reset` when it is free), `supabase functions serve` from
stage 3 on, Node 22 `npm run dev`; `npm run lint`, `npm test`, `npm run build`;
`scripts/verify/screenshot.mjs` on the owner routes and on `localhost:5174/quote/#<token>`;
the RLS matrix to `RLS MATRIX: ALL ASSERTIONS PASSED`; the gateway by curl (no Origin 403, GET
405, unknown token 404, oversize 413, rate limit 429, stale version 409); then the gate. Before the owner's check: one scripted run of a quote's whole life on localhost — the
owner in `/app`, the customer on `/quote/#<token>` — in both languages at 390px and 1280px, ending with
the books showing two income entries, the expenses and no open expectation. Staging's click-list is on
two phones and a PC browser — the owner logged in, the customer on the link.

### Carried into later stages (from the reviews of PRs 1 and 2; "PR n" below is the stage that carries the old PR n)

- ~~**PR 6** — `connect-src` is derived per tier from `VITE_SUPABASE_URL`: the exact origin, and the
  build fails if the variable is unset.~~ Done in stage 3 (`vite.quote.config.ts`; `check-quote-build.mjs` checks the origin against the variable).
- ~~**PR 6** — the gate's verify for this surface runs against `vite preview`, because the dev server
  serves no CSP.~~ Done in stage 3 (`npm run preview:quote`, port 4174).
- ~~**PR 6** — the demo is compiled out of the production build once real links exist.~~ Done in stage 3 (`DEMO = import.meta.env.DEV`; the build check refuses the demo's strings).
- ~~**PR 6** — rate limits per IP and per link.~~ Done in stage 3 (30 a minute per caller, kept only as a keyed hash; 60 per link; no limit in all — the token's randomness is the defence against guessing).
- ~~**PR 6** — `sealed` gates the fetch itself: a framed page never calls the function.~~ Done in stage 3.
- ~~**PR 6** — a `hashchange` on a real link closes the page or reloads it from scratch; it never
  swaps in the demo.~~ Done in stage 3 (it reloads).
- ~~**PR 6** — when the page gains its `fetch` and a `connect-src`, the expected policy and the
  forbidden-token list in `scripts/check-quote-build.mjs` change in the same PR.~~ Done in stage 3 (exactly one `fetch(`, to `/functions/v1/quote-link`; no Supabase client).
- **PR 7** — never `dangerouslySetInnerHTML` or markdown on this page: it shares an origin with the
  staff session.
- ~~**PR 2** — credit lines or three-decimal quantities need the rounding edges of the totals revisited.~~ Done in PR 2: the database and its mirror compute in exact decimals, round half up (as `Math.round`, negatives included), and the shared vectors cover a fractional quantity and a sub-agora price.
- **PR 6** — the page never rewrites a real link's fragment and never puts the token in the title,
  the WhatsApp text, an error message or telemetry.
- **PRs 8–9** — the approved, signed and deposit states render only from the function's response,
  never optimistically.
- ~~**PR 9** — the function accepts a signature only as a size-capped `data:image/png;base64,…` and
  re-encodes it; the owner's view never puts a stored URL in `<img src>`.~~ Done in stage 6, more strictly: the signature travels and is stored as strokes the database rebuilds from their numbers alone (`quotes.sig_strokes`) — no picture from the page is kept at all — and the only `<img>` is Lev Yam's own signature, a PNG data URL checked on both sides; the signed paper file is opened by a one-minute signed address in a new tab, never shown in an `<img>`.
- ~~**PR 9** — the ID number is never logged, and its format is validated server-side.~~ Done in stage 6 (`quotes.id_number`: 5–9 digits and the check digit; never in an answer, a log or an error).
- ~~**PR 9** — the drawn signature is cleared from memory once the server confirms it.~~ Done in stage 6 (the pad's draft is cleared when the answer says signed; the signed view draws the strokes the answer carries).
- **PR 3** — the vertical layout reads quantities and prices strictly: a value that is not a
  number (or a plain numeric string) is refused, not read as 0 the way `quotes.num` reads an old
  flat quote's text (from PR 2's review).
- ~~**PR 6** — the customer page shows the totals the database computed for the published version;
  `link/totals.ts` stays the display mirror only.~~ Done in stage 3 (the version carries `compute_totals`; `link/read.ts` checks it).
- ~~**PR 11** — the lockdown is file `73_`; the five total columns of `quotes.quotes` become unwritable by clients (column
  grants), so the totals trigger keys on the content alone; consider requiring a lead source on
  insert in the database at the same time, and range checks on the stored totals (a deposit
  percent between 0 and 100, no negative total — none exist today; check the live rows first).~~ Done in stages 6 and 9, except
  the lead source: the form lets it be skipped when the list is empty, so the database does not require one.
- ~~**PR 8** (stage 5)~~ done 2026-12-22 — the contract on the link shows "עיקרי ההסכם" without the customer's phone and e-mail lines (the contract stores them for the paper; the link needs neither), and `link/demo.ts` takes the reworded clauses (it still holds the old wording).
- ~~**Stage 6 / stage 9** (from stage 5's gate) — (a) publishing deletes an unsigned contract under the quote's lock, while marking a contract signed by hand locks the contract and then, in its trigger, the quote: the two can deadlock at the same instant; signing through functions that lock the quote first (stage 6) and the lockdown (stage 9) close it; (b) the lockdown covers `quotes.contracts.quote_id` as well as `content`: once agreed the link serves the contract's content, so a direct write could show one quote's contract under another's link; (c) an approval on the link is whoever holds the link — staff who can read `share_links` included — and is counted as the customer's (ADR 0084 §8); (d) `link_comment` and `link_request` answer with the conversation only, so a comment does not bring in an approval Lev Yam gave meanwhile — the next view does; stage 6's `sign` answers with everything, as `approve` does.~~ Closed by stage 6 and stage 9: every writer of a contract takes the quote's lock first, and none is a client's direct write.
- ~~**PR 11** (stage 9) — the lockdown makes `generate_contract` and `save_contract_text` the only writers of a contract's content, and the status changes go through a function too (stage 6 brings signing).~~ Done in stage 9 (`set_contract_status` is the status function; signing is stage 6's).
- ~~**Stage 9** (from stage 6) — (a) `status = 'signed'` can still be written directly by a holder of `quotes.contracts` (the old page relies on it until it goes): the lockdown refuses "signed" without a `contract_signatures` row — `sign_contract` already writes the record before the contract, in two statements, so a trigger can see it; until then the link labels such a contract "signed on paper"; (b) a refused paper signing leaves its uploaded file in `quotes-docs` (no delete policy; private, read with both permissions) — the contract screen disables the form while the database names a reason, so only a race leaves one; a clean-up by the service role, if any appear; (c) direct writes to `contracts.content` (the appendix included) stay open until the lockdown — signing already refuses an appendix that is not the agreed version.~~ Done in stage 9 for (a) and (c); (b) stays as it is — a file left by a lost race is private, and the service role removes it if one ever appears.
- ~~**Stage 7** (from stage 6's security review) — "a paid quote's money never changes" is held only while the status is `paid`: a holder of `quotes.manage` can set another status, change the lines and set `paid` again on an unsigned (old) quote.~~ Done in stage 7 for vertical quotes (`quotes.paid_status`). Done in stage 9 for the old flat ones: the lockdown refuses a client's write to a flat body.
- **Applying 63 on a tier** — staging gets 65 again first (the sweep changed in stage 8, and 66–71 redefine it further), then 63 after 71 (it calls 71's helpers) and before 72. It changes nothing by itself: stored quotes follow at their next change, or all at once with `quotes.backfill_events()`. On production the two counts-only queries in the file's header are shown to the owner before the backfill runs.
- ~~**Stage 9** (from stage 7's security review) — `event_confirmed` can be written directly by a holder of `quotes.manage`, also on a signed quote with its deposit received: it cancels the event and what is still expected (the deposit's entry stays). Since stage 8 an agreed or paid quote holds its date whatever the flag says, and a signed one is called off by declining it; what is left for the lockdown is to refuse the direct write.~~ Done in stage 9: the column is not a client's to write.
- **Applying 71 on a tier** — after 68 and before the client that reads it: the page requires the link's `payment`, and the quote screen the money functions. `71` redefines `link_more` (`67`): re-applying `67` alone brings back its form, so `71` follows it again.
- **Applying 68 on a tier** — (1) count the rows the two NOT VALID checks would refuse (`select count(*) from quotes.quotes where final_price < 0 or deposit_pct not between 0 and 100`) and fix any before applying: an update of such a row, a status flip included, fails from then on; (2) 68 is applied before the client that reads it deploys on that tier — the page now requires the contract's hash and terms, and an agreed quote's link would show the error card otherwise; (3) `68` redefines `link_contract` (`67`): re-applying `67` alone brings back its form, so `68` follows it again.
- ~~**PR 11** — reading a contract is `quotes.view`'s alone since stage 2 (`64` splits `30_quotes.sql`'s FOR ALL
  write policy on `quotes.contracts`). Re-applying `30` alone to a tier would bring the FOR ALL policy back, and
  with it a contracts-only role's read of every appendix: the lockdown changes `30`'s definition to the split as
  well, or the grant audit gains a `pg_policies` check on `quotes.contracts`. After applying `64` to a tier, its
  policies are exactly `quotes_contracts_select` plus insert / update / delete. The header of `50_storage.sql`
  advises gating a future `quotes-docs` read on `quotes.contracts`: reword it to `quotes.view` (gate's security review, 2026-12-22).~~
  Closed: since the lockdown a contract has one policy, to read. Re-applying `30` or `64` alone brings the write grants and
  policies back, and the grant audit reports the grants (`contracts` has none in the files' intent): `73` follows them again.
  `50`'s read policy took both permissions in stage 6.
- ~~**PR 11** (stage 9) — `valid_until` and `status` can still be written directly by a holder of `quotes.manage`
  until the lockdown; `publish_version` and `extend_validity` become their only writers there (stage 3's review).~~ Done in stage 9 for `valid_until`.
  `status` stays writable on purpose: the status select, declining and an old quote's manual steps are the owner's, inside the
  guards of 63, 67 and 71 (`status_fits`, `check_agreed_status`, `paid_status`).
- **Every tier** — re-applying `30_quotes.sql` alone brings back the old `quotes.auto_expire` (seven days after
  sending); `65` must be applied after it again.
- **The staging rehearsal** (2026-12-22, my run; 62, 64, 65 applied to staging, `0 drift`, `service_role` probed by
  hand: only `link_view` / `link_seen`, no table, no CREATE) — **found and fixed:** on Supabase's edge the last
  `X-Forwarded-For` hop is the platform's own load balancer, one of about fifteen that rotate, so the per-caller
  limit was counting proxies and every customer shared their buckets. The caller's address is in
  `sb-forwarded-for` (and `cf-connecting-ip`): a caller cannot set either — a sent `sb-forwarded-for` or
  `X-Forwarded-For` is overwritten, a sent `CF-Connecting-IP` is refused by Cloudflare. The function now reads
  `sb-forwarded-for` on a tier (the last hop only on the local stack); the log names, never shows, an address it
  could not count (`caller address missing` / `unparsed` / `multiple`) and a private-range one (`private` — always so
  locally, Kong's Docker hop); re-measured: 31 asks from one address, the
  31st refused, a forged `X-Forwarded-For` counted as the same caller. The function's own CORS answers on the
  tier (staging's origin echoed, any other `null`). With the branch on staging (merge `51517d4`):
  the page's `connect-src` is staging's Supabase origin, `noindex` is served, `/quote` is not in `robots.txt`,
  and the whole sharing walk (publish → open → seen → replace → off → extend) passed 13/13 from
  `staging.levyam.com`; sharing is left **on** on staging. **Still open:** IPv6 (no IPv6 route from the Mac —
  `cf-connecting-ip` was IPv4); WhatsApp on Android (on the owner's iPhone, 2026-12-22, a link sent in WhatsApp kept its `#` and opened the quote); ~~`audit-grants.mjs` gains the
  matrix's `service_role` check~~ — done in stage 9, for the `quotes` schema.
- **PRs 7–8** (stages 4–5) — on the customer page `canWrite` and `canApprove` are true only in the demo; each
  turns on for a real link with the function action that backs it. Until then approval is a WhatsApp message.
- **Applying 63 and 73 on a tier** — count first, and look at any row found (none expected): the shape query in 73's header, and
  `select count(*) from quotes.quotes where final_price is null and subtotal is not null and not quotes.is_vertical(content)` (an old
  quote with a subtotal but no total would count as empty and could be built anew).
- **Open, low** (stage 9's security review, there before it) — `quotes_quotes_write` (`30`) is a FOR ALL policy, so `quotes.manage`
  without `quotes.view` would read quotes: no role has that pair today; split it as `64` did for contracts if one ever does.
- **Open** (from stage 9) — the live grant audit names column grants but does not compare them, so a stray
  `grant update (final_price)` on a tier would go unseen (the matrix checks the exact columns, locally): read
  `pg_attribute.attacl` in `audit-grants.mjs`, for `events`, `finance` and `pos` as well. Until then, after applying 73
  to a tier, its columns are checked by hand (`information_schema.column_privileges`).
- **Open** — a keyboard alternative for the signature pad; an Arabic web font.

## Close-out

**Closed 2026-12-24** — built and live (PR #257, merge `fb8344c`). The Outcome check decides whether it
*worked*; its clock starts the day links are switched on in production.

**What shipped.** All nine stages of the build sequence: the phone-first quote screen by vertical and the
saved lists; versions; the contract built in the database; the customer's page at `/quote/` with comments,
change requests, approval and signing; deposit, balance and expenses in the finance books with the profit of
each quote; the calendar as the home, with the next step of every quote. Then two rounds of the owner's
staging findings (ADRs 0098, 0099).

**Applied to production, 2026-12-24, by hand.** A private copy of the touched tables was taken first
(production has no automatic backups), and all files were run once inside a transaction that was rolled
back. Then `62`, `64`–`68`, `50`, `71`, `63`, `72`; the function `quote-link`; `sharing_enabled` read as
false; `73`; the grant audit (0 drift, and the column grants of `quotes.quotes` read by hand); the merge.
Quotes, contracts, events and finance entries counted the same before and after. The 15 paid quotes of the
old form were marked closed (ADR 0099). New permission: `quotes.sign_alone`, owner only.

**Decided on the way:** ADRs 0095–0099.

**Alignment.** VISION: one login and roles decide, real numbers tightly guarded, bilingual and phone-first —
kept. ARCHITECTURE: permissions in the database, money through the finance spine, dates through the events
spine, one Edge Function as the only outside door — kept; §1, §2 and §6b were updated in the PR. No drift.

**Left out, on purpose.**
- *(Superseded by ADR 0101: links are on since 2026-12-24, the two checks are still owed, and the outcome check is
  2027-01-21.)* **Customer links are off in production** until the community-tiers ADR is written and the link is checked
  against it (ADR 0095). Before that the lawyer sees the new cancellation sentence and the contract signed by
  Lev Yam alone.
- ~~`quotes.backfill_events()` on production~~ — run 2026-12-24 on the owner's word, after a rolled-back
  rehearsal: 6 past events went from cancelled to confirmed (one also took its quote's current date and hours)
  and 7 paid quotes got their event, all internal. Quotes, finance entries and planned money did not change.
- The live pages were checked by request and by the deploy's own smoke check, not in a signed-in browser.
- The open lines under "Prerequisites and checkpoints" and in the module log.

## Outcome check

*(appended on the check date: metric value vs target, verdict, what it changes)*
