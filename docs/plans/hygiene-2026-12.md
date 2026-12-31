# Step 1 — hygiene: the run sheet (by 2026-12-31)

Step 1 of the Dec 2026 – Feb 2027 mandate ([ROADMAP.md](../ROADMAP.md), Phase 2b;
[ADR 0080](../decisions/0080-early-review-architecture-invariants-hold-one-rolling-refresh-pr-hygiene-block.md) §3,
[ADR 0079](../decisions/0079-observability-home-retired-ga4-takes-the-events-deferred-items-into-the-hygiene-block.md)).
It is not an initiative: no kickoff, no outcome metric. This file is what a session needs to do any part of it without
the conversation that planned it (2026-12-20). The roadmap stays the tracker; this file is not a second one.

**Shape (owner, 2026-12-20): the whole step is one PR** — branch `step1-hygiene`, Tier A (it touches `supabase/`,
`.github/workflows/`, the leash, `js/wa-track.js` and the passkey function). What cannot be a PR — the owner's
console work, applying the schema to each tier, the Sunday-report watch — runs around it, listed below.

**Done when:** every box under step 1 in the roadmap is ticked; the PR is merged **by 2026-12-30**, a day before the
2027-01-01 quarterly and monthly runs; `VIDEO_GUIDELINES_PAT` is renewed before its 2027-01-04 Monday run.

**The cost of one PR, accepted:** the Monday refresh PRs of 12-21 and 12-28 still open before the rolling-PR fix
lands (the owner closes them, or the first rolling run absorbs them); a gate finding anywhere holds all of it; the
review covers about 80 files.

## Decisions of the planning session (2026-12-20)

- **The Dynatrace-only events move to GA4, all four groups;** `whatsapp_click`'s `source` becomes `cta`
  ([ADR 0092](../decisions/0092-the-dynatrace-only-site-events-move-to-ga4-whatsapp-click-source-becomes-cta.md)).
- **Bluebox is removed entirely until the 2027-04-01 review** — code, secrets, skills, docs
  ([ADR 0093](../decisions/0093-bluebox-tracing-removed-until-the-2027-04-01-review-the-platform-has-no-telemetry.md)).
- **The observability docs carve-outs are dropped as moot** (ADR 0079): the two H9 plans get the closing note.
- **The production-context step of H9 P5 is moot** with Bluebox gone (ADR 0093); item (d) of the instruction-file
  hygiene shrinks to MODULE-TEMPLATE's wording.

## The owner's actions (no session needed)

| # | Action | Where | Needed by |
|---|---|---|---|
| 1 | **Reset the staging database password.** Every staging schema change, the staging grant audit and the quotes track's PR 2 go through the management API's SQL path, which fails with `28P01` | Supabase → project `lev-yam-staging` → Project Settings → Database → Reset database password (store it in the password manager; nothing goes in the repo) | **today** — the PR's staging step needs it |
| 2 | **The credentials session:** `VIDEO_GUIDELINES_PAT` first (90 days from 10-06); regenerate `CLAUDE_CODE_OAUTH_TOKEN` (`claude setup-token`); rotate `GOOGLE_SA_KEY`, `META_ACCESS_TOKEN`, `SUPABASE_ACCESS_TOKEN`, `CLOUDFLARE_API_TOKEN` and the Supabase CLI token; delete `ANTHROPIC_API_KEY` (no workflow uses it); test the break-glass sign-in; read the expiry of the Meta token and of `GITHUB_DISPATCH_TOKEN` (a 1-year PAT, a function secret); read Supabase egress and storage against the free tier | GitHub → the repo → Settings → Secrets and variables → Actions; each vendor's console. Claude gives the click path per secret in the session | **12-31** (the PAT: before 01-04) |
| 3 | **The three Meta console answers** for step 4's Gate 1: does Instagram publishing need `ads_management`; must the app be live for posts to be public; is a never-expiring token allowed | Meta for Developers → the app | **12-31** (Gate 1 is 01-09) |
| 4 | **Arize: keep or drop** — read its retention and data-processing terms (ADR 0074, branch `adr-arize-ax-data-flow`) | arize.com, the account's legal pages | **12-31** |
| 5 | **Register the GA4 custom dimensions** for `cta` and the new events' parameters (ADR 0092) | GA4 → Admin → Custom definitions → Create custom dimension (event scope) | after the merge |
| 6 | Localhost confirmation, staging sign-off, the go-ahead for prod (Tier A) | the session gives the commands and the click-list | at the gate |

