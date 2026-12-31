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

**After the mandate:** nothing is written here yet. The later phases that stood in this file until 2026-12-10 —
the internal half of bookings & events, and Phases 3–6 — were removed at the owner's instruction
([ADR 0086](decisions/0086-roadmap-later-phases-removed-what-follows-the-mandate-is-written-at-step-7.md)); what follows the mandate is
written at step 7's short review. A "Phase 3" … "Phase 6" or "Phase 2 bookings" in an older plan, ADR or
ARCHITECTURE line means that removed text (last in this file at commit `ceab174`).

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
unticked lines are open work that waits for a step of Phase 2b, or for the stories to resume — by the Blocks rule all of them are parked here,
not current.*

- [x] **Analytics wiring** — [plans/marketing-analytics-wiring.md](plans/marketing-analytics-wiring.md), PR #73 — outcome **worked**;
      Ahrefs / Semrush stay parked as a spend decision ([ADR 0047](decisions/0047-analytics-wiring-ga4-and-gsc-only-public-numbers.md))
- [x] **Public "What's happening" / יוזמות** — [plans/events-whats-happening.md](plans/events-whats-happening.md), PRs #93 + #97 —
      outcome **worked**: the site's strongest landing pages. Follow-ups: [modules/events.md](modules/events.md)
