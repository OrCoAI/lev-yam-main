# Weekly review YYYY-Www
<!-- The title line is matched EXACTLY against existing issues to decide comment-vs-create,
     so it carries the ISO week and nothing else — no date range, no suffix. The window goes
     on the line below. Issue #77 duplicated #74 because this heading used to carry it. -->

*Window: YYYY-MM-DD → YYYY-MM-DD.*

**On course?** one sentence.

## Shipped vs planned — block: <roadmap block>
| PR | Tier | Merged | Roadmap item |
|---|---|---|---|

Ticked this week: … · Still open in the block: …

## Tier-C merges (no human checkpoint)
- #… — title — what path class made it C

## Open plans without close-out
- `docs/plans/….md` — since …

## Drift check
N of M off-roadmap: … (target 0)

## Marketing
Traffic, channels, content freshness and outcome checks due: [the Marketing report issues](https://github.com/OrCoAI/lev-yam-main/issues?q=label%3Amarketing-report) (ADR 0073)

## Alerts & problems
None watched: the platform has no telemetry until the 2027-04-01 review (ADR 0093). A failing
Edge Function shows only in Supabase's own function logs.

## Harness health
| Tier | PRs merged | Median time-to-merge | Rework rate |
|---|---|---|---|
Gate-2 queue: N open PRs awaiting the owner (oldest: …)

<!-- First week of a quarter only (SKILL.md step 9): -->
Quarterly check: `@simplewebauthn/server` (Deno, not watched by dependabot) — latest release …, the pin …

## Open decisions (Gate 1)
- …

*Sources: .reports/github/ (the dump step), git log, docs/ROADMAP.md, docs/plans/.*
