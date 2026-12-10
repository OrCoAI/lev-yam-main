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
  step 1 of the Dec–Feb mandate ([ADR 0080](decisions/0080-early-review-architecture-invariants-hold-one-rolling-refresh-pr-hygiene-block.md))

---

## Phase 2 — 2026-Q4 mandate: the marketing quarter ✅ (2026-09-22 → closed 2026-12-10)

*Mandate [ADR 0046](decisions/0046-q4-2026-mandate-marketing-quarter.md), merged, ordered and renumbered by
ADRs 0065–0067; closed at the early quarterly review ([ADR 0081](decisions/0081-dec-2026-feb-2027-mandate-hands-off-the-loop-community-tiers-first.md)).
What was built worked; what needed the owner's hands every week stalled. One line per item; each plan's outcome
check holds the verdict. Two lines stay unticked because their plans have no close-out yet, and the indented
unticked lines are open work that waits for a step of Phase 2b — by the Blocks rule all of them are parked here,
not current.*

- [x] **Analytics wiring** — [plans/marketing-analytics-wiring.md](plans/marketing-analytics-wiring.md), PR #73 — outcome **worked**;
      Ahrefs / Semrush stay parked as a spend decision ([ADR 0047](decisions/0047-analytics-wiring-ga4-and-gsc-only-public-numbers.md))
- [x] **Public "What's happening" / יוזמות** — [plans/events-whats-happening.md](plans/events-whats-happening.md), PRs #93 + #97 —
      outcome **worked**: the site's strongest landing pages. Follow-ups: [modules/events.md](modules/events.md)
