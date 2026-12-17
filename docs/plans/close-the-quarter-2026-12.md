# Step 0 — close the quarter: the run sheet (by 2026-12-16)

Step 0 of the Dec 2026 – Feb 2027 mandate ([ROADMAP.md](../ROADMAP.md), Phase 2b;
[ADR 0087](../decisions/0087-mandate-finalized-everything-by-2027-02-28-dated-overlapping-calendar-tier-1-built.md)).
It is not an initiative: no kickoff, no outcome metric. This file is what a session needs to start any of its tasks
without the conversation that found them. Each task is ticked in the roadmap when done; this file is not a second
tracker.

**Done when:** every box under step 0 in the roadmap is ticked, item 1 is ticked in the closed Q4 block, and the
Sunday report of 2026-12-20 flags nothing the owner paused.

## The owner's actions (no session needed)

| # | Action | Where | Needed by |
|---|---|---|---|
| 1 | ~~Read the error of the failed auto-merge run~~ — not needed: the cause was found 2026-12-13 (task B) | — | — |
| 2 | ~~Turn on Dependabot alerts~~ — done 2026-12-17 (through the API, the owner's instruction) | GitHub → the repo → Settings → Advanced Security → Dependabot alerts → Enable | 12-16 |
| 3 | ~~File the Google Business Profile API access request~~ — moved to step 5 on 2026-12-17 ([ADR 0089](../decisions/0089-roadmap-board-is-a-read-only-parallel-track-step-0-last-lines-move-out.md)): a dedicated Google account added to the profile as Manager, a Cloud project, the request from that account | the owner's setup, item 3, under "Delivery" in [marketing-weekly-report.md](marketing-weekly-report.md) | 12-16 (step 5 needs the approval on 2027-01-24, and Google's wait is unknown) |
| 4 | ~~Have the quotes session rebase PR #222 onto `main`~~ — moved to the quotes parallel track on 2026-12-17 ([ADR 0089](../decisions/0089-roadmap-board-is-a-read-only-parallel-track-step-0-last-lines-move-out.md)) | that session | 12-16 |
| 5 | ~~Localhost confirmation and staging sign-off for tasks A, B and C (Tier A)~~ — done 2026-12-17: A and C deployed to staging and merged after it; B has no staging surface (close-out below) | each session gives the commands | as each task reaches its gate |

For PR #222's rebase: its base branch `q1-2027-early-review` is already merged; its text says "blocks 0–8" and "block
2" where `main` says steps 0–9 and step 2; ADRs 0085–0087 are on `main` beside its 0082–0084, so both sets of index
lines stay; the later phases are gone ([ADR 0086](../decisions/0086-roadmap-later-phases-removed-what-follows-the-mandate-is-written-at-step-7.md)),
so its "Phase 4" and "Phase 5" references point at removed text; and its schema files start at `62_`, the number the
auto-publishing draft also takes — one of the two moves.

## The tasks, in a suggested order

One session per task. A, B and C touch the platform or a workflow, so each runs the full gate; D runs it for its
scripts; E and F are docs-only.

### A. Prices out of the public repo — Tier A (the quotes module)

- **What:** `app-src/src/modules/quotes/defaults.ts`, lines 10–13: the four default lines of `DEFAULT_CONTENT` carry a
  `price` (a full-day venue rental, catering per person, a facilitated team day, AV equipment). The owner, 2026-12-10:
  "Remove this week."
- **Change:** the four `price` values become empty; quantities, descriptions, the schedule and the clauses stay.
  `DEFAULT_CONTENT` is read by `api.ts`, `QuotePage.tsx` and `src/dev/fixtures.ts` — check that an empty price renders
  and totals as zero, and that a new quote saves.
