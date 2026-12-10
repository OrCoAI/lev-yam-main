# Lev Yam Platform — Roadmap

The path from today's platform to the [vision](VISION.md). Ordered by **value and
dependency** (steady pace, no external deadline). Tick tasks as they complete; each work
session should start by reading this file (the `session-start` skill) and end by updating it.

**How we work:** one phase = one or more feature branches off `main`; verify against the
**local Supabase stack** (`supabase start && supabase db reset`, then `cd app-src && npm run dev`;
static pages via `python3 -m http.server 8080`) — and, for prod-like checks, the **staging tier**
(`lev-yam-staging` / staging.levyam.com) — before pushing. `main` still deploys straight to prod.
DB changes go through `supabase/schema/*.sql` (source of truth) plus the generated baseline that
local `supabase db reset` applies — staging and prod are applied by hand, never pushed
([ADR 0061](decisions/0061-staging-schema-applied-by-hand-never-db-push.md); `supabase/tests/build-baseline.mjs`; see
[plans/platform-staging-environment.md](plans/platform-staging-environment.md)). A live tool is
replaced only after its successor earns cut-over on real service days (as POS did, 2026-07-15).
**Blocks:** the *current block* is the first `## ` section with an unticked **top-level** item
whose heading carries none of ✅ (closed), the word *deferred*, or *parallel track*; indented
sub-items never make a block current; a block opened at a quarterly review links its mandate in
its lead paragraph (none linked → none to cite). Unticked lines left in a closed block are parked
or blocked, except a list the block labels *ordinary items* (indented under that label), which
stays actionable. A *parallel track* is a lane, not a block — one of its unticked lines counts as
current work only when the line itself carries no fold (→), no *optional* or *out of* marker, and
no date beyond the quarter. The skills cite this rule by name (**Blocks**) and never restate it
([ADR 0062](decisions/0062-instruction-files-state-rules-never-state-sessions-open-with-session-start.md)).

**History is one line per item.** The detail of everything shipped lives in its plan file's
close-out and the decision log; this file keeps the link, not the story
([ADR 0065](decisions/0065-roadmap-consolidated-q4-mandate-merged-to-five-lines.md)).

---

## Shipped — Phase 0 to the Operating-system block ✅ (2026-07 → 2026-09-22)

- [x] **Phase 0 — platform foundation:** `/app` shell, Supabase auth + passkeys, RBAC via
      `core.has_permission()`, users admin, finance entries + report
- [x] **i18n layer** (HE + Levantine Arabic, RTL) in the app shell *(2026-07-08)*
- [x] **Quotes manager joins the platform** *(2026-07-09)* — [plans/quotes-module.md](plans/quotes-module.md);
      the old local app is archived read-only and never copied here
- [x] **Module template** — [MODULE-TEMPLATE.md](MODULE-TEMPLATE.md) *(2026-07-09, kept current)*
- [x] **Cross-module spines** (events, money, preparation) *(2026-07-09/10)* —
      [plans/cross-module-foundation.md](plans/cross-module-foundation.md)