## The PR — what it changes, by part

### A. Function EXECUTE hardening — `supabase/`

- **New file `supabase/schema/70_function_execute_hardening.sql`** (61 is taken; the quotes track has claimed 62–69;
  70 sorts after every function it touches). One new file is one management-API call per tier; editing the nine
  originals would mean re-applying files with side effects (`43_pos_cutover.sql` is a one-shot cut-over, `60_` drops
  and re-creates views).
- **18 revokes** — `revoke all on function … from public, anon, authenticated` for the 15 trigger functions:
  `finance.set_updated_at`, `quotes.touch`, `quotes.stamp_quote_dates`, `quotes.contract_before_write`,
  `quotes.confirm_event_on_sign`, `events.touch`, `events.task_done_stamp`, `quotes.project_event`,
  `quotes.plan_money_on_sign`, `quotes.settle_on_paid`, `pos.set_actor_from_jwt`, `pos.touch_menu_actor`,
  `finance.entries_guard`, `finance.expected_guard`, `events.guard_source`; and `revoke … from public` for the three
  helpers.
- **3 grants the roadmap line does not name** — without them the public pages and staff editing break:
  `events.next_occurrence` → `anon, authenticated` (the `events.feed` / `events.passed` views are
  `security_invoker`; the deploy-time `/happening/` render reads them as anon); `events.publishable` and
  `events.valid_image_paths` → `authenticated` (they sit in CHECK constraints on `events.events`).
- **Tests:** a catalog assertion in `supabase/tests/rls_matrix.sql` — no function in the project schemas executable
  by PUBLIC (`pg_proc` + `aclexplode`), which covers the class, not just the 18; the anon feed and passed reads and
  the manager's publish and image-path update stay green. `audit-grants.mjs`'s "unrevoked by the files" bucket
  becomes fatal, so the class cannot return. `node supabase/tests/build-baseline.mjs --write`.
- **Deploy order:** staging, then prod **and the merge back to back, minutes apart** — the prod deploy's gating audit
  fails in *either* gap: prod with `70_` against `main`'s files reads the three helpers' explicit grants as drift;
  `main` with `70_` against a prod without it reads the 18 live PUBLIC grants as drift. Every `deploy.yml` run in the
  gap stops at the audit — the nightly (22:30 UTC) and each `rebuild-site` dispatch from an `/app/events` publish — so
  `/happening/` is not rebuilt. So: away from 22:30 UTC, the owner not publishing; apply `70_`, merge, re-run the
  deploy if one failed. *(Corrected at the gate, 2026-12-21: the plan said "prod before the merge", and a gap of
  days would have stopped the rebuilds.)* A missing grant never shows as drift: the anon feed is checked by hand
  on both tiers after applying.

### B. Passkeys and the Edge Functions — `supabase/functions/`, `app-src/src/lib/`, `ci.yml`

- `@simplewebauthn/server` `^10.0.0` → the current major, pinned in the two `npm:` specifiers of
  `passkey-verify/index.ts`. The credential shape changes: `registrationInfo.credential.{id, publicKey, counter}`
  (lines 161–164) and `credential: { id, publicKey, counter, transports }` in place of `authenticator` (202–207). The
  stored format (`core.passkeys`: base64url id and key) does not change — checked against the new version's types
  before the bump.