- [x] **Take the public write off the report agents** — [ADR 0048](decisions/0048-report-agents-hold-no-write-and-actions-are-sha-pinned.md)
- [x] **Video pipeline (Remotion)** — [plans/video-pipeline.md](plans/video-pipeline.md), PR #109 — outcome **did not**: 5 reels
      built, none recorded as posted (Instagram and Facebook each show two reels dated 2026-11-11 that no record
      mentions —
      [#193](https://github.com/OrCoAI/lev-yam-main/issues/193)). What holds the built reels — consent per reel, the Arabic sign-off, a render, and the
      `video/GUIDELINES.md` §7 "one ask" amendment — is unblocked in step 4. Open, waiting for it:
  - [ ] A render smoke in `ci.yml` when `video/` changes — Tier A
  - [ ] Re-lay out the two existing reels to the Meta safe zone
  - [ ] Arabic native-reader pass on the weekend copy; the owner sets the `/app/events` weekend item to the FACTS
        hours (**blocks the first post**)
- [x] **1. Content & media optimization** — [plans/content-media-foundation.md](plans/content-media-foundation.md), PRs #133–#161 —
      outcome **did not**: 0 of 4 weeks with a pack on every channel; the weekly pack is paused until step 4
      (ADR 0081). Closed out 2026-12-17 (step 0)
- [x] **1a. Site redesign, business first** — [plans/site-redesign-business-first.md](plans/site-redesign-business-first.md), PR #196 —
      outcome **did not** (2026-12-17): the homepage sends 12.3% of its sessions to `/business/`, which turned none
      into a WhatsApp click
- [x] **2. Weekly marketing report** — [plans/marketing-weekly-report.md](plans/marketing-weekly-report.md), PR #173 — outcome
      **did not** (the report ships every Sunday; the cadence it tracks was met 0 of 3 weeks). Facebook's post list
      is proven (the rerun on #193 lists the two reels of 2026-11-11); its reaction and comment counts are refused
      by design. Carried: Google's numbers and the gaps in Meta's → step 5; `gh` off the report agents → step 1
- [ ] **4. Story pages** — [plans/stories-authoring-tool.md](plans/stories-authoring-tool.md) — 5 of 16 pairs, none since
      2026-10-06; no close-out; its outcome check is **open by the owner's choice** and is settled when the
      stories resume (paused 2026-12-31, "Parked until a trigger"). Open `FACTS.md` gaps: a typical weekend's events, the Israel Trail segment, Nimer's fishing calendar
      (backlog topics 8, 14, 15). Waiting for the same:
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

*The mandate: [ADR 0081](decisions/0081-dec-2026-feb-2027-mandate-hands-off-the-loop-community-tiers-first.md) and
[ADR 0087](decisions/0087-mandate-finalized-everything-by-2027-02-28-dated-overlapping-calendar-tier-1-built.md),
**replanned by the owner on 2026-12-31** ([ADR 0102](decisions/0102-mandate-replanned-business-plan-first-website-rebuild-in-stories-paused.md)): the business plan
comes first and weighs everything after it, a website rebuild joins, the stories pause.*

- **The deadline stands:** everything is live and closed out by **2027-02-28**. The outcome checks fall in March;
  the next full quarterly review is due 2027-04-01, and the 2027-01-01 run is a progress check.
- **The order of the table is the rank.** The step numbers are names: they were kept so that older plans and ADRs still
  point at the right step. When two steps need the owner in the same week, the higher row goes first; the mandate goes
  before the parallel tracks (ADRs 0089, 0090).
- **The business plan weighs the work.** From its approval every step names the part of the plan it serves, and a step
  that serves it more gets more effort. Work that serves none of it gets one line from Claude: *"off track, because …"*.
  The owner decides what happens then. Until the approval the positioning of ADR 0046 holds: **"Focus on private and
  business events — we want a lot of focus on the venue and what it gives to people."**
- Steps 2, 4, 5, 6, 8, 9 and 11 are initiatives: each goes through `feature-spec`, with an Outcome metric and a check
  date. One spec per session, so overlapping steps run in separate sessions.
- The weekly content pack stays **paused** until step 4's first phase is live.

| Dates | Step |
|---|---|
| 2026-12-10 → 12-17 | 0 Close the quarter ✅ |
| → 2026-12-31 | 1 Hygiene |
| 2026-12-31 → 2027-01-15 | 10 Business plan |
| 2026-12-31 → 2027-01-15 | 2 Community tiers, the design only |
| 2026-12-31 → 2027-01-15 | 5 Every channel connected and measured |
| 2026-12-31 → 2027-01-15 | 6 AI search |
| 2027-01-15 → 02-28 | 11 Website rebuild — business and rental pages by 02-14, tiers work by 02-28 |
| 2027-01-15 → 02-28 | 4 Auto-publishing — phase 1 to 02-01, phase 2 to 02-15, phase 3 to 02-28 |
| 2027-02-15 → 02-28 | 8 Venue rental |
| 2027-02-15 → 02-28 | 9 Paid ads — planned from 02-15, one small campaign live from 02-22 |
| 2027-02-22 → 02-28 | 7 Short review |

- [x] **0. Close the quarter** *(2026-12-10 → 12-16)* — the run sheet, with what each task needs and the owner's
      actions (action 1 dropped 2026-12-13): [plans/close-the-quarter-2026-12.md](plans/close-the-quarter-2026-12.md) → *a clean board*.
      **Closed 2026-12-17** — [the close-out](plans/close-the-quarter-2026-12.md#close-out). Its last two lines moved
      out (the Google Business Profile request to step 5, #222 to the quotes parallel track), and the 12-20 report
      check is a step 1 line to watch
      ([ADR 0089](decisions/0089-roadmap-board-is-a-read-only-parallel-track-step-0-last-lines-move-out.md))
  - [x] Merge this review's docs PR (#221) — merged 2026-12-10
  - [x] Merge #220 (video guidelines W45–W50) — merged 2026-12-10, before the Monday refresh
  - [x] The work that lived only on the owner's machine is on GitHub (2026-12-10): `social-publishing-draft` (the 1b
        plan + ADR 0077, awaiting Gate 1), `adr-arize-ax-data-flow` (ADR 0074), `video-group-visit` (the reel)
  - [x] Item 1's close-out in [plans/content-media-foundation.md](plans/content-media-foundation.md); then tick it above
        — written 2026-12-17
  - [x] **The pause, made complete** — #235 (2026-12-17): one `paused` block in `content/channels.json` switches off
        the cadence, the per-channel overdue and the stale idea cards; the 15 unposted pieces carry `retired:` (ADR 0069,
        amended 2026-12-17); the marketing report prints one "Paused by the owner" line in their place. To watch: the
        Sunday report of 2026-12-20 carries none of the four flags
  - [x] **Dependabot auto-merge was broken** (`startup_failure` on every run from 2026-12-03: GitHub blocks
        `pull_request_target` by default in public repos from 2026-12-02) — fixed by #227 (2026-12-13), which moves it
        to `pull_request`: runs end `skipped` on human PRs again, and `success` with auto-merge queued on dependabot
        npm PRs (#233, 2026-12-17)
  - [x] **#218: the oxlint warnings paid down** — #237 (2026-12-17): 30 → 22 with the bump applied, the cap lowered to
        22 (the ratchet, ADR 0080); #218's successor #233 then merged by itself through the fixed auto-merge
  - [x] **Prices out of the public repo** — #236 (2026-12-17): the quotes module's default lines and the contract's
        fee defaults are empty, and the dev fixtures carry plainly made-up money. New quotes open without prefilled prices
        until the quotes track moves the defaults into the database. Git history keeps the old values (not rewritten);
        the POS menu prices are exempt ([ADR 0088](decisions/0088-pos-menu-prices-are-exempt-from-the-no-prices-rule.md))
  - [x] 1a's outcome check — **did not** (2026-12-17): 0 `whatsapp_click` on `/business/` in 22 days vs 5 a
        week; 12.3% of homepage sessions went on to it vs 15%; the guard slightly broken. The baseline for steps 8
        and 9; `lev-yam-b2b` archived 2026-12-17.
  - [x] **Dependabot security alerts on** — enabled 2026-12-17 (the owner's instruction, through the API)
- [ ] **1. Hygiene** *(2026-12-14 → 12-31 — all of it before 2027-01-01: that morning the quarterly and monthly jobs
      run, and `VIDEO_GUIDELINES_PAT`, set 2026-10-06, may end on 01-04)* —
      [ADR 0080](decisions/0080-early-review-architecture-invariants-hold-one-rolling-refresh-pr-hygiene-block.md) §3,
      [ADR 0079](decisions/0079-observability-home-retired-ga4-takes-the-events-deferred-items-into-the-hygiene-block.md) → *debt paid,
      nothing expiring*. **One PR, planned 2026-12-20:** the run sheet
      [plans/hygiene-2026-12.md](plans/hygiene-2026-12.md) (branch `step1-hygiene`, merge by 12-30;
      [ADR 0092](decisions/0092-the-dynatrace-only-site-events-move-to-ga4-whatsapp-click-source-becomes-cta.md),
      [ADR 0093](decisions/0093-bluebox-tracing-removed-until-the-2027-04-01-review-the-platform-has-no-telemetry.md)) — **PR [#246](https://github.com/OrCoAI/lev-yam-main/pull/246) merged 2026-12-21, live on staging and prod; left: the GA4 custom dimensions (owner). Follow-ups (ordinary, no block): the run sheet's close-out**
  - [x] **Step zero:** reset the staging database password (the management API cannot log in to it — `28P01`, found
        2026-12-10), then re-run the staging grant audit (last run 2026-11-25) and re-test the users admin functions
        on staging ([modules/users.md](modules/users.md)). The quotes track's PR 2 waits for the same reset
  - [x] The 18 `revoke … from public` lines with RLS-matrix assertions — staging, then prod
  - [x] `@simplewebauthn/server` `^10` → current; passkey sign-up and login re-tested on staging, then prod (Tier A)
  - [x] **The credentials session** *(by 2026-12-31)* — **credentials done 2026-12-21 ([ADR 0094](decisions/0094-credentials-are-rotated-by-exposure-not-by-calendar.md): four rotated, four kept on purpose, break-glass signs in, usage inside the free tier, both old Supabase tokens revoked; the guidelines PR's three-line summary live — [#253](https://github.com/OrCoAI/lev-yam-main/pull/253), first run 2026-12-21); closed 2026-12-31: the three Meta questions answered from Meta's docs ([the run sheet](plans/hygiene-2026-12.md#close-out)), Arize dropped ([ADR 0103](decisions/0103-arize-tracing-of-claude-code-is-dropped-back-only-with-an-ai-feature.md))**: `VIDEO_GUIDELINES_PAT` first (a 90-day token set on 10-06 ends
        on 01-04, a Monday run day); regenerate `CLAUDE_CODE_OAUTH_TOKEN`; rotate `GOOGLE_SA_KEY`, `META_ACCESS_TOKEN`,
        `SUPABASE_ACCESS_TOKEN`, `CLOUDFLARE_API_TOKEN` (set 2026-07-28; the staging deploy's) and the Supabase CLI
        token; delete the unused `ANTHROPIC_API_KEY`; the break-glass sign-in; read the expiry of the Meta token and the
        function secrets (`GITHUB_DISPATCH_TOKEN` is a 1-year PAT); read Supabase egress and storage against the free
        tier; **answer the 1b draft's three Meta console questions** (does Instagram publishing need `ads_management`,
        which can also spend money; must the app be live for posts to be public; is a never-expiring token allowed) —
        step 4's Gate 1 needs them on 01-09; **read Arize's retention and data-processing terms and decide keep or
        drop** (ADR 0074, on its draft branch — it is rebased onto this roadmap, since ADR 0045's list is closed; the
        owner, 2026-12-10: tracing stays on until this session)
  - [x] **Dynatrace out** (ADR 0079) — the tag is **not** in `js/vendor-tags.js`: it is an inline script in the `<head>`
        of every public page, about two dozen tracked files (`index.html`, `business/`, the `happening/` shells and
        templates, the story templates, both hubs and every committed story page — in story pages it sits outside the
        stamped chrome, so the templates and each page are edited). With it go the bizevent calls in six scripts
        (`js/wa-track.js`, `app.js`, `business.js`, `planner.js`, `stories.js`, `happening.js`), `tests/bizevents*.html`,
        and the mentions in `README.md`, `docs/MODULE-TEMPLATE.md`, the `feature-spec` skill and its plan template (they
        offer a Dynatrace bizevent as a metric source), `quarterly-review/architecture-audit.md` and the `dtctl` entries
        of `.claude/settings.json`; the two H9 plans get a closing note. **Name the events that move to GA4** — the
        planner's among them (step 8's "rental inquiries" has no counter without them) and the language switch (Arabic
        reach cannot be read today). **In the same PR, rename the `source` parameter of GA4's `whatsapp_click`**
        (`js/wa-track.js`): GA4 very likely reads `source` as the traffic source — the "service_week / not set" row the
        monthly reviews flagged twice (#162, #208) is the site's own CTA id — and steps 5 and 9 need clean sources.
        Rewrite CLAUDE.md's analytics paragraph, ARCHITECTURE §6b ("RUM already covers it"), the `obs-best-practices`
        skill, and the weekly review's Alerts line and its "cost per merged PR: n/a until H9.5-E"; sweep the notes that
        still call the home deferred (`agent-report.yml`'s rotation comment, `master-execution-plan.md`,
        `marketing-analytics-wiring.md`)
  - [x] **The report job fixed** *(Tier A; before the monthly and quarterly runs of 2027-01-01)* — both Sunday reports
        failed on 2026-12-27 in the step of `agent-report.yml` that dumps the GitHub reads; the monthly and quarterly
        jobs share it. Fixed 2026-12-31 in two steps: #266 stopped the crash but left the merged-PR list empty; #268
        fills it, checked by a run with the job's own token ([#267](https://github.com/OrCoAI/lev-yam-main/issues/267))
  - [ ] **Register the GA4 custom dimensions** *(owner, as soon as possible)* — `cta` and the parameters of the
        events ADR 0092 moved to GA4, as event-scoped custom dimensions (GA4 → Admin → Custom definitions → Create
        custom dimension). GA4 collects a dimension only from its registration on, so each day without it is a day the
        reports cannot group by it ([plans/hygiene-2026-12.md](plans/hygiene-2026-12.md), the owner's action 5)
  - [x] **Bluebox, the only alert source left — removed** ([ADR 0093](decisions/0093-bluebox-tracing-removed-until-the-2027-04-01-review-the-platform-has-no-telemetry.md)):
        no weekly review could read it, and spans were confirmed once, on 2026-08-12, never since (#62, #208). The
        owner took it out until the 2027-04-01 review: `otel.ts` and every `traced()` wrapper go, the OTEL secrets
        are unset on both tiers, the `bluebox-*` and `production-query` skills go, and the weekly review says plainly
        that nothing watches the platform. **Built 2026-12-20 in [plans/hygiene-2026-12.md](plans/hygiene-2026-12.md)**
  - [x] **Instruction-file hygiene** (Tier A; it touches `.github/workflows/`, so staging verification applies; was due
        before the 2026-11-01 monthly run): (a) the close-out ritual in CLAUDE.md also says "update
        `docs/modules/<module>.md`"; (b) `quarterly-review/evidence-pack.md` names ADR 0045 as a live deferral — point
        it at ADR 0079; (c) `monthly-triage.yml` and `quarterly-prep.yml` still assert present state (ADR 0062) —
        **before 2027-01-01**, or the quarterly job assembles a full evidence pack and agenda for a review that already
        ran, and the monthly job still looks for "the first Phase 2 initiative"; (d) the production-context step + its
        CLAUDE.md standing rule (H9 P5, needs no Dynatrace); (e) the marketing-report skill names things, not Q4 item
        numbers — three places (`SKILL.md`, `queries.md`, `report-template.md`); (f) `quarterly-review/vision-audit.md`
        asks whether the request → approve door is due "earlier than Phase 6" — a removed phase (ADR 0086); (g)
        `content-week` knows nothing of the pause and still carries November's numbers; (h) `session-start` reads a
        step that links a plan as "in progress" (step 3 links one) and offers a lane item only once the block has none
        left, so a quotes PR never reaches the board; (i) ARCHITECTURE says "CI has exactly two secrets" (ten exist)
        and `supabase/README.md` that self-signup is open on prod
  - [x] **The POS menu exemption written into CLAUDE.md** (Tier A, the leash): the "No prices anywhere in the repo"
        line names what [ADR 0088](decisions/0088-pos-menu-prices-are-exempt-from-the-no-prices-rule.md) decided —
        the rule covers the venue's offer; the POS menu prices in its schema seed are exempt
  - [x] **Edge functions in CI** (Tier A) — `deno check` over `supabase/functions/` in `ci.yml`; a rate limit on
        passkey `login/options` (a pre-auth amplification vector)
  - [x] **Observability docs carve-outs** (docs-only) — H9.5-F query-hygiene rules; H9.5-A's deployment-marker note;
        re-checked against ADR 0079 first, since the Dynatrace home they served is retired
  - [x] **Skill evals** — the first real run of every `.claude/skills/*/EVALS.md`; `verify` and `production-query` get
        their three cases
  - [x] **Two workflow rules** (Tier A): the video refresh keeps one rolling PR (ADR 0080) — **first**, since until it
        lands every Monday opens another refresh PR (12-14, 12-21, 12-28, 01-04); GitHub-Actions bumps auto-merge after
        seven days, majors wait (ADR 0085, with CLAUDE.md's dependabot paragraph) — after step 0's auto-merge fix
  - [x] Take `gh` away from the report agents, with the report's other gate follow-ups
        ([plans/marketing-weekly-report.md](plans/marketing-weekly-report.md), "Follow-ups found by the gate": a test
        for `reason()`, `follows_and_unfollows`, the refresh workflow's `id-token: write` and the wrong claim in its
        header)
  - [x] **Loose ends placed** (docs-only): `docs/ideas.md` annotated (the context graph's trigger is met at 81 ADRs —
        the January monthly batch; the AI pre-review line was answered by ADRs 0080 and 0085; the December-season line
        has expired); the weekly review's noise logged where it is fixed (dependabot PRs counted as drift, the boundary
        day counted twice, `claude.yml` starting on a bot PR whose body says "@claude"); the two events follow-ups
        (`friendlyError`'s raw text; `events.tasks` readable with `events.view` alone) moved into
        [modules/events.md](modules/events.md); the `users-hardening` verdict dated
  - [x] **To watch: the Sunday report of 2026-12-20** carries none of the four flags the owner paused (the cadence,
        per-channel overdue, stale idea cards, "drafted, never marked posted") — step 0's last done-when condition,
        moved here when step 0 closed on 2026-12-17 (ADR 0089). If the report still flags one, this line becomes the
        fix to #235's `paused` switch
- [ ] **2. Community tiers — the design only** *(2026-12-31 → 2027-01-15)* — three tiers, all in the platform: **followers** (marketing; a very easy sign-in),
      **deeper involvement**, **community leaders** (the Create circle, earlier than the removed Phase 3 planned —
      [ADR 0078](decisions/0078-early-review-2026-12-vision-holds-where-we-are-today-rewritten.md)). The owner's words,
      which the design answers in full: *"after payment link should direct people to our website and suggest them to
      sign in to our broadcast community"*; the link checks whether the customer is already in a tier and shows the
      next step. The design says what the "payment link" is (the platform takes no online payment today); what the
      "broadcast community" is beside the WhatsApp group `FACTS.md` already names; how it meets the quote's private
      link, which is "no login" by design (the quotes track builds its link now and switches it on in production only after this step's ADR — ADR 0095); and the **privacy page
      and consent wording** a public sign-up needs — the site has neither (the legal wording is the owner's, with a
      lawyer's word where needed). **Resolves the open conflict with its own ADR:** an easy tier-1 sign-in against
      VISION's "membership by invitation" and `disable_signup`, which the grant audit asserts (this file's own lines
      that said the same — Phase 3 "created by team invitation only", Phase 6 "open the membership door" — were
      removed on 2026-12-10, [ADR 0086](decisions/0086-roadmap-later-phases-removed-what-follows-the-mandate-is-written-at-step-7.md);
      the conflict stands without them) → *a designed ladder, and the list of website work it needs, which step 11 builds*
- [ ] **4. Auto-publishing + daily Instagram stories** *(2027-01-15 → 02-28, in three phases; the reworked
      draft passes Gate 1 before 01-15)* — **phase 1** *(to 02-01)*: approved posts go out by themselves · **phase 2**
      *(to 02-15)*: the daily story card and the built reels · **phase 3** *(to 02-28)*: approved comment replies. What
      each phase holds is confirmed at the kickoff. Publishing without the owner's approval is outside the mandate: the
      draft asks for four weeks of approved publishing first, so March at the earliest. The 1b draft (branch `social-publishing-draft`: plan + ADR 0077, **Gate 1 open**): the
      owner approves each piece, a fixed job with no AI publishes it to Instagram and Facebook, then approved comment
      replies; full control is earned one post type at a time (its draft metric: ≥ 90% of approved pieces out within
      24 hours of plan, 0 wrong posts). Added by this mandate: a **daily story card advertising upcoming initiatives**,
      built from the יוזמות feed, and **the built reels unblocked**. **The owner approves
      every Arabic text** (decided 2026-12-31, ADR 0102). **It
      starts from the beginning** (owner, 2026-12-10): the earlier posting numbers are not carried or re-argued — the
      records say no reel went out, Instagram and Facebook each show two (2026-11-11) — so publishing and recording
      become one act, and the count starts at the first piece this step publishes. Open questions for its kickoff: does
      "what's happening, very well shown" put initiatives on the homepage (ADR 0058 says it shows none); does
      `media-intake` keep running while the pack is paused → *approved pieces out on time; initiatives advertised every
      day*. **Before Gate 1 the draft is reworked, not just approved:** it says how the publishing job signs in as its
      machine user (which credential, held where), ADR 0077's status waits for the gate, its dates are reset, and it
      answers what the block's review found:
  - [ ] **Hands off, or not.** The draft grants full control only after four weeks of approved publishing, 20 pieces
        and an approval screen in `/app` that no step builds. Inside this mandate the owner would approve every piece,
        a daily card included, each as a record merged to `main` — last quarter's bottleneck, daily. The rework says
        how a daily card goes out without the owner's hand every day, or the story is not daily
  - [ ] **The scheduler.** GitHub's schedule runs 4 to 23 hours late here and the delay is growing (the Sunday reports
        start near 23:00 for 17:00; the nightly rebuild lands the next day). The draft lists that as non-blocking; for a
        publisher with a 24-hour limit it is blocking
  - [ ] **The daily card.** Its source (an `/app/events` photo has no media ID and no consent scope — ADR 0069); its
        rendering (`video/GUIDELINES.md` allows local renders only); its number (Instagram story numbers last 24 hours,
        the weekly report cannot read them, and link stickers cannot be published, so "advertised every day" needs a
        measure); and a day with no upcoming initiative (the owner asked for stories daily *and* for initiatives
        advertised)
  - [ ] **Meta.** The three console answers from step 1's credentials session; a separate token for comment replies
        (the report's token must never read comment text); the schema file number (`62_` is also the quotes plan's)
  - [ ] **The reels, one by one** — six exist, not five: *moments* (rendered; waits for the §7 "one ask" amendment,
        Tier A, and the Arabic sign-off); *strategy-day* (consent cleared; Arabic sign-off, render); *team-day* (people
        on film, and no consent for social recorded in its brief; Arabic sign-off, render); *weekend* (no brief; its
        hours are seasonal and dated October, so it is not postable as it stands); *SunsetDream* (built, uncounted);
        *group-visit* (on branch `video-group-visit`, not on `main`, made for WhatsApp, which this job does not publish
        — its PR is opened or the reel is dropped). `video/GUIDELINES.md` still says the owner posts by hand: its own
        Tier-A amendment
  - [ ] **The closed block's lines that wait here:** the render smoke in `ci.yml`, the Meta safe-zone re-layout, and
        the weekend copy's Arabic pass with the `/app/events` weekend hours (**blocks the first post**)
- [ ] **5. Every channel connected and measured** *(2026-12-31 → 2027-01-15; Google's numbers follow when its
      approval arrives)* — **connect Google Business** (the `GBP_*`
      secrets have never been set; the access request, below, is filed first) and run its loop: posts, photos, review
      replies — and, checked first against Google's current rules, Q&A and `AggregateRating` on the site (both may be
      moot: the Q&A API may be retired, and a business's own rating markup may earn no stars) → *GBP calls and
      direction requests*; the channel-profile fix list in [`content/channels/`](../content/channels/) — the fields a
      logged-out read cannot see first (the WhatsApp profile, the Google description, services and hours, the
      highlights, the Facebook button), Claude drafts HE + AR, the owner edits each app → *zero mismatches against
      `FACTS.md`*; **UTM on every owned link** (GBP website button, Instagram / Facebook bios, shares), with **"where
      every CTA goes"** decided first (owner, 2026-10-28, open since: which link each channel's call to action points
      to); in the marketing report: `share_click`, per-page Search Console numbers for `/happening/`, and the gaps in
      the Meta numbers it has carried since W48 (`follows_and_unfollows` has no number; Facebook's reaction and comment
      counts are refused by design); connectors live in the owner's sessions only, never in the automated agents
      (Windsor.ai the candidate, coverage checked at kickoff). **"With Claude's ability to manage"** (the owner's
      words) is true today for Instagram and Facebook only, through step 4: the kickoff says, per network, what Claude
      does — publish, reply, edit the profile — and what stays by hand for want of an official route (WhatsApp; Google
      posting to be checked). WhatsApp status views have no official number, so "measured" is stated per network. Open
      question for its kickoff: which networks "all the social networks" means beyond Instagram, Facebook, Google
      Business and WhatsApp (a TikTok account is already linked from the Facebook page) → *visible and measured on
      every network, every week*
  - [ ] **The Google Business Profile API access request filed** (owner; moved here from step 0 on 2026-12-17; the
        steps are the owner's setup under "Delivery" in [plans/marketing-weekly-report.md](plans/marketing-weekly-report.md):
        a dedicated Manager account, a Cloud project, the request) — "Google's approval has no known duration", so its
        numbers may come after 01-15. The click path was given to the owner on 2026-12-17; on 2026-12-31 the owner was not
        sure it had been sent — **check first**
- [ ] **6. AI search** *(2026-12-31 → 2027-01-15; what changes pages goes into step 11)* — the same facts everywhere (site, GBP, socials), `facts.txt` / `llms.txt`
      expansion, answer-first FAQ, the AI-citation check (the manual check of ADR 0052 until a paid source is decided);
      the search half of the old item 3 — internal links between pages, the local queries the stories do not cover;
      backlinks (tourism, food / travel, Arab-society media; the owner's outreach, Claude drafts). **Its kickoff takes
      the baseline before any work:** the AI-citation log has never had an entry, and "referring domains" has no source
      while Ahrefs / Semrush stay a paid decision (ADR 0047) — the measure and its source are named first. "Internal
      links between pages" meets ADR 0050 ("story pages carry no links in the body text"): raised at kickoff, not coded
      around. Signals already in the reports: `chatgpt.com` referrals two months running, and local queries sitting at
      positions 4–10 → *citations and referrals from AI answers; local-pack impressions, direction requests; referring
      domains*
  - [ ] **The 90-day fact re-check of the five live story pairs** (moved from the stories, paused) — due on four of them
        since 2026-12-24, on the fifth from 2027-01-04
- [ ] **7. Short review** *(2027-02-22 → 02-28)* — replaces the 2027 milestones session (owner, 2026-12-31). What
      worked, what is not finished and where it goes, what the quotes track's state means for the year, and what follows
      the mandate, read against the business plan
      ([ADR 0086](decisions/0086-roadmap-later-phases-removed-what-follows-the-mandate-is-written-at-step-7.md)): the
      unpicked candidates and the internal bookings half (reservations and a staff calendar on the events spine) too.
      It also places what the block's review found without a home: the Futura licence decision; the site's
      proof section and one URL per language (out of scope in
      `plans/site-redesign-business-first.md`); the pre-drafting routine and the
      channel-spec refresh job (`plans/content-media-foundation.md`); the monthly
      feedback digest's inputs (it has never had one); and ADR 0042's "revisit at a quarterly review"
- [ ] **8. Venue rental — a stand-alone subject** *(2027-02-15 → 02-28)* — the offer itself is settled in
      the business plan and its page is ready by 02-14 (step 11); this step is its own strategy, offer (no prices in the
      repo) and marketing, separate from business events. `FACTS.md` already describes renting the whole place — a
      day, a weekend or longer, for a workshop, a retreat or a private event — so the kickoff says whether private
      events are this offer or their own. Its counter is the planner's events, moved to GA4 in step 1 → *rental
      inquiries*
- [ ] **9. Paid ads** *(2027-02-15 → 02-28)* — the plan from 02-15, then **one small live campaign from 02-22, only if
      its landing page is ready** (owner, 2026-12-31). The paid path is proven end to end first: UTM on every ad URL, the
      campaign landing in GA4 as `Paid Search` / `Paid Social`, Meta Pixel `Contact` firing, `whatsapp_click`
      attributable by `page_slug` *and* source. The kickoff picks Google or Meta for the first campaign and decides the
      home of the Meta paid track, which ADR 0068 left to this step; the budget is the owner's. It needs step 5's UTM and
      step 11's landing and privacy pages → *cost per WhatsApp conversation*
- [ ] **10. Business plan** *(2026-12-31 → 2027-01-15, the first of the four)* — what the business is today, written for
      the owner and for Claude, from an interview with the owner. The full plan is **private, outside this repo**
      (numbers, prices and customers never enter it). A short public summary without numbers lives in `docs/`, so that
      every session and report can weigh work against it. It also settles who the website, the rental and the ads
      speak to → *an approved plan; every open step below it names what it serves*
  - [ ] The interview, the private plan, the owner's approval
  - [ ] The public summary; every open step gets its "serves" line; VISION checked against it, a conflict raised
  - [ ] The weighing rule wired into CLAUDE.md, `product-context`, `session-start` and the weekly review (Tier A)
- [ ] **11. Website rebuild** *(2027-01-15 → 02-28)* — the scope is set on 01-15 from the business plan and the tiers
      design (owner, 2026-12-31), a new look included or not. It starts by finding out why `/business/` brought no
      WhatsApp click in the 22 days after the last redesign (item 1a). If time runs short, the first line below goes
      first → *the metric is named at its kickoff*
  - [ ] **Business and rental pages** — by 2027-02-14, before the ads need them
  - [ ] **The tiers work** (was step 2b) — the follower sign-in, the post-payment link, and the privacy page with
        consent wording, HE + AR, by 02-28 — **the privacy page by 02-21**, since the ads (step 9) need it. It touches sign-up and `supabase/` (Tier A), and the auth emails beside the
        invite are still stock English ([modules/users.md](modules/users.md))
  - [ ] **The page changes from step 6**, and at the kickoff: which follow-ups of 1a (above), the proof section and one
        URL per language belong in it

## The roadmap board *(parallel track; owner, 2026-12-17)*

*Runs beside the mandate and takes no rank in it
([ADR 0089](decisions/0089-roadmap-board-is-a-read-only-parallel-track-step-0-last-lines-move-out.md)). The quotes
track is the other lane; its section is below. This file stays the single tracker: the board reads it and never
writes it, so a change is made here and the board follows at its next snapshot.*

- [ ] **The roadmap board** — a private claude.ai page that shows the current block, its steps and dates, the
      owner's actions, the outcome checks, the module logs, the open PRs and branches, the staging queue and the
      night-shift issues on one screen; read-only, refreshed by a snapshot a session pushes (started 2026-12-17).
      Its generator reads `origin/main` and GitHub only — public data, nothing from the Drive fence. Edits from the
      page and an admin module in `/app` wait in `docs/ideas.md` for the January monthly batch

## Quotes — the shared quote *(parallel track; owner, 2026-12-10)*

*Runs beside the mandate above and takes no rank in it
([ADR 0082](decisions/0082-quotes-shared-quote-runs-as-a-parallel-track-beside-the-dec-feb-mandate.md)).
One initiative through `feature-spec`; its customer link is built now, stays off in production, and is
re-checked against step 2's tiers design before it is switched on
([ADR 0095](decisions/0095-the-rest-of-the-shared-quote-ships-as-one-pr-one-owner-check-at-the-end.md)).
**Building since 2026-12-17**
([ADR 0090](decisions/0090-quotes-track-builds-now-beside-the-mandate-not-from-march.md)): the mandate's
deadline does not move, and in a week both need the owner the mandate step goes first.*

- [x] **The shared quote** *(live 2026-12-24, #257; customer links on since 2026-12-24, ADR 0101)* — the quote becomes a working document shared with the customer by a private
      link: built from three verticals (מקום / אוכל / תוכן), commented on by the customer, approved by both
      sides, then turned into a contract generated from it and signed on the link; the calendar is the
      module's home; every approved quote carries its expenses per vertical in the finance books and shows
      its profit. Outcome: *deals closed through the link*.
      [plans/quotes-shared-document.md](plans/quotes-shared-document.md) — kickoff 2026-12-10
      (ADRs 0082–0084); **Gate 1 approved 2026-12-10**; both design mocks approved 2026-12-17, which added
      the next step on every quote and the two recorded payments
      ([ADR 0091](decisions/0091-a-signed-quote-is-paid-in-two-recorded-payments-and-every-quote-names-its-next-step.md))
  - [x] PR 1 — the customer page at `/quote/` with made-up data — #242, live 2026-12-21 after three review
        rounds on staging
  - [x] Everything left (the old PRs 2–11) — **one PR** (ADR 0095) — #257, live 2026-12-24; close-out in the plan
- [x] **Final price, waived deposit, line discounts** *(live 2026-12-25, #260; outcome check 2027-01-22)* — a signed quote is updated at the end (participants, price)
      with the owner's approval, a deposit can be waived, a line has its own discount:
      [plans/quotes-final-price.md](plans/quotes-final-price.md), [ADR 0100](decisions/0100-a-signed-quote-changes-only-by-an-owner-approved-update-kept-beside-the-contract.md)
- [ ] **The two checks owed on customer links** — links are on in production for now ([ADR 0101](decisions/0101-customer-links-stay-on-in-production-before-the-community-tiers-decision.md)):
      check the link against the community-tiers ADR once it is written (mandate step 2); the lawyer sees the
      cancellation sentence, the contract signed by Lev Yam alone, and an update agreed without a new signature
- [x] **Past quotes in the calendar** — 13 past events corrected on production 2026-12-24 (the plan's close-out)

## Parked until a trigger *(deferred)*

*Each line names what un-parks it. None is current work.*

- [ ] **Stories, rethought** (was mandate step 3; paused by the owner 2026-12-31, ADR 0102) — trigger: the owner resumes
      them. The five live pairs stay online. What waits: what the pages are for, their pace and whether they continue;
      the open outcome check and the close-out of
      [plans/stories-authoring-tool.md](plans/stories-authoring-tool.md) (Q4 item 4 is ticked only then); that item's
      three parked sub-items; the `FACTS.md` gaps (with public transport and boat sizes); the tool's leftovers (the FAQ ↔
      JSON-LD check, the uncommitted page builder, the hero image's missing size)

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
- [ ] **Big media out of the repo** — trigger: `img/` passes 100 MB (64 MB on 2026-12-10) or story montages
      become routine; clips then move to object storage ([plans/content-media-foundation.md](plans/content-media-foundation.md),
      open question 6 — the owner confirms the number)
- Module-level open items stay in their logs: [finance](modules/finance.md) (the reversed-cash
  `by_payment` column), [users](modules/users.md) (bilingual `core.modules` / `core.permissions`
  labels), [events](modules/events.md), [pos](modules/pos.md), [quotes](modules/quotes.md)

## The 2027-01-01 re-check list — decided 2026-12-10 ✅

*ADR 0045's list was decided at the early quarterly review ([ADR 0079](decisions/0079-observability-home-retired-ga4-takes-the-events-deferred-items-into-the-hygiene-block.md)):
the observability home is retired (the dead RUM tag goes, the events worth keeping move to GA4, Bluebox stays —
*reversed 2026-12-20: Bluebox goes too, [ADR 0093](decisions/0093-bluebox-tracing-removed-until-the-2027-04-01-review-the-platform-has-no-telemetry.md)*);
the passkey library bump, the credentials session, the break-glass check and the skill evals run in step 1 of
the Dec–Feb mandate. An eighth item, added by the then-unmerged ADR 0074 — Arize tracing of Claude Code sessions,
keep or drop — was decided in the same step: dropped 2026-12-31 ([ADR 0103](decisions/0103-arize-tracing-of-claude-code-is-dropped-back-only-with-an-ai-feature.md)). The 2027-01-01 review becomes a short progress check of that mandate.*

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
