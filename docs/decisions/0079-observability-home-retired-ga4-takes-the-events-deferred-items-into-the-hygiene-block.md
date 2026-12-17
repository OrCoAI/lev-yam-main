# 0079 — The observability home is retired: the dead Dynatrace tag goes and the events worth keeping move to GA4; the other deferred items land in the hygiene step

- **Date:** 2026-12-10
- **Status:** accepted — decides every item on [ADR 0045](0045-observability-home-re-deferred-to-2027-01-review.md)'s
  re-check list (0045 is closed by this); supersedes the open half of [0038](0038-new-dedicated-dynatrace-environment.md)
  (no dedicated Dynatrace environment is stood up); amends the scope of [0006](0006-ga4-carries-whatsapp-click-tier-separation-console-side.md)
  (GA4 carries more than its two hand-written events once the hygiene step names them)
- **Decided by:** owner (early quarterly review, agenda item 3)
- **Source:** the review session, 2026-12-10; evidence in [plans/quarterly-review-2026-12-early.md](../plans/quarterly-review-2026-12-early.md)

## Context

ADR 0045 deferred the observability home twice and listed seven items this review had to decide; an
eighth — Arize tracing of the owner's Claude Code sessions — had been added by ADR 0074, which was
uncommitted on a local branch, so the review session did not see it until its completeness pass.
What the quarter showed: GA4, Search Console and Meta answered every marketing question the reports
asked; no question was named that GA4 could not answer. The Dynatrace RUM tag on levyam.com has
returned 404 since 2026-09-09. The homepage's other events — service interest, contact intent, FAQ
opens, language switch, and `/business/`'s planner events (ADR 0076) — go to **Dynatrace alone** by
the CLAUDE.md analytics rule, so with no environment they have landed nowhere since September. The
monthly obs-best-practices audits (#105, #162, #208) were config-only for the same reason.

## Decision

1. **The observability home is retired (items 1 and 6).** No dedicated Dynatrace environment. The
   dead RUM tag is removed from the site. The homepage and `/business/` events worth keeping move to
   GA4 — which ones is decided in the hygiene step, each one a deliberate addition (ADR 0006's
   rule stands: a new GA4 event is a decision, not a default); the rest are dropped. The parked
   H9 / H9.5 Dynatrace work is closed. **Bluebox tracing on the Edge Functions stays.** Reopen only
   when GA4 cannot answer a named question.
2. **`@simplewebauthn/server` (item 2):** bumped from `^10.0.0` to the current major in the hygiene
   step, with a passkey sign-up and login re-test on staging, then prod (Tier A).
3. **Credentials (items 3, 4, 5):** one credentials session inside the hygiene step — regenerate
   `CLAUDE_CODE_OAUTH_TOKEN`; rotate `GOOGLE_SA_KEY`, `META_ACCESS_TOKEN` and the Supabase CLI /
   `SUPABASE_ACCESS_TOKEN` (a prefix of the CLI token was printed in a session transcript on
   2026-12-10); delete the unused `ANTHROPIC_API_KEY`; confirm the break-glass account signs in;
   read the expiry of `VIDEO_GUIDELINES_PAT` (it lapses around 2027-01-04 if it was a 90-day token)
   and of the Meta token; read Supabase egress and storage against the free tier.
4. **Skill evals (item 7):** the first real run of every `.claude/skills/*/EVALS.md`, in the hygiene
   step; `verify` and `production-query` get their three cases.
5. **Arize AX tracing (item 8, ADR 0074):** keep or drop is decided in the same credentials session,
   after Arize's retention and data-processing terms are read — the condition ADR 0074 itself set.
   ADR 0074 is backed up on its branch (`adr-arize-ax-data-flow`) and is rebased before it merges: its
   item lives in the mandate's step 1, not on ADR 0045's list, which this ADR closes.

## Consequences

- The hygiene step (the mandate's step 1) is done in the first days of January at the latest (the PAT date).
- CLAUDE.md's analytics paragraph, `js/vendor-tags.js` and the monthly `obs-best-practices` skill
  change in the hygiene step's PRs (Tier A), not here; ARCHITECTURE §6b's "RUM already covers it" changes with them.
- The monthly audit loses its Dynatrace half; what it keeps is decided with the skill change.