- The browser's `startRegistration` / `startAuthentication` take `{ optionsJSON }` (`lib/passkeys.ts:29, 39`).
- **A rate limit on `login/options`** (pre-auth, `--no-verify-jwt`): before inserting a challenge, count the
  challenges created in the last minute (the table is purged every five minutes) and answer `429` above a global cap
  of 300 a minute. No new schema. The cap is global, not per caller: the forwarded-IP header can be set by the caller,
  so it is no key (gate decision, 2026-12-21, below).
- **`deno check`** over `supabase/functions/*/index.ts` in `ci.yml` (Deno set up with a SHA-pinned action).
- **Bluebox out (ADR 0093):** `_shared/otel.ts` and the `traced()` wrappers go from all five functions;
  `supabase/README.md`'s telemetry section goes.
- **Tier operations:** the five functions deployed to staging (`--use-api`), the passkey sign-up and login and the
  users admin functions re-tested there (invite, delete, deactivate, reactivate, set password, confirm email, send
  reset — closes the users log's "verify on staging" bug); then prod with the owner's go-ahead; then the `OTEL_*`
  secrets unset on both tiers, one at a time.

### C. Dynatrace out — the public site (ADR 0079, ADR 0092)

- **The RUM tag** (a comment and one `<script>` line, byte-identical `src`) leaves 24 pages: `index.html`,
  `business/index.html`, `happening/index.html` + `ar/`, `happening/_item.html` + `.ar`, `stories/_template.html` +
  `.ar`, `stories/_hub.html` + `.ar`, and the twelve committed story pages. It sits in `<head>`, outside the stamped
  chrome. `stories/index.html` + `ar/` are regenerated (`node scripts/gen-stories-index.mjs`), never hand-edited.
- **The event calls:** every `bizEvent` / `dynatrace.sendBizEvent` sender goes (`js/wa-track.js`, `app.js`,
  `business.js`, `planner.js`); the ADR 0092 events go through `LevYamTrack` to GA4; `whatsapp_click`'s `source` →
  `cta` (`js/wa-track.js:66`). `tests/bizevents.html` and `tests/bizevents-e2e.html` are deleted.
- **Verified** on localhost with the GA4 debug view or a `gtag` spy: each new event fires once with its parameters,
  on the homepage, `/business/`, a story page and `/happening/`, in both languages; no request to a Dynatrace host.
- **The sweep:** CLAUDE.md (the analytics paragraph, the telemetry line, the risk-tier "analytics/RUM wiring", the
  Automations "eyes Dynatrace/Bluebox", `tests/`), `README.md`, ARCHITECTURE §6b ("RUM already covers it"),
  `docs/MODULE-TEMPLATE.md`, the `feature-spec` skill and its plan template, `quarterly-review/architecture-audit.md`
  and `evidence-pack.md`, the `weekly-review` skill (Alerts, "cost per merged PR: n/a until H9.5-E", the Davis query,
  Sources), `weekly-review.yml`, `monthly-triage.yml` (the obs audit section), `claude.yml` (the `dtctl` denies),
  `agent-report.yml` (the "rotated at the 2027-01-01 review" comments), `scripts/check-tier.mjs`'s comment,
  `.claude/settings.json` (`dtctl` and `bluebox` entries), `docs/company-of-one-operating-system.md`; closing notes in
  `master-execution-plan.md`, `marketing-analytics-wiring.md`, `observability-coverage.md`,
  `observability-best-practices-adoption.md` and `bluebox-observability.md`. The `obs-best-practices`,
  `production-query` and `bluebox-*` skills are removed (ADR 0093).

### D. Workflows

- **One rolling video-refresh PR** (ADR 0080): `video-guidelines-refresh.yml` pushes a fixed branch
  (`video-guidelines/rolling`), rebuilt from `main` each run, and edits the open PR instead of opening one. Its wrong
  header claims go with it: the `GITHUB_*: /dev/null` lines and `id-token: write` (it passes `github_token`, so no
  OIDC call is made — the reasoning in `agent-report.yml`).
- **GitHub-Actions bumps auto-merge** (ADR 0085): `cooldown` of 7 days in `.github/dependabot.yml`; the auto-merge job
  takes `github-actions` minor/patch with `build` and `tier` green; majors wait; the workflow writes the Tier-A line
  itself. The npm-branch guard's reasoning (a bump must not run a new action with a write token) is kept for the new
  branch. CLAUDE.md's dependabot paragraph and Automations row follow.
- **`gh` away from the report agents:** a fixed step in `agent-report.yml`'s snapshot job dumps the PRs and issues the
  four skills read (merged PRs with bodies and timings, open PRs, the newest report issues and their bodies) into
  `.reports/`; the callers' `allowed_tools` lose `gh`; the skills' `queries.md` read the files.
- **The report gate's other follow-ups** ([marketing-weekly-report.md](marketing-weekly-report.md)): a unit test that
  pins `reason()`'s rule order (`scripts/lib/scrub.mjs`); `follows_and_unfollows` stays a named gap, stated in the
  report template; the `post-days` line is ticked (produced at close-out).
- **The 2027-01-01 runs:** `quarterly-prep.yml` and `monthly-triage.yml` stop asserting present state (ADR 0062) — no
  "first Phase 2 initiative", no "gate into Phase 2"; the quarterly prompt reads the roadmap's current block and, when
  its lead paragraph calls a run a progress check, assembles the short progress check instead of a full pack and
  agenda.
- **The weekly review's noise:** dependabot authors excluded from the drift list; the window's lower bound made
  exclusive (a merge on the boundary day counted twice); `claude.yml` triggers on a comment's own text, not the PR
  body's, so a bot PR whose description says "@claude" no longer starts it.

### E. Instruction files

- (a) CLAUDE.md "Roadmap item close-out" adds: `docs/modules/<module>.md` updated.
- (b) `quarterly-review/evidence-pack.md`: ADR 0079 and ADR 0093 in place of ADR 0045; the garbled "whose
  **Status**" duplicate fixed.
- (c) the two workflows, above (D).
- (d) `docs/MODULE-TEMPLATE.md`'s instrumentation-by-default names GA4 for public surfaces (no Dynatrace bizevent,
  no platform telemetry until April).
