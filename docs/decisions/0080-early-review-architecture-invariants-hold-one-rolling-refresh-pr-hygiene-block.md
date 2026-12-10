# 0080 — The early review's architecture audit: the invariants hold; the video refresh keeps one rolling PR; the lint ratchet stands; the debt is paid in one hygiene step

- **Date:** 2026-12-10
- **Status:** accepted — architecture-audit outcome of the early quarterly review (agenda item 2);
  amends [0064](0064-video-is-made-with-remotion-in-the-repo-guidelines-are-the-leash-refreshed-weekly-by-pr.md)
  (the refresh's PR shape); confirms [0037](0037-oxlint-while-typescript-7-blocks-eslint.md)
- **Decided by:** owner (early quarterly review, agenda item 2)
- **Source:** the review session, 2026-12-10; the evidence in [plans/quarterly-review-2026-12-early.md](../plans/quarterly-review-2026-12-early.md)

## Context

The audit walked ARCHITECTURE §7 and the standing items over 2026-09-22 → 2026-12-10. All eight
invariants hold: no new tables; schema files 58–60 are covered by about 45 new `rls_matrix.sql`
assertions; the prod grant audit read **0 drift** on 2026-12-10; a grep of the quarter's ~34k added
lines found no private phone, email, secret-shaped string or Drive link; `disable_signup` is true on
prod and staging (read live, 2026-12-10).

The findings were about process. The owner-review queue grew from 0 to 9 open PRs, mostly bot PRs:
six weekly video-guidelines refreshes (#167–#215) waited up to 34 days and were folded into #220.
The oxlint cap broke on a tool update for the second time (#111, then #218: 30 warnings vs 24).
Debt grew and almost nothing was paid: 0 of 3 roadmap engineering follow-ups, 18 functions
executable by PUBLIC in the files (15 trigger functions, 3 read-only helpers — no private data
reachable), skill evals never run, the users-on-staging bug fixed in code but never verified on staging. The staging grant audit could
not run: the management API's SQL path fails to log in to staging's database (`28P01`).

## Decision

1. **The video-guidelines refresh keeps one rolling PR.** Each run updates the open refresh PR's
   branch instead of opening a new PR; only one is ever waiting. (A Tier-A workflow change.)
2. **The lint ratchet stands.** A linter bump that raises the count is fixed by paying the warnings
   down, not by re-baselining the cap; #218 is fixed that way (about 10 sites in POS and finance).
3. **One bounded hygiene step** (the mandate's step 1) pays the debt, first after the quarter's close,
   before any new initiative: the staging database password reset (its step zero), the 18 `revoke … from public`
   lines with RLS-matrix assertions (staging first, then prod), the passkey library bump, the
   credentials session and Dynatrace's removal ([ADR 0079](0079-observability-home-retired-ga4-takes-the-events-deferred-items-into-the-hygiene-block.md)),
   the three overdue follow-ups (instruction-file hygiene, `deno check` + the passkey `login/options`
   rate limit in CI, the observability docs carve-outs), the skill evals and the rolling refresh PR.
   Three ARCHITECTURE corrections shipped with this review (five traced functions; `build` + `tier`
   required; the Dynatrace line); §6b's "RUM already covers it" changes when the tag is removed. The revokes were first proposed as the roadmap's first item; once
   their risk was clear (no private data reachable; the revoke itself must be tested so it does not
   break the public pages) the owner placed them here.
4. **The three `.claude/settings.json` changes of the quarter are approved** as they stand:
   `supabase db push` denied (6bcc3b6); `scripts/media.sh` and `scripts/story-images.sh` allowed
   (05f22eb); `gh run download` allowed (804fc67).

## Consequences

- GitHub-Actions dependabot bumps get their own rule in [ADR 0082](0082-github-actions-bumps-auto-merge-after-seven-days-majors-wait.md).
- Capacity at 5× is not urgent; Supabase egress (initiative photos served from Storage) is what
  breaks first, and the credentials session reads the usage page.
- The context-graph trigger of [ADR 0034](0034-harness-engineering-alignment.md) (more than
  ~40 ADRs) is met; it goes to the next monthly batch, not this mandate. The AI pre-review trigger is
  not met: the queue was bot PRs, not decision latency.