- [x] **Finance UX pass** *(2026-07-13, PR #6)* — [plans/finance-ux-pass.md](plans/finance-ux-pass.md)
- [x] **Finance books integrity** — categories as data, reconciliation, owner override, transfers
      *(2026-08-03/05)* — [plans/finance-books-integrity.md](plans/finance-books-integrity.md)
- [x] **POS migration + cut-over** — billing, kitchen, day report, permissions, parity trial,
      `pos.html` → `/app/pos` *(2026-07-15)* — [plans/pos-module.md](plans/pos-module.md),
      [plans/pos-cutover-hardening.md](plans/pos-cutover-hardening.md)
- [x] **POS operations v2** — kitchen visibility, summary + expenses, split payments, menu-as-data
      + options + menu admin, day lifecycle *(2026-07-21 → 07-30)* —
      [plans/pos-operations-v2.md](plans/pos-operations-v2.md), [plans/pos-menu-kitchen.md](plans/pos-menu-kitchen.md)
- [x] **Platform hardening H1–H8** — RLS matrix, local migration pipeline, permission governance,
      initplan sweep, invites, user lifecycle, `finance.expected` guard, Bluebox tracing, hygiene
      batch — [plans/platform-hardening.md](plans/platform-hardening.md),
      [plans/bluebox-observability.md](plans/bluebox-observability.md)
- [x] **Users suite + UX pass** *(2026-07-16, 07-20)* — [plans/users-permissions-suite.md](plans/users-permissions-suite.md),
      [plans/users-ux-admin-caps.md](plans/users-ux-admin-caps.md)
- [x] **Mobile-UX foundation** *(2026-07-12)* — [plans/platform-mobile-ux.md](plans/platform-mobile-ux.md)
- [x] **Staging environment** — local stack + `lev-yam-staging` + staging.levyam.com *(2026-07-28)* —
      [plans/platform-staging-environment.md](plans/platform-staging-environment.md)
- [x] **Prod privilege escalation closed + live grant audit on every deploy** *(2026-08-05/12)* —
      [plans/phase1-closeout.md](plans/phase1-closeout.md); partial payments, topbar overflow,
      `disable_signup`, break-glass account invited
- [x] **Operating system** — branch protection, decision log, risk tiers, tests + lint, product
      skills, automations on the subscription token, cadence *(closed reduced 2026-09-22,
      [ADR 0044](decisions/0044-adr-0040-confirmed-and-part-4-reduced-closure.md))* —
      [plans/master-execution-plan.md](plans/master-execution-plan.md)
- [x] **Marketing site Phase 0** — `/stories/` section, sitemap + hub generator, `robots.txt`,
      `llms.txt`, `/facts.txt`, `EventVenue` JSON-LD, GA4 `whatsapp_click` —
      [plans/content-engine-phase0.md](plans/content-engine-phase0.md)
- Follow-ups (instruction-file hygiene, edge functions in CI, the observability docs carve-outs) → folded into
  block 1 of the Dec–Feb mandate ([ADR 0080](decisions/0080-early-review-architecture-invariants-hold-one-rolling-refresh-pr-hygiene-block.md))

---

## Phase 2 — 2026-Q4 mandate: the marketing quarter ✅ (2026-09-22 → closed 2026-12-10)

*Mandate [ADR 0046](decisions/0046-q4-2026-mandate-marketing-quarter.md), merged, ordered and renumbered by
ADRs 0065–0067; closed at the early quarterly review ([ADR 0081](decisions/0081-dec-2026-feb-2027-mandate-hands-off-the-loop-community-tiers-first.md)).
What was built worked; what needed the owner's hands every week stalled. One line per item; the story is in
each plan's close-out and outcome check.*

- [x] **Analytics wiring** — [plans/marketing-analytics-wiring.md](plans/marketing-analytics-wiring.md), PR #73 — outcome **worked**
- [x] **Public "What's happening" / יוזמות** — [plans/events-whats-happening.md](plans/events-whats-happening.md), PRs #93 + #97 — outcome **worked**: the site's strongest landing pages
- [x] **Take the public write off the report agents** — [ADR 0048](decisions/0048-report-agents-hold-no-write-and-actions-are-sha-pinned.md)
- [x] **Video pipeline (Remotion)** — [plans/video-pipeline.md](plans/video-pipeline.md), PR #109 — outcome **did not**: 5 reels built, 0 posted
- [x] **1. Content & media optimization** — [plans/content-media-foundation.md](plans/content-media-foundation.md), PRs #133–#161 — outcome **did not**: 0 of 4 weeks with a pack on every channel; the weekly pack is paused until block 3
- [x] **1a. Site redesign, business first** — [plans/site-redesign-business-first.md](plans/site-redesign-business-first.md), PR #196 — outcome check **2026-12-16**
- [x] **2. Weekly marketing report** — [plans/marketing-weekly-report.md](plans/marketing-weekly-report.md), PR #173 — outcome **did not** (the report ships every Sunday; the cadence it tracks was met 0 of 3 weeks; Google Business never connected)
- [x] **4. Story pages** — [plans/stories-authoring-tool.md](plans/stories-authoring-tool.md) — 5 of 16 pairs; outcome check **left open by the owner**, decided in block 5
- Folded into the new mandate (ADR 0081): 3 Search & AI visibility → block 5 · 3a channel profiles, 5 GBP loop,
  7 connect social + GBP → block 4 (and 3) · 6 backlinks → block 5 · 8 paid test → block 8 · 1b social
  publishing → block 3 · CTA sharpening, content automation, the story scripts → wait for block 5's stories decision
- Parked until block 3 (the reels post only through it): a render smoke in `ci.yml` · re-lay out the two
  existing reels to the Meta safe zone · the Arabic pass on the weekend copy and the weekend item's hours
- Follow-ups of 1a — **ordinary items**:
  - [ ] **The photo round** — sharper originals for both hero films, the business card film and `gallery/01.jpg`; the
        "מי אנחנו" photo; the gallery order; the business icons at their drawn size
  - [ ] **One chrome, one copy** — `css/chrome.css`, menu open/close in `js/chrome.js`, one header-height token, one
        `css/fonts.css`, the floating button's opt-in, a no-JS menu (the gate's list in the plan)
  - [ ] **One planner vocabulary** for the homepage planner and `/business/`
  - [ ] A visible "page not found" on `404.html`