- (e) the Q4 item numbers become names: `marketing-report/SKILL.md:40`, `queries.md:26`, `report-template.md:103`,
  and the headers of `marketing-report.yml`, `video-guidelines-refresh.yml` and `agent-report.yml:323`.
- (f) `quarterly-review/vision-audit.md`: the request → approve door asked without "earlier than Phase 6" (ADR 0086).
- (g) `content-week`: reads `content/channels.json`'s `paused` block and stops with one line while it is set; the
  November numbers (ADR 0072) become a pointer to the cadence in `channels.json`; its EVALS case 1 follows.
- (h) `session-start`: a step is in progress by its own bold state, not by linking a plan; a parallel track's current
  line is offered beside the block's (one option), not only once the block is empty.
- (i) ARCHITECTURE "CI has exactly two secrets" → the secrets by name and who reads each; `supabase/README.md`'s
  "self-signup is currently open on prod" → closed on both tiers (read 2026-12-10); a note on the staging
  password and `28P01`.
- **The POS menu exemption** in CLAUDE.md (ADR 0088): "No prices anywhere in the repo" names the venue's offer; the POS
  menu prices in its schema seed and the fixtures that mirror them are exempt.

### F. Skill evals

- Every case of the thirteen `EVALS.md` files run in a fresh subagent in this repo (39 cases), pass/fail and the
  date recorded in each file; a failure is fixed in the skill or recorded as a finding with the owner. Cases made
  stale by this PR (content-week case 1, weekly-review's "observability home pending") are rewritten first.
- `verify` gets its three cases. (`production-query` is removed, ADR 0093.)

### G. Loose ends (docs)

- `docs/ideas.md`: the context-graph line — trigger met (93 ADRs), to the January monthly batch; the AI pre-review
  line — answered by ADRs 0080 and 0085; the December-season line — expired.
- `docs/modules/events.md` gains the two follow-ups from `plans/events-whats-happening.md`: `friendlyError` shows raw
  PostgREST text for unmapped errors; `events.tasks` is readable with `events.view` alone.
- `plans/users-hardening.md`'s close-out dated (2026-07-15, from commit `a4e2aa4`).
- The roadmap: step 1's lines ticked; its Bluebox line rewritten to ADR 0093; "span delivery was never confirmed"
  corrected (confirmed once, 2026-08-12).

## One thing to watch, not to do

**The Sunday report of 2026-12-20** (step 0's last done-when, ADR 0089) should carry none of the four flags the
owner paused: the cadence, per-channel overdue, stale idea cards, "drafted, never marked posted". The run had not
landed at planning time (Sunday runs land 6–14 hours late). Read the issue, including its comments, when it lands. If
a flag shows, the fix to #235's `paused` switch joins this PR.

## The sequence

1. **Build** in the worktree `../lev-yam-step1` (another session may share the main checkout), parts A–G, uncommitted until the
   gate has passed on the whole diff (CLAUDE.md: no commit before the gate); then committed by part.
2. **Localhost:** `supabase db reset` + the RLS matrix to `RLS MATRIX: ALL ASSERTIONS PASSED`; headless screenshots
   of the changed pages at 360 / 390 / 1280; the GA4 event spy; passkey sign-up and login on the local stack.
3. **The gate:** `/simplify`, then `/code-review high` and `/security-review` concurrently, as subagents; `/verify`.
4. **Staging** (needs the owner's action 1): `70_` applied, `notify pgrst`, the grant audit at 0 drift; the five
   functions deployed; the branch pushed onto `staging`; the click-list to the owner; sign-off.
5. **Prod** (the owner's go-ahead): `70_` applied, the audit at 0 drift, the five functions deployed, the `OTEL_*`
   secrets unset; then the merge — **by 2026-12-30**.
6. **Close-out** below; the roadmap ticked.

## What's left (written 2026-12-21)

**Done on 12-20/21, uncommitted in `../lev-yam-step1`:** parts A–G built (117 paths); localhost step 2 run (RLS matrix
green; no overflow at 360 / 390 / 1280 on the changed pages; every GA4 event spied in both languages, no Dynatrace
anywhere; the passkey round trip on v14 and the rate cap (429 past it); the admin functions' 200 / 403 / 401); the 39 eval
cases run and recorded; gate step 1, `/simplify`, applied (below). **The watch item is closed:** the Sunday report of
12-20 ([#245](https://github.com/OrCoAI/lev-yam-main/issues/245)) shows the cadence and overdue lines as paused and
none of the other two flags, so #235's switch needs no fix.

| # | Step | Who | When | Done when |
|---|---|---|---|---|
| 1 | Gate step 2: `/code-review high` + `/security-review`, concurrent subagents, on the whole diff; every finding fixed or waived by the owner; a fix in cleared code re-runs that pass | Claude | 12-21 | both clean |
| 2 | Gate step 3: `/verify` — the RLS matrix after `build-baseline --write` + reset, the passkey round trip, the GA4 spy, the screenshots, re-run on the final tree | Claude | 12-21 | all green |
| 3 | **Localhost confirmation (Tier A):** the owner opens the served site and `/app`, clicks the list Claude gives, says yes | owner | 12-22 | the owner's yes |
| 4 | Commit by part (A–G), push the branch, open the PR with `**Tier:** A`; `ci.yml` and `tier.yml` green | Claude | 12-22 | PR green |
| 5 | **Staging** — blocked on the owner's action 1 (the database password): `70_` applied by the management API, `notify pgrst`, the grant audit at 0 drift; the five functions deployed (`--use-api`); the branch merged onto `staging`; the smoke routes; the click-list (passkeys, the users admin actions, the GA4 events, a share) | Claude, then the owner signs off | 12-22 → 12-27 | the owner's sign-off |
| 6 | **Prod** — with the owner's go-ahead: the five functions deployed and `OTEL_*` unset one at a time on both tiers (any time after staging); then, **in one sitting with step 7**, away from 22:30 UTC and with no `/app/events` publish in between: `70_` applied | Claude | 12-28 → 12-29 | functions answering |
| 7 | **Merge**, minutes after `70_` reaches prod (part A, Deploy order); the deploy re-run if one failed in the gap; the audit at 0 drift on the merge's deploy | owner, Claude | **by 12-30** | on `main`, audit 0 drift |
| 8 | Close-out below, the roadmap's step-1 lines ticked, ADR 0085's status line (in force), the owner's action 5 (GA4 dimensions) | Claude, owner | 12-30 | the summary seen |

**The owner, besides the table:** close the last weekly refresh PR, [#230](https://github.com/OrCoAI/lev-yam-main/pull/230)
(`video-guidelines/2026-W51`) — the rolling branch replaces it, and the workflow no longer closes old ones itself.
Actions 2–4 above stay due 12-31.

**`/simplify`, 2026-12-21 — applied:** `wa-track.js` sends both of its events through `event()` (an undefined value
keeps the default); `admin-invite` and `admin-user-ops` use the shared origin list; `passkey-verify` uses the shared
`cors` / `json` / `requireUser` (its 401 carries CORS without a re-wrap; a disallowed origin gets `'null'`, not an
echo); a dead branch and five leftover one-statement blocks from the telemetry removal; `WA_KEY_SOURCE` → `WA_KEY_CTA`;
the dump step's merged-PR window is the caller's `pr_days` (weekly and marketing 14, monthly 35, quarterly 100); the
Deno type-check runs only when `supabase/functions/` or `ci.yml` changed; the one-time loop closing weekly refresh PRs
removed. **Skipped, with the reason:** the `app.js` GA4 fallback (dropping it changes what a page without
`wa-track.js` sends); callers passing `lang` that `event()` would fill (a behaviour check across three pages for no
gain); one shared `deny` / handler wrapper for the five functions, a default-privileges revoke in place of the
per-function list (the grant audit cannot read default ACLs yet), one table for dependabot's classes in
`check-tier.mjs`, one job for both dependabot ecosystems, the "no `gh`" sentence said once in `agent-report.yml`, and
`data-bizevent-source` → `data-cta` (stamped chrome, 23 pages) — each a follow-up, listed in the close-out;
`Promise.all` for the purge and the rate count (one round trip on a rare path).

**Gate step 2, 2026-12-21:** the security review found no high or medium, three lows; the code review one important
finding (the prod deploy order, fixed in part A and rows 6–7 above) and nits, all fixed; the re-review of the fixes
was clean. The owner's decisions on the lows:
- **A fork PR could take over the rolling refresh branch's PR** → fixed: the lookup keeps same-repo PRs only.
- **The `login/options` cap could be filled by anyone, locking out passkey sign-in** → the cap is raised from 30 to
  300 a minute, still one global count. A per-IP key was ruled out because the forwarded-IP header can be set by the
  caller; the challenge table stays under ~1,500 rows between purges.
- **The Actions auto-merge could merge a minor bump of `claude-code-action`**, the action that holds the agent's
  token → excluded: its bumps wait for the owner at any version ([ADR 0085](../decisions/0085-github-actions-bumps-auto-merge-after-seven-days-majors-wait.md), amended 2026-12-21).

**Gate step 3, `/verify`, 2026-12-21, on the final tree — all green:** `build-baseline --write` + `supabase db reset`,
the RLS matrix `ALL ASSERTIONS PASSED`, no application function executable by PUBLIC; the passkey round trip
(password login → register → sign out → passkey login); 305 calls to `login/options` → 300 × 200, then 429; every
GA4 event spied on the homepage, `/business/`, a story pair, both hubs and an item pair, none to Dynatrace; 24 shots
at 360 / 390 / 1280, no overflow; the platform's lint, unit tests and build; the generators' `--check`,
`check-content`, the scrub test, the baseline and permission drift.

## Close-out

*(2026-12-21, the day the PR merged.)*

**What shipped:** [#246](https://github.com/OrCoAI/lev-yam-main/pull/246), parts A–G as above, merged 2026-12-21
09:27 UTC; nine days before the 12-30 deadline. Everything in step 1 is done except the owner's **credentials
session** (action 2, by 12-31; `VIDEO_GUIDELINES_PAT` before 01-04), so step 1's roadmap line stays open for that
one sub-line.

**Applied to the tiers, by hand:**
- **Staging** (12-21): `70_` through the management API, `notify pgrst`, grant audit 18 drift → 0. The anon
  `events.feed` / `events.passed` read, and the three grants checked by `has_function_privilege`. The five functions
  deployed (`--no-verify-jwt --use-api`, as they were live). The `OTEL_*` secrets (4) unset one at a time. The branch
  was merged onto `staging` and the deploy came back green.
- **Prod** (12-21, the owner's go-ahead): the five functions deployed. The `OTEL_*` secrets (4) unset one at a time.
  `70_` applied at 09:27:15 UTC with the audit going 18 → 0 drift, then the merge eleven seconds later. The merge's
  deploy passed its grant audit and the production smoke check; no `deploy.yml` run fell in the gap. Checked from
  outside afterwards: no Dynatrace on any page, the new `wa-track.js`, passkey `login/options` answering.
- **No permission rows changed.** Nothing was deleted from either database. The only staging writes were the test
  passkey (removed) and the seed staff account's admin actions (returned to its seed state).

**Staging checks, run by Claude at the owner's request** (the owner signed off on them):
- The passkey round trip through the built UI with a virtual authenticator.
- The users admin actions (the module log's Done entry).
- Every GA4 event and a share in both languages.
- Quotes and `/quote/`.
- A rolled-back staff edit on an event, proving the triggers still fire after `70_`.

**Decided on the way** (all recorded the same day):
- The passkey cap is 300 a minute, global (the gate decision above).
- `claude-code-action` bumps wait for the owner, and `check-tier.mjs` derives the Tier-A line for dependabot's
  workflow PRs rather than the workflow writing it. Both are amendments to
  [ADR 0085](../decisions/0085-github-actions-bumps-auto-merge-after-seven-days-majors-wait.md), now in force.
- The deploy order became "prod and merge minutes apart" (part A).

**Left out, as follow-ups** (ordinary, no block; none blocks a later step):
- One shared deny / handler wrapper for the five Edge Functions.
- A default-privileges revoke in place of the per-function list. The grant audit cannot read default ACLs yet.
- One table for dependabot's classes in `check-tier.mjs`, and one auto-merge job for both ecosystems.
- The "no `gh`" sentence said once in `agent-report.yml`.
- `data-bizevent-source` → `data-cta`: the attribute's name outlived Dynatrace. Its values are uneven as well
  (`happening-header` beside `stories_header`, and the shared chrome sends `stories_header` from `/happening/`), and
  GA4 reports them verbatim as `cta`.
- `Promise.all` for the passkey purge and the rate count.
- A real invite, reset and delete on staging, the next time a test inbox exists.

**Alignment:**
- **VISION:** hygiene serves no circle directly. It removes the debt and the expiring parts (ADR 0079 / 0080 §3)
  before the community and marketing steps build on the platform.
- **ARCHITECTURE:**
  - Permissions stay DB-first. `70_` narrows EXECUTE, the RLS matrix asserts the class, and the audit makes it fatal.
  - The schema lives in `supabase/schema/`, applied by hand per tier with no `db push`.
  - No PII in telemetry, because there is no telemetry until the 2027-04-01 review (ADR 0093). ARCHITECTURE §6b
    says so, and the quote link's allow-list rule now also covers its logs.
- **No drift found.**

The owner has the summary (the session of 2026-12-21).

**The credentials session (owner's action 2), done 2026-12-21**, the same day, item by item:
- Four credentials rotated, four kept on purpose, and the expiries read. All of it is in
  [ADR 0094](../decisions/0094-credentials-are-rotated-by-exposure-not-by-calendar.md), which amends ADR 0079 §3:
  rotate by exposure, not by calendar.
- **Tested:**
  - A dispatched video-guidelines refresh ran on the new OAuth token. Its PR
    ([#251](https://github.com/OrCoAI/lev-yam-main/pull/251)) started its own checks through the new PAT.
  - A re-run of the staging deploy passed its grant audit on the new scoped Supabase token, SQL and auth reads
    both.
  - The new CLI token answered on both tiers.
- **Also confirmed:**
  - The break-glass owner account (prod, created 2026-08-13) signs in. The box in `phase1-closeout.md`, "Second
    `users.manage` holder", was done on 2026-08-13 and only left unticked.
  - Usage is far inside the free tier.
- **Decided on the way:**
  - The refresh PR keeps the owner's merge and gains a three-line summary
    ([ADR 0064](../decisions/0064-video-is-made-with-remotion-in-the-repo-guidelines-are-the-leash-refreshed-weekly-by-pr.md),
    amended), built the same day (Tier A).
  - `ANTHROPIC_API_KEY` is kept, unused; its use needs the owner's yes, since it bills.
- The owner confirmed both old Supabase tokens revoked on 2026-12-21.
- **The three Meta questions (action 3), answered 2026-12-31** from Meta's developer docs, for step 4's Gate 1:
  - `ads_management` and `ads_read` are needed when the Page role was granted through Business Manager, with
    Facebook Login. Whether that holds for a system user token is not stated. The "Instagram Login" route lists no
    ads permission, so step 4 weighs it.
  - The app has to be live in effect: content made in development mode is seen only by people with a role on the app.
    The publishing pages do not say it themselves, so the first post is the test.
  - A system user token can be made to never expire, unless Meta requires this business to use 60-day tokens; the
    error at creation says so.
- **Arize (action 4), dropped 2026-12-31:** [ADR 0103](../decisions/0103-arize-tracing-of-claude-code-is-dropped-back-only-with-an-ai-feature.md).
- **The GA4 custom dimensions (action 5), registered 2026-12-31** by the owner with a one-off Admin API script, all
  event-scoped: `cta`, `lang`, `from`, `to`, `via`, `planner`, `path`, `group`, `option`, `selected`, `intent`,
  `service`, `question`, `target`, `pillar`, `action`. Reports can group by them from that day on, not before.
- **The report job, found broken on 2026-12-27, fixed 2026-12-31:** #266 and #268.
- **Step 1 closed 2026-12-31.**
- **The refresh summary shipped:** [#253](https://github.com/OrCoAI/lev-yam-main/pull/253), merged 2026-12-21. Its
  acceptance run rebuilt the rolling PR #251 with the block at the top, and #251 was merged the same day.

## Where this came from

The `session-start` of 2026-12-20, which picked step 1; the owner's answer: *"let's review everything and define a
plan to make the full item in one PR"*. Three read-only inventories that day (the Dynatrace footprint; the schema
functions and the passkey code; the harness files), and the owner's closed answers on the GA4 events, the parameter
name, Bluebox and the carve-outs.
