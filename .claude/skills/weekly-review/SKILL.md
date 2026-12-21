---
name: weekly-review
description: >
  Produce the weekly report — the solo product council: shipped vs the current roadmap block,
  Tier-C merges that auto-shipped, plan files without a close-out, the drift check (work
  off-roadmap), a link to the marketing report, an "Alerts & problems" line (none until the
  2027-04-01 review — ADR 0093) and a "Harness health" line (time-to-merge by tier, rework
  rate, Gate-2 queue depth). Runs headless
  from the weekly GitHub Action and on demand. Triggers: "weekly review", "weekly report",
  "what shipped this week", "drift check", "harness health".
metadata:
  version: '0.4.0'
---

# Weekly review

Answers "is the company on course?" — not "are the services healthy?": the platform has no
telemetry until the 2027-04-01 review (ADR 0093), and the report says so rather than guessing.

Output: one markdown report from [report-template.md](report-template.md), posted as the
GitHub issue `Weekly review YYYY-WW` by the workflow (or printed on demand). Every line
states its source; a source that is unavailable prints **n/a + why**, never a guess.

## Procedure

1. **Window**: the last 7 days ending today (`date -u +%F`). Week id `YYYY-WW` (ISO).
2. **Shipped vs planned**: `docs/ROADMAP.md` current block — items ticked this week (git log
   on the file) vs still open; PRs merged in the window from [queries.md](queries.md) §1,
   each with its declared tier (parsed from the PR body's `**Tier:**` line).
3. **Tier-C merges**: the subset that merged without a human checkpoint (ADR 0015; plus dependabot's
   auto-merged Actions bumps, ADR 0085) — listed
   explicitly; this is the weekly-eyes guarantee for autonomous merges.
4. **Open plans without close-out**: `docs/plans/*.md` linked from the roadmap's current
   block whose `## Close-out` section is missing or empty.
5. **Drift check**: PRs in the window that do not reference a roadmap block /
   step / module-log item (queries §2; dependabot's PRs are not drift). Report `N of M
   off-roadmap` and name them. Target: 0.
6. **Marketing**: one link to the `marketing-report` issues, which carry traffic, channels,
   content freshness and the outcome checks due (ADR 0073). The line stays when no issue exists yet.
7. **Alerts & problems**: the template's fixed line — nothing watches the platform until the
   2027-04-01 review (ADR 0093). The line stays, so its absence is never mistaken for health.
8. **Harness health** (ADR 0034): time-to-merge per tier (median), rework rate (PRs with more
   than one commit — the proxy for a second push — or a `changes_requested` review), Gate-2 queue depth (open PRs
   awaiting the owner). These numbers decide tier promotions and the deferred AI pre-review.
9. **Quarterly checklist reminder** (work order G6.4), first week of each quarter only:
   `@simplewebauthn/server` on Deno is not watched by dependabot — check its releases.
10. **Open decisions**: questions waiting on Gate 1 (open plans with blocking questions;
    open PRs marked hold).

## Rules
- Read-only against every external system. Never opens PRs, never edits plans.
- Numbers come from the files and commands in `queries.md`; never from memory of last week.
- One report, one issue; the monthly and quarterly skills consume these reports as evidence.
