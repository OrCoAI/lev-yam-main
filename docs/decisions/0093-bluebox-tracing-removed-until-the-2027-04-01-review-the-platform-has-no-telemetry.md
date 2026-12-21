# 0093 — Bluebox tracing is removed until the 2027-04-01 review; the platform runs without telemetry until then

- **Date:** 2026-12-20
- **Status:** accepted; deferred — 2027-04-01 review (whether telemetry returns, and on which vendor) — amends [0079](0079-observability-home-retired-ga4-takes-the-events-deferred-items-into-the-hygiene-block.md)
  ("Bluebox tracing on the Edge Functions stays"), suspends [0013](0013-platform-telemetry-separate-envs-allow-list-additive.md)
  (its allow-list rule comes back with any telemetry) and [0030](0030-bluebox-env-write-access.md)
- **Decided by:** owner (2026-12-20, by closed questions, in the session that planned step 1)
- **Source:** [plans/hygiene-2026-12.md](../plans/hygiene-2026-12.md); the roadmap line "Bluebox, the only alert
  source left" (Phase 2b, step 1)

## Context

After ADR 0079 retired the Dynatrace home, Bluebox was the only thing watching the platform: the five Edge Functions
export OpenTelemetry traces and logs through `supabase/functions/_shared/otel.ts`. No weekly review has ever read it
(`weekly-review.yml` has no Bluebox session in CI and writes `n/a`); spans were confirmed in Bluebox once, on
2026-08-12 ([plans/bluebox-observability.md](../plans/bluebox-observability.md)), and not since. Bluebox's
environment is itself a Dynatrace tenant. Step 1 offered three ways forward: keep it and say plainly nothing in CI
reads it, give the report's snapshot job a Bluebox read, or remove it. Asked, the owner said: *"remove it completely
for now — we will come back to it in the next quarter"*, then chose "out entirely" over "switched off, code kept" and
"only out of the reports".

## Decision

1. **Bluebox leaves the platform entirely,** in step 1's PR: `_shared/otel.ts` and every `traced()` wrapper go from
   the five Edge Functions; the `OTEL_*` secrets are unset on staging and prod, one at a time, after the functions
   without them are deployed; the vendored `bluebox-*` and `production-query` skills and the `bluebox` entries of
   `.claude/settings.json` are removed; CLAUDE.md, ARCHITECTURE §6b, `supabase/README.md` and the weekly review stop
   describing it.
2. **Until 2027-04-01 the platform has no telemetry.** The weekly review's Alerts line says so plainly, citing this
   ADR, instead of printing `n/a`. GA4 stays the measure of the public site ([0092](0092-the-dynatrace-only-site-events-move-to-ga4-whatsapp-click-source-becomes-cta.md)).
3. **The monthly observability audit pauses with it:** the `obs-best-practices` skill has no subject left, so
   `monthly-triage.yml` drops its section and the skill is removed (Claude's reading of "completely", stated to the
   owner; restored from git if the April review brings an observability home back).
4. **The 2027-04-01 review decides** whether telemetry comes back, and on which vendor. The removed code stays in git
   history; coming back starts from the vendor's own instrumentation guide, not from a revert.

## Consequences

- A failing Edge Function is seen only by the person it fails for, and in Supabase's own function logs; the deploy
  smoke checks and the grant audit are the remaining automated eyes.
- `docs/MODULE-TEMPLATE.md`'s "instrumentation by default" names GA4 for public surfaces and nothing for the
  platform until April; H9 P5's production-context step and standing rule are moot with it.
- The April quarterly review's evidence pack lists this deferral under "deferred decisions due".