- **Old → new numbers** (references dated before 2026-10-07 use the old ones): 18 → 1 · 17 → 2 ·
  3, 4 → 3 · 2, 5, 11 → 4 · 7 → 5 · 9 → 6 · 16 → 7 · 10 → 8 · 6 → 2 · 12, 13 → [ideas.md](ideas.md) ·
  done: 1 analytics, 8 What's happening, 14 report agents, 15 video pipeline (ADR 0065–0067).
- **Out:** English stories (`/stories/en/`) — reserved in the URL structure, not built.

## Phase 2b — the Dec 2026 – Feb 2027 mandate (early quarterly review, 2026-12-10)

*The mandate and the owner's words behind it: [ADR 0081](decisions/0081-dec-2026-feb-2027-mandate-hands-off-the-loop-community-tiers-first.md);
the review's record: [plans/quarterly-review-2026-12-early.md](plans/quarterly-review-2026-12-early.md). **The number is
the rank**; whatever is not reached by 2027-02-28 moves to March. Each building block is its own initiative through
`feature-spec` with an Outcome metric and a check date; one spec per session. The weekly content pack is
**paused** until block 3 is live. Block 2's design may reorder the blocks after it.*

- [ ] **0. Close the quarter** *(this week)* — the review's docs PR; merge #220 (video guidelines W45–W50); a
      `retired:` state for content records and the 17 unposted November pieces retired; #218's oxlint warnings
      paid down (the ratchet stands, [ADR 0080](decisions/0080-early-review-architecture-invariants-hold-one-rolling-refresh-pr-hygiene-block.md))