- [x] **Take the public write off the report agents** — [ADR 0048](decisions/0048-report-agents-hold-no-write-and-actions-are-sha-pinned.md)
- [x] **Video pipeline (Remotion)** — [plans/video-pipeline.md](plans/video-pipeline.md), PR #109 — outcome **did not**: 5 reels
      built, none recorded as posted (Instagram shows two reels dated 2026-11-11 that no record mentions —
      [#193](https://github.com/OrCoAI/lev-yam-main/issues/193)). What holds the built reels — consent per reel, the Arabic sign-off, a render, and the
      `video/GUIDELINES.md` §7 "one ask" amendment — is unblocked in step 4. Open, waiting for it:
  - [ ] A render smoke in `ci.yml` when `video/` changes — Tier A
  - [ ] Re-lay out the two existing reels to the Meta safe zone
  - [ ] Arabic native-reader pass on the weekend copy; the owner sets the `/app/events` weekend item to the FACTS
        hours (**blocks the first post**)
- [ ] **1. Content & media optimization** — [plans/content-media-foundation.md](plans/content-media-foundation.md), PRs #133–#161 —
      outcome **did not**: 0 of 4 weeks with a pack on every channel; the weekly pack is paused until step 4
      (ADR 0081). **Close-out owed — step 0**; ticked when it is written
- [x] **1a. Site redesign, business first** — [plans/site-redesign-business-first.md](plans/site-redesign-business-first.md), PR #196 —
      outcome check **2026-12-16** (step 0)
- [x] **2. Weekly marketing report** — [plans/marketing-weekly-report.md](plans/marketing-weekly-report.md), PR #173 — outcome
      **did not** (the report ships every Sunday; the cadence it tracks was met 0 of 3 weeks). Carried: Facebook's
      post list (a fix is in, unproven — no post has been recorded since) → step 4; Google's numbers → step 5;
      `gh` off the report agents → step 1
- [ ] **4. Story pages** — [plans/stories-authoring-tool.md](plans/stories-authoring-tool.md) — 5 of 16 pairs, none since
      2026-10-06; no close-out; its outcome check is **open by the owner's choice** and is settled at step 3's
      kickoff. Open `FACTS.md` gaps: a typical weekend's events, the Israel Trail segment, Nimer's fishing calendar
      (backlog topics 8, 14, 15). Waiting for step 3:
  - [ ] **CTA sharpening** — the sticky WhatsApp bar on stories (reuse יוזמות' `.hp-sticky`), each page's prefilled
        message checked → *click-through rate per page*
  - [ ] **Content automation** — `@claude` drafts a pair from a brief issue; on hold (owner, 2026-10-07)
  - [ ] Script the extra-figure and video-montage steps (`story-images.sh --as`, `scripts/story-video.sh`) — Tier A
- **Q4 item → Phase 2b step:** 1b (social publishing, drafted 2026-11-25, never merged) → 4 · 3 Search & AI visibility →
  6 · 3a channel profiles → 5 · 4 stories → 3 · 5 GBP loop → 5 · 6 backlinks → 6 · 7 connect social + GBP → 4 and 5 ·
  8 paid test → 9. A "mandate item N" written before 2026-12-10 (skills, plans, ADRs) means the Q4 number.
- Follow-ups of 1a — **ordinary items**:
  - [ ] **The photo round** — sharper originals for both hero films, the business card film and `gallery/01.jpg`; the
        photo for "מי אנחנו"; the gallery order; the business page's icons at their drawn size (they ship at 372–613px)
  - [ ] **One chrome, one copy** — `css/chrome.css` instead of `css/business-chrome.css`; menu open/close in
        `js/chrome.js`; one header-height token; one `css/fonts.css`; the floating button's "step aside" as a `data-`
        opt-in and one look for it; a no-JS menu for story and initiative pages — the gate's list in the plan
  - [ ] **One planner vocabulary** for the homepage planner and `/business/` (`js/planner.js` and `js/business.js`
        keep their own strings today)
  - [ ] A visible "page not found" on `404.html`
- **Old → new numbers** (references dated before 2026-10-07 use the old ones): 18 → 1 · 17 → 2 ·
  3, 4 → 3 · 2, 5, 11 → 4 · 7 → 5 · 9 → 6 · 16 → 7 · 10 → 8 · 6 → 2 · 12, 13 → [ideas.md](ideas.md) ·
  done: 1 analytics, 8 What's happening, 14 report agents, 15 video pipeline (ADR 0065–0067).
- **Out:** English stories (`/stories/en/`) — reserved in the URL structure, not built.

## Phase 2b — the Dec 2026 – Feb 2027 mandate (early quarterly review, 2026-12-10)

*The mandate and the owner's words behind it: [ADR 0081](decisions/0081-dec-2026-feb-2027-mandate-hands-off-the-loop-community-tiers-first.md);
the review's record: [plans/quarterly-review-2026-12-early.md](plans/quarterly-review-2026-12-early.md). The numbered
lines are **steps** (a *block* is a `## ` section — the Blocks rule). **The number is the rank**; whatever is not
reached by 2027-02-28 moves to March and is ordered at step 7's session. Steps 2, 3, 4, 5, 6, 8 and 9 are each their
own initiative through `feature-spec`, with an Outcome metric and a check date; steps 0, 1 and 7 are not initiatives.
One spec per session. The weekly content pack is **paused** until step 4 is live. Step 2's design may reorder the
steps after it. Positioning, carried from ADR 0046 and not revisited at this review: **"Focus on private and business
events — we want a lot of focus on the venue and what it gives to people."** The 2027-01-01 quarterly run is a
progress check; the next full review is due 2027-04-01.*

- [ ] **0. Close the quarter** *(by 2026-12-16)* → *a clean board*
  - [x] Merge this review's docs PR (#221) — merged 2026-12-10
  - [x] Merge #220 (video guidelines W45–W50) — merged 2026-12-10, before the Monday refresh
  - [ ] Item 1's close-out in [plans/content-media-foundation.md](plans/content-media-foundation.md); then tick it above
  - [ ] A `retired:` state for content records (`content/README.md`, `scripts/content-freshness.mjs`,
        `scripts/check-content.mjs`, a line in ADR 0069); the **15** unposted pieces retired (17 records, 2 posted on
        2026-11-04); the cadence target in `content/channels.json` paused with the pack, so the Sunday report stops
        flagging what the owner paused
  - [ ] #218: the oxlint warnings paid down (30 against the cap of 24; the ratchet stands,
        [ADR 0080](decisions/0080-early-review-architecture-invariants-hold-one-rolling-refresh-pr-hygiene-block.md)); #218
        itself is closed until the fix lands, then recreated. Merged 2026-12-10: #219, and the two GitHub-Actions bumps
        #216 and #217 (#217 two days ahead of [ADR 0085](decisions/0085-github-actions-bumps-auto-merge-after-seven-days-majors-wait.md)'s
        seven, on the owner's instruction)
  - [ ] 1a's outcome check, due **2026-12-16**
  - [x] The work that lived only on the owner's machine is on GitHub (2026-12-10): `social-publishing-draft` (the 1b
        plan + ADR 0077, awaiting Gate 1), `adr-arize-ax-data-flow` (ADR 0074), `video-group-visit` (the reel)
- [ ] **1. Hygiene** *(from 2026-12-14; done in the first days of January at the latest — `VIDEO_GUIDELINES_PAT` may
      lapse ~01-04)* — [ADR 0080](decisions/0080-early-review-architecture-invariants-hold-one-rolling-refresh-pr-hygiene-block.md) §3,
      [ADR 0079](decisions/0079-observability-home-retired-ga4-takes-the-events-deferred-items-into-the-hygiene-block.md) → *debt paid,
      nothing expiring*
  - [ ] **Step zero:** reset the staging database password (the management API cannot log in to it — `28P01`, found
        2026-12-10), then re-run the staging grant audit (last run 2026-11-25) and re-test the users admin functions
        on staging ([modules/users.md](modules/users.md))
  - [ ] The 18 `revoke … from public` lines with RLS-matrix assertions — staging, then prod
  - [ ] `@simplewebauthn/server` `^10` → current; passkey sign-up and login re-tested on staging, then prod (Tier A)
  - [ ] **The credentials session:** regenerate `CLAUDE_CODE_OAUTH_TOKEN`; rotate `GOOGLE_SA_KEY`, `META_ACCESS_TOKEN`,
        `SUPABASE_ACCESS_TOKEN` and the Supabase CLI token; delete the unused `ANTHROPIC_API_KEY`; the break-glass
        sign-in; read the expiry of `VIDEO_GUIDELINES_PAT`, the Meta token and the function secrets
        (`GITHUB_DISPATCH_TOKEN` is a 1-year PAT); read Supabase egress and storage against the free tier; **read
        Arize's retention and data-processing terms and decide keep or drop** (ADR 0074, on its draft branch — it is
        rebased onto this roadmap, since ADR 0045's list is closed)
  - [ ] **Dynatrace out** (ADR 0079): remove the dead tag (`js/vendor-tags.js`); name the events that move to GA4;
        rewrite CLAUDE.md's analytics paragraph, ARCHITECTURE §6b ("RUM already covers it"), the `obs-best-practices`
        skill and the weekly review's Alerts line; sweep the notes that still call the home deferred
        (`agent-report.yml`'s rotation comment, `master-execution-plan.md`, `marketing-analytics-wiring.md`)
  - [ ] **Instruction-file hygiene** (Tier A; it touches `.github/workflows/`, so staging verification applies; was due
        before the 2026-11-01 monthly run): (a) the close-out ritual in CLAUDE.md also says "update
        `docs/modules/<module>.md`"; (b) `quarterly-review/evidence-pack.md` names ADR 0045 as a live deferral — point
        it at ADR 0079; (c) `monthly-triage.yml` and `quarterly-prep.yml` still assert present state (ADR 0062);
        (d) the production-context step + its CLAUDE.md standing rule (H9 P5, needs no Dynatrace); (e) the
        marketing-report skill names things, not Q4 item numbers ("mandate item 3", "mandate item 7")
  - [ ] **Edge functions in CI** (Tier A) — `deno check` over `supabase/functions/` in `ci.yml`; a rate limit on
        passkey `login/options` (a pre-auth amplification vector)
  - [ ] **Observability docs carve-outs** (docs-only) — H9.5-F query-hygiene rules; H9.5-A's deployment-marker note;
        re-checked against ADR 0079 first, since the Dynatrace home they served is retired
  - [ ] **Skill evals** — the first real run of every `.claude/skills/*/EVALS.md`; `verify` and `production-query` get
        their three cases
  - [ ] **Two workflow rules** (Tier A): the video refresh keeps one rolling PR (ADR 0080); GitHub-Actions bumps
        auto-merge after seven days, majors wait (ADR 0085, with CLAUDE.md's dependabot paragraph)
  - [ ] Take `gh` away from the report agents (item 2's gate follow-up)
- [ ] **2. Community tiers — the design** — three tiers, all in the platform: **followers** (marketing; a very easy
      sign-in), **deeper involvement**, **community leaders** (the Create circle, earlier than Phase 3 planned —
      [ADR 0078](decisions/0078-early-review-2026-12-vision-holds-where-we-are-today-rewritten.md)); the post-payment link
      checks the customer's tier and shows the next step. **Resolves the open conflict with its own ADR:** an easy
      tier-1 sign-in against VISION's "membership by invitation", `disable_signup`, and this file's own lines (Phase 3
      "created by team invitation only", Phase 6 "open the membership door") → *a designed ladder; every step after
      this one, and Phases 3–6, re-checked against it*
- [ ] **3. Stories, rethought** — the owner rethinks the story pages as an initiative of its own: what they are for,
      their pace, whether they continue (5 of 16 pairs, none since 2026-10-06, almost no traffic). Its kickoff settles
      the open outcome check of [plans/stories-authoring-tool.md](plans/stories-authoring-tool.md) and decides the three
      parked sub-items and the `FACTS.md` gaps above → *a stories plan the owner can keep, with its own metric*
- [ ] **4. Auto-publishing + daily Instagram stories** — the 1b draft (branch `social-publishing-draft`: plan + ADR 0077,
      **Gate 1 open**): the owner approves each piece, a fixed job with no AI publishes it to Instagram and Facebook,
      then approved comment replies; full control is earned one post type at a time (its draft metric: ≥ 90% of approved
      pieces out within 24 hours of plan, 0 wrong posts). Added by this mandate: a **daily story card advertising
      upcoming initiatives**, built from the יוזמות feed; **unblocking the five built reels** (consent, render, the §7
      amendment); **the Arabic sign-off rule** (a second reader, or Hebrew first — P5, ADR 0078). **It starts from the
      beginning** (owner, 2026-12-10): the earlier posting numbers are not carried or re-argued — the records say no
      reel went out, Instagram shows two (2026-11-11) — so publishing and recording become one act, and the count
      starts at the first piece this step publishes. **Before Gate 1 the draft is reworked, not just approved:** it
      says how the publishing job signs in as its machine user (which credential, held where), ADR 0077's status
      waits for the gate, and its dates are reset. Open questions for
      its kickoff: does "what's happening, very well shown" put initiatives on the homepage (ADR 0058 says it shows
      none); does `media-intake` keep running while the pack is paused → *approved pieces out on time; initiatives
      advertised every day*
- [ ] **5. Every channel connected and measured** — **connect Google Business** (the `GBP_*` secrets have never been
      set) and run its loop: posts, photos, review replies, Q&A, `AggregateRating` on the site → *GBP calls and
      direction requests*; the channel-profile fix list in [`content/channels/`](../content/channels/) — the fields a
      logged-out read cannot see first (the WhatsApp profile, the Google description, services and hours, the
      highlights, the Facebook button), Claude drafts HE + AR, the owner edits each app → *zero mismatches against
      `FACTS.md`*; **UTM on every owned link** (GBP website button, Instagram / Facebook bios, shares); Instagram /
      Facebook numbers, `share_click` and per-page Search Console numbers for `/happening/` in the marketing report;
      connectors live in the owner's sessions only, never in the automated agents (Windsor.ai the candidate, coverage
      checked at kickoff). Open question for its kickoff: which networks "all the social networks" means beyond
      Instagram, Facebook, Google Business and WhatsApp → *visible and measured on every network, every week*
- [ ] **6. AI search** — the same facts everywhere (site, GBP, socials), `facts.txt` / `llms.txt` expansion, answer-first
      FAQ, the AI-citation check (the manual check of ADR 0052 until a paid source is decided); the search half of the
      old item 3 — internal links between pages, the local queries the stories do not cover; backlinks (tourism,
      food / travel, Arab-society media; the owner's outreach, Claude drafts) → *citations and referrals from AI
      answers; local-pack impressions, direction requests; referring domains*
- [ ] **7. The 2027 milestones** — a session with the owner right after step 6 that sets the year's milestones, orders
      whatever moved to March, and decides where the unpicked candidates and the internal bookings half go
- [ ] **8. Venue rental — a stand-alone subject** — its own strategy, offer (no prices in the repo) and marketing,
      separate from business events → *rental inquiries*
- [ ] **9. Google Ads programme** — prove the paid path end to end first (UTM on every ad URL, the campaign landing in
      GA4 as `Paid Search` / `Paid Social`, Meta Pixel `Contact` firing, `whatsapp_click` attributable by `page_slug`
      *and* source), then defined campaigns → *cost per WhatsApp conversation*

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
the passkey library bump, the credentials session, the break-glass check and the skill evals run in step 1 of
the Dec–Feb mandate. An eighth item, added by the then-unmerged ADR 0074 — Arize tracing of Claude Code sessions,
keep or drop — is decided in the same step. The 2027-01-01 review becomes a short progress check of that mandate.*

## Phase 2 — What's happening: bookings & events *(internal half deferred — placed at step 7's session)*

*Replaces WhatsApp-thread reservation tracking. The shared calendar itself is the `events`
spine landed in Phase 1 ([plans/cross-module-foundation.md](plans/cross-module-foundation.md))
— this phase builds the bookings module **on** it. **2026-09-22:** the public "What's happening"
half moved up into the Q4 mandate (its item 8 before the renumbering; shipped 2026-09-30); the rest waited for the
2027-01-01 review ([ADR 0046](decisions/0046-q4-2026-mandate-marketing-quarter.md)); that review ran early on 2026-12-10 and did not place
it, so it is placed at step 7 of Phase 2b, the 2027 milestones session ([ADR 0081](decisions/0081-dec-2026-feb-2027-mandate-hands-off-the-loop-community-tiers-first.md)).*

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