- **Also in this pass:** `app-src/src/dev/fixtures.ts` (the dev preview's made-up data, about 40 number fields). A
  made-up number stays only if it is plainly not the venue's; anything that mirrors a real price goes.
- **Not solved by this:** git history keeps the old values. The repo is public, so they have been readable since
  2026-07-08; rewriting history is not proposed.
- **The owner sees:** a new quote opens with no prefilled prices, until the quotes track moves the defaults into the
  database (its PR 3 and PR 5).
- **Done when:** merged through staging, and `grep -nE "price: '[0-9]" app-src/src/modules/quotes/defaults.ts` prints
  nothing. Logged in [modules/quotes.md](../modules/quotes.md), "Open bugs".

### B. Dependabot auto-merge, fixed — Tier A (a workflow)

- **What:** `.github/workflows/dependabot-auto-merge.yml` ends `startup_failure` on every run since 2026-12-03 — 17
  runs, human PRs included, where it used to end `skipped`. So it dies before its `if:` is read.
- **Ruled out:** the file (unchanged since 2026-10-06, commit `b5dfef6`; the last good run was 2026-11-26 and nothing
  reached `main` in between); the repo's Actions policy (`allowed_actions: all`, SHA pinning not required); the pinned
  `dependabot/fetch-metadata` commit (it resolves, v3.1.0). `gh run view` returns no jobs and no annotations.
- **Cause (found 2026-12-13):** GitHub blocks `pull_request_target` by default in public repos from 2026-12-02; the
  fix moves the workflow to `pull_request` (ADR 0039's amendment).
- **Mind:** `pull_request` runs the file from the PR's head, so the fix PR's own run proves the `skipped` half; the
  `success` half needs the next dependabot npm minor/patch PR. The fix PR also starts `main`'s old
  `pull_request_target` copy, which still ends `startup_failure` — expected until the merge. The file's header says
  why it has no checkout — keep it.
- **Done when:** a run on a human PR ends `skipped` again and a run on a dependabot npm minor/patch PR ends `success`
  with auto-merge queued. ADR 0085's change to this same file waits for this (step 1).

### C. The lint warnings paid down — Tier A (finance, pos, quotes, users, `lib/`)

- **What:** with #218's seven dependency updates applied, `npm run lint` finds **30** warnings against the cap of
  **24** (`oxlint --max-warnings=24`; the ratchet stands, ADR 0080). #218 is closed until this lands.
- **The 30, by kind** (CI run 48453658733 on #218's branch):
  - 15 × "Calling setState synchronously within an effect" — `ChecklistModal.tsx:32`, `UsersAdmin.tsx:200, 707, 916`,
    `finance/categories.ts:89`, `lib/useMediaQuery.ts:14`, `finance/reconciliation.ts:115`, `ExpectedTab.tsx:122`,
    `TransfersTab.tsx:54`, `EntriesTab.tsx:58, 105`, `ReportTab.tsx:95`, `pos/ReportView.tsx:117, 128, 133`
  - 6 × "Cannot access refs during render" — `finance/provenance.ts:47` (twice), `pos/usePosData.ts:40, 42, 44`,
    `quotes/QuotePage.tsx:704`
  - 6 × effect dependency arrays — `quotes/ContractPage.tsx:126, 171`, `quotes/QuotePage.tsx:250, 277, 281, 305`
  - 2 × "Empty fallbacks in spreads are unnecessary" — `dev/mock-net.ts:197`, `quotes/QuotePage.tsx:207`
  - 1 × "spread creates a new array unnecessarily" — `pos/usePosData.ts:112`
- **How:** on a branch, apply the bump first (cherry-pick #218's commit, then `npm ci`) so the 30 show locally — a
  checkout's installed oxlint can be older than `package.json` asks for (1.85.0 was found installed against
  `^1.94.0`). At least six must go;
  the three mechanical ones and the six ref reads are the cheapest. Behaviour does not change, so the gate's `/verify`
  walks the screens of every module touched.
- **Then:** #218 is recreated — reopen it and comment `@dependabot recreate`, or wait for the weekly batch (about
  12-17). With task B done it merges by itself; otherwise by hand.
- **Done when:** the bump's lint is at or under 24 and #218's successor is merged. The cap may be lowered to the new
  count in the same PR (the ratchet only goes down).

### D. The pause, made complete — Tier B (scripts and content records; Tier A if the report template changes)

- **What the owner paused:** the weekly pack, until auto-publishing is live (ADR 0081). The Sunday report should stop
  flagging it.
- **A `retired:` state** for a record in `content/posts/` — the model in `content/README.md`, the freshness count in
  `scripts/content-freshness.mjs`, the rule in `scripts/check-content.mjs`, and one line in ADR 0069. Then the **15**
  unposted records get it (17 records; 2 carry `posted: 2026-11-04`).
- **The four flags and where each lives:**
  1. the cadence target — `content/channels.json` line 3 (`cadence`), read at `content-freshness.mjs:49–55, 121`;
  2. per-channel overdue — `freshness.pack_days: 7` on four channels (`channels.json:23, 35, 47, 58`), computed at
     `content-freshness.mjs:72–82` whatever the cadence says: the report prints "overdue: ig, fb, gbp, wa";
  3. stale idea cards — `CARD_STALE_DAYS = 56` (`content-freshness.mjs:23, 127`): 11 cards in `content/backlog.md`
     cross on 12-17 and five more on 12-22;
  4. "drafted, never marked posted: 17" — `content-freshness.mjs:123` prints `posts.length`, every record, where the
     unposted count is 15 (and 0 once they are retired).
- **A pause, not a deletion:** one switch that the report reads (for example a `paused_until` beside `cadence`) is
  better than removing the targets, since step 4 turns the pack back on. The report then says "paused by the owner
  until auto-publishing" where it printed the flags.
- **Left to step 3, on purpose:** the stories' 90-day fact re-check, which the report shows on four pairs from
  2026-12-24 and on the fifth from 2027-01-04.
- **Done when:** `node scripts/content-freshness.mjs` and `node scripts/check-content.mjs` are clean, and the Sunday
  report after the merge carries none of the four flags. Merged before Sunday 2026-12-13 17:30 UTC, the report of that
  day already shows it; otherwise the next one.

### E. Item 1's close-out — Tier C (docs only)

- **What:** a `## Close-out` in [content-media-foundation.md](content-media-foundation.md), in the order CLAUDE.md
  asks: what shipped (PRs #133–#161 and the packs), schema and permission changes (none in the database), what was
  decided on the way (ADRs 0068–0072), what was left out, and the alignment against VISION and ARCHITECTURE. Its
  `## Outcome check` is already written (2026-12-10, **did not**: 0 of 4 weeks with a pack on every channel).
- **Carry into "left out", with their homes:** the Futura licence, the pre-drafting routine and the channel-spec
  refresh job (step 7's session); "where every CTA goes" (step 5's kickoff); the big-media trigger (now in the
  roadmap's parked list); the paid track (step 9's kickoff).
- **Done when:** the owner has seen the summary and verdict, and item 1 is ticked in the closed Q4 block.

### F. 1a's outcome check — due 2026-12-16 — Tier C for the verdict

- **The plan:** [site-redesign-business-first.md](site-redesign-business-first.md), "Outcome metric". Targets: (1) at
  least 5 `whatsapp_click` a week with `page_slug = business`; (2) at least 15% of homepage sessions go on to
  `/business/`; the guard: site-wide `whatsapp_click` not below its 4-week average on the ship date.
- **What the reports show so far:** `/business/` had 16 sessions and 0 clicks (report #206), then 5 sessions and 1
  click (#214); the site-wide count fell in W49 (#214). The report of Sunday 2026-12-13 adds the third week.
- **The missing read:** measure (2). `scripts/analytics-snapshot.mjs` (lines 205–206) asks GA4 for landing pages only.
  Two ways to get it: the owner reads it once in GA4 (Explore → a free-form table of sessions by *Page path* and *Page
  referrer*, filtered to `/business/`), or a `pagePath` × `pageReferrer` report is added to the snapshot (a script
  change: full gate) and `marketing-report.yml` is run once by hand.
- **Mind:** GA4's `whatsapp_click` sends a parameter named `source`, which very likely distorts the traffic sources
  until step 1 renames it. Measures (1) and (2) do not use the source, so the check can be read now.
- **The verdict also says:** what follows it for the page that carries the positioning (no step brings it traffic
  before step 9), and what becomes of the old `lev-yam-b2b` repo, which the plan keeps "intact and not archived, until
  the outcome check".
- **Done when:** `## Outcome check` holds the three values, one of **worked / did not / cannot tell**, and what it
  changes.

## One thing to watch, not to do

Sunday 2026-12-13 is the first run of the weekly review and the marketing report on `claude-code-action` 1.0.296
(#217, merged two days ahead of ADR 0085's seven). No manual test run has been made since the bump. The scheduler is
running hours late, so look on Monday morning: two issues, `Weekly review 2026-W50` and `Marketing report 2026-W50`.
A missing one is read in the Actions tab first, and in the existing issue's comments.

## Close-out

**2026-12-17** — closed one day after its window (2026-12-10 → 12-16). Step 0 is not an initiative, so it has no
Outcome metric and no outcome check.

**Done when, read on the day:**
- **Every box under step 0 is ticked** — yes, once its last two lines moved out
  ([ADR 0089](../decisions/0089-roadmap-board-is-a-read-only-parallel-track-step-0-last-lines-move-out.md)).
- **Item 1 is ticked in the closed Q4 block** — yes (#238).
- **The Sunday report of 2026-12-20 flags nothing the owner paused** — not readable before 12-20. The owner ticked
  the step on 2026-12-17 and moved this check to step 1 as a line to watch (ADR 0089).

**What shipped:**
- **The review's own PRs** — the early quarterly review's docs (#221) and the video guidelines W45–W50 (#220), both
  2026-12-10.
- **Work that lived only on the owner's machine is on GitHub** (2026-12-10): `social-publishing-draft`,
  `adr-arize-ax-data-flow` and `video-group-visit`.
- **A, prices out of the public repo** (#236, 2026-12-17) — the quotes defaults, the contract's fee defaults and the
  dev fixtures. It went through staging.
- **B, Dependabot auto-merge fixed** (#227, 2026-12-13) — the workflow now runs on `pull_request`. Both halves are
  proven: a human PR's run ends `skipped`, and the dependabot npm PR #233 ended `success` with auto-merge queued,
  then merged by itself on 2026-12-17.
- **C, the lint warnings paid down** (#237, 2026-12-17) — from 30 to 22 with the bump applied, and the cap lowered to
  22. It went through staging. #218's successor (#233) is merged.
- **D, the pause made complete** (#235, 2026-12-17) — one `paused` block and the `retired:` state.
- **E, item 1's close-out** (#238, 2026-12-17) — outcome **did not**.
- **F, 1a's outcome check** (#238, 2026-12-17) — **did not**. `lev-yam-b2b` is archived.
- **The owner's actions** — action 2 done: Dependabot security alerts were turned on 2026-12-17. Action 5 done: A and
  C deployed to staging (the `deploy-staging.yml` run of 2026-12-17 11:16 UTC) and merged after it. Neither PR
  records the sign-off in writing.
- **The thing to watch** — the first runs on `claude-code-action` 1.0.296 produced both issues, `Weekly review
  2026-W50` (#228) and `Marketing report 2026-W50` (#229), on 2026-12-14. Nothing to fix.
- **The ticks and the moves** — #239 and #240.

**Schema and permission changes:** none. No PR of this step touched `supabase/`, and nothing was applied to staging
or prod by hand.

**Decided on the way:**
- [ADR 0039](../decisions/0039-dependabot-auto-merge-scope.md) amended (#227) — the workflow runs on `pull_request`.
- [ADR 0069](../decisions/0069-every-published-piece-is-built-from-ids-and-recorded-content-records-additive-never-load-bearing.md)
  amended (2026-12-17) — the `retired:` state.
- [ADR 0080](../decisions/0080-early-review-architecture-invariants-hold-one-rolling-refresh-pr-hygiene-block.md)'s
  ratchet — lowered to 22. That needs no new ADR, because the cap only goes down.
- [ADR 0088](../decisions/0088-pos-menu-prices-are-exempt-from-the-no-prices-rule.md) — the POS menu prices are exempt
  from the no-prices rule.
- [ADR 0089](../decisions/0089-roadmap-board-is-a-read-only-parallel-track-step-0-last-lines-move-out.md) — the two last lines move out, the roadmap board runs as a parallel track, and the
  2026-12-20 report check moves to step 1.

**Left out, and where each one went:**
- **The Google Business Profile API access request** → step 5, which needs the approval on 2027-01-24.
- **#222's rebase and merge** → the quotes parallel track, in its own session.
- **The POS exemption in CLAUDE.md's wording** → step 1 (Tier A, the leash).
- **The 2026-12-20 report check** → step 1, as a line to watch.
- **The stories' 90-day fact re-check** → step 3, left there on purpose by task D.
- **The old prices in git history** → not rewritten (task A).

**Alignment:**
- **VISION** — housekeeping with no new surface. It serves the operating system the vision leans on: a clean board,
  so the owner's time goes to the mandate's steps. Taking the prices out keeps the offer "inquiry by WhatsApp only".
  No drift.
- **ARCHITECTURE** — the invariants hold:
  - permissions and schema are untouched;
  - `docs/ROADMAP.md` stays the one tracker (the board reads it and never writes it, ADR 0089);
  - the lint ratchet only went down.
  The repo's no-prices rule (CLAUDE.md) is narrowed by ADR 0088, which is recorded, and its wording is due in step 1.
  No conflict to raise.

## Where this came from

The block review of 2026-12-10 — two independent readers over the repo's files and over the GitHub issues, reports
and workflow runs — recorded in [quarterly-review-2026-12-early.md](quarterly-review-2026-12-early.md), "The block
review", and decided in ADR 0087.