- [ ] **1. Hygiene** *(Dec 14 → the first days of January at the latest — `VIDEO_GUIDELINES_PAT` may lapse ~01-04)* —
      step zero: reset the staging database password (the management API cannot log in to it, found 2026-12-10);
      the 18 `revoke … from public` lines + RLS-matrix assertions, staging then prod; the passkey library
      `^10` → current, re-tested on staging; the **credentials session** (token regeneration and rotations incl. the
      Supabase token, delete `ANTHROPIC_API_KEY`, break-glass sign-in, PAT / Meta expiry, egress);
      **Dynatrace out** — remove the dead tag, the events worth keeping into GA4 ([ADR 0079](decisions/0079-observability-home-retired-ga4-takes-the-events-deferred-items-into-the-hygiene-block.md));
      instruction-file hygiene; `deno check` + the passkey `login/options` rate limit in CI; the observability
      docs carve-outs; the first run of every skill's evals; the video refresh as one rolling PR; take `gh`
      away from the report agents (item 2's gate follow-up) → *debt paid, nothing expiring*. The folded
      follow-ups, as they were listed:
  - Instruction-file hygiene (Tier A; touches `.github/workflows/`, so staging verification applies):
    (a) the close-out ritual in CLAUDE.md also says "update `docs/modules/<module>.md`"; (b) `quarterly-review/evidence-pack.md`
    names ADR 0041 as the live deferral (now 0079 closes it); (c) `monthly-triage.yml` and `quarterly-prep.yml` still
    assert present state (ADR 0062); (d) the production-context step + its CLAUDE.md standing rule (H9 P5, needs no Dynatrace)
  - Edge functions in CI (Tier A): `deno check` over `supabase/functions/` in `ci.yml`; a rate limit on passkey
    `login/options` (a pre-auth amplification vector)
  - Observability docs carve-outs (docs-only): H9.5-F query-hygiene rules; H9.5-A's deployment-marker note — re-checked
    against ADR 0079 first, since the Dynatrace home they serve is retired
- [ ] **2. Community tiers — the design** — three tiers, all in the platform: **followers** (marketing; a very easy
      sign-in), **deeper involvement**, **community leaders**; the post-payment link checks the customer's tier
      and shows the next step; decides P5's Arabic sign-off question and an earlier Create circle
      ([ADR 0078](decisions/0078-early-review-2026-12-vision-holds-where-we-are-today-rewritten.md)); **resolves the open
      conflict** — an easy tier-1 sign-in vs VISION's "membership by invitation" and `disable_signup` — with its own
      ADR → *a designed ladder; the rest of this list re-checked against it*
- [ ] **3. Auto-publishing + daily Instagram stories** — item 1b (plan + ADR 0077 drafted on an unmerged branch,
      Gate 1 open): the owner approves, a fixed job publishes to Instagram and Facebook; a daily story card
      advertising upcoming initiatives, built from the יוזמות feed → *approved pieces out on time; initiatives
      advertised every day*
- [ ] **4. Every channel connected and measured** — **connect Google Business** (the `GBP_*` secrets have never been
      set) and run its weekly loop; Instagram / Facebook numbers; the channel-profile fixes (`content/channels/`);
      UTM on every owned link; the marketing report covering every channel; Claude managing within the earned-control
      ladder → *visible and measured on every network*
- [ ] **5. AI search** — the same facts everywhere, `facts.txt` / `llms.txt`, answer-first FAQ, the AI-citation check,
      backlinks where they serve it; **the stories decision, thought through with the owner** (5 of 16 pairs, almost
      no traffic) → *citations and referrals from AI answers*
- [ ] **6. The 2027 milestones** — a session with the owner right after block 5 that sets the year's milestones
- [ ] **7. Venue rental — a stand-alone subject** — its own strategy, offer (no prices in the repo) and marketing,
      separate from business events → *rental inquiries*
- [ ] **8. Google Ads programme** — prove the paid path end to end first (UTM on every ad URL, `Paid Search` /
      `Paid Social` in GA4, Pixel `Contact`, `whatsapp_click` by `page_slug` and source), then defined campaigns →
      *cost per WhatsApp conversation*

## Quotes — the shared quote *(parallel track; owner, 2026-12-10)*

*Runs beside the mandate above and takes no rank in it
([ADR 0082](decisions/0082-quotes-shared-quote-runs-as-a-parallel-track-beside-the-dec-feb-mandate.md)).
One initiative through `feature-spec`; its first customer-link PR is re-checked against block 2's
tiers design before it is built.*

- [ ] **The shared quote** — the quote becomes a working document shared with the customer by a private
      link: built from three verticals (מקום / אוכל / תוכן), commented on by the customer, approved by both
      sides, then turned into a contract generated from it and signed on the link; the calendar is the
      module's home; every approved quote carries its expenses per vertical in the finance books and shows
      its profit. Outcome: *deals closed through the link*.
      [plans/quotes-shared-document.md](plans/quotes-shared-document.md) — kickoff 2026-12-10
      (ADRs 0082–0084); **Gate 1 approved 2026-12-10**

## Parked until a trigger *(deferred)*

*Each line names what un-parks it. None is current work.*

- [ ] **Put prod and staging on the migration pipeline** — trigger: the three prerequisites, in order:
      (1) a real schema diff proving the tier matches the baseline, (2) `supabase migration repair
      --status applied` to stamp it without executing, (3) DB connectivity from CI. Never `db push`
      before then ([ADR 0005](decisions/0005-prod-schema-verified-by-live-grant-audit.md),
      [ADR 0061](decisions/0061-staging-schema-applied-by-hand-never-db-push.md)); the grant audit is
      the check that runs meanwhile
- [ ] **Server-side provenance resolution** — trigger: the first surface *outside* finance needs
      entry → quote/POS links, or a fifth in-module consumer. Shape: a `security_invoker`
      `finance.entries_resolved` view ([plans/phase1-closeout.md](plans/phase1-closeout.md))
- [ ] **PITR (Supabase paid tier)** — trigger: 20 signed contracts ([ADR 0002](decisions/0002-pitr-deferred-until-20-signed-contracts.md))
- [ ] **Make `js/app.js` metadata translation opt-in** — trigger: a second page loads `app.js`
      (it overwrites `document.title` + four meta tags through hardcoded selectors; it is why
      `/stories/` has `js/stories.js`)
- [ ] *(Optional)* **Self-hosted Arabic webfont** — trigger: the system stack looks wrong next to
      Hebrew now that whole pages are Arabic (a deliberate design today, not a bug)
- Module-level open items stay in their logs: [finance](modules/finance.md) (the reversed-cash
  `by_payment` column), [users](modules/users.md) (bilingual `core.modules` / `core.permissions`
  labels), [events](modules/events.md), [pos](modules/pos.md), [quotes](modules/quotes.md)

## The 2027-01-01 re-check list — decided 2026-12-10 ✅

*ADR 0045's list was decided at the early quarterly review ([ADR 0079](decisions/0079-observability-home-retired-ga4-takes-the-events-deferred-items-into-the-hygiene-block.md)):
the observability home is retired (the dead RUM tag goes, the events worth keeping move to GA4, Bluebox stays);
the passkey library bump, the credentials session, the break-glass check and the skill evals run in block 1 of
the Dec–Feb mandate. The 2027-01-01 review becomes a short progress check of that mandate.*

## Phase 2 — What's happening: bookings & events *(internal half deferred by the Q4 mandate)*

*Replaces WhatsApp-thread reservation tracking. The shared calendar itself is the `events`
spine landed in Phase 1 ([plans/cross-module-foundation.md](plans/cross-module-foundation.md))
— this phase builds the bookings module **on** it. **2026-09-22:** the public "What's happening"
half moved up into the Q4 mandate (its item 8 before the renumbering; shipped 2026-09-30); the rest waits for the
2027-01-01 review ([ADR 0046](decisions/0046-q4-2026-mandate-marketing-quarter.md)).*

- [ ] `41_bookings.sql`: reservations table (RLS, permission keys) feeding the `events`
      spine; spine events already carry the **visibility flag — `public` by default,
      `internal` opt-out** (anon RLS reads published events only)
- [ ] Bookings module: day/week calendar, reservation CRUD (party size, contact, notes, status)
- [ ] Events management: community events, workshops, hosted dinners (title, time, capacity,
      owner) — designed so Phase 3 initiatives create these same events
- [ ] Confirmed quote events surface in the same calendar — the projection trigger +
      backfill land with the Phase 1 spine; here: verify in the calendar UI and migrate
      quotes prep checklists (jsonb) into `events.tasks`, then retire the column
- [ ] "Happening" feed v1 on the launcher: today's reservations + upcoming events —
      the first taste of *see what's happening*

## Phase 3 — Community creation (the heart of the dream)

*Members propose ideas and bring them to life inside the app. An initiative is a generic
container for **any** dream (fishing trip, workshop, festival, tour…) — no hardcoded
categories.*

- [ ] New role: **member** (community), created **by team invitation only** for now
      (staff invite people they know; opening a public request → approve flow is Phase 6).
      *Prerequisite: the H5 invite + password-reset flows (timing = plan Q3) — members
      must onboard without anyone opening the Supabase dashboard*
- [ ] `50_initiatives.sql` + Initiatives module: **propose → approve → run** (any member
      proposes; the Lev Yam team approves before it goes live)
- [ ] Initiative workspace: description, team, tasks/next-steps, its own events
      (flowing into the Phase 2 calendar and, when public, the levyam.com feed)
- [ ] Initiative **budget & expenses tied to finance from day one** — with **per-initiative
      access control**: only that initiative's lead(s) + finance-permission holders see its
      money. This needs row-level, per-initiative grants (finer than role → module → action) —
      design the RLS model carefully before any UI
- [ ] Activity feed v2: venue life + initiative updates in one stream; public items flow to
      levyam.com, internal ones stay behind login
- [ ] Onboard the first real community members and run 1–2 real initiatives through it

## Phase 4 — Open the doors: transactions from outside

*The public already sees what's happening (Phase 2); now they can act on it. Everything here
is bilingual HE/AR like the marketing site.*

- [ ] Online booking on levyam.com → bookings module (anon insert with verification via an
      edge function; WhatsApp stays as a parallel channel)
- [ ] Event signup/tickets on the public "What's happening" feed (capacity, confirmation) —
      the path is written: [plans/events-whats-happening.md](plans/events-whats-happening.md) "Path to
      booking" (owner, 2026-09-28); PR 2 builds the landing page's CTA as one swappable block
- [ ] Digital menu (QR at the table) — read-only first, sourced from POS items
- [ ] Table ordering → POS kitchen pipeline (only after the QR menu is proven)
- [ ] Notifications channel (WhatsApp/email confirmations) — needed once booking goes public

## Phase 5 — Deep operations

- [ ] Staff & shifts module: scheduling on top of users/roles, hours overview
- [ ] Inventory & suppliers: stock, purchasing → finance expenses, linked to POS menu items
- [ ] Dashboards v2: consolidated P&L (POS + quotes + finance), trends over time,
      per-initiative views

## Phase 6 — Community & loyalty

- [ ] Returning-guest recognition (from bookings + POS history)
- [ ] **Open the membership door:** public request → approve flow on levyam.com — membership
      grows beyond team invitations (revisits the Phase 3 invite-only decision)
- [ ] Social-impact storytelling: real numbers from the platform feeding the marketing site

---

## Cross-cutting foundations (touched in every phase)

- **Module template** (created in Phase 1, improved after): keep "new module" a ~1-hour task
- **Bilingual everywhere:** HE + Levantine Arabic from Phase 1, internal and public alike —
  the i18n layer lands with the first module and nothing is retrofitted
- **Public by default:** feed/calendar content is visible on levyam.com unless marked
  internal — every content table carries a visibility flag from its first migration
- **Mobile-first:** staff and members work from phones — test there first
- **RLS is the guard — and it's tested, not just written** (from Phase 1.5): every new
  table gets policies before UI; the regression suite runs after every schema apply and
  a new module adds its can/can't assertions with its policies; `lib/permissions.ts`
  mirrors the seeded keys. Money data is the strictest: initiative finance uses
  per-initiative grants, never platform-wide visibility
- **This file is the tracker:** update checkboxes and add discovered tasks each session
