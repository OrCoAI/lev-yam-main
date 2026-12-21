# Evidence pack — what the agent assembles

Window: the quarter (or since the last review). Every item names its source file/command.

1. **Delivery**: roadmap items ticked this quarter (git log on `docs/ROADMAP.md`); every
   `## Close-out` written this quarter with its alignment verdict; every `## Outcome check`
   verdict (validated / not / missing — missing ones are a finding).
2. **Weekly trends**: from the quarter's `Weekly review` issues — drift incidents per week,
   Tier-C volume, rework rate and time-to-merge by tier (Harness health), Gate-2 queue depth over
   time.
3. **Monthly digests**: the quarter's `Monthly roadmap review` issues — ranked opportunities
   that recurred, bets validated/contradicted, parking-lot graduations.
4. **Analytics trajectory**: the `Marketing report` issues across the quarter, and before 2026-W46
   the weekly-review issues' Analytics headlines
   (WhatsApp CTA by page, sessions, GSC clicks/impressions/queries) plus the current
   `.reports/analytics.json` (ADR 0047), `/stories/` performance, survey signal.
   Which analytics the site carries is the newest analytics ADR's to say
   (since [ADR 0079](../../../docs/decisions/0079-observability-home-retired-ga4-takes-the-events-deferred-items-into-the-hygiene-block.md) / 0092: GA4 and the Meta Pixel).
5. **Observability**: observability's state is read from its newest ADR's **Status** line (a deferral to this review lands in item 8's grep) — removed or deferred is a decision due, not missing evidence
   (the latest: [ADR 0093](../../../docs/decisions/0093-bluebox-tracing-removed-until-the-2027-04-01-review-the-platform-has-no-telemetry.md)).
6. **Ideas deferred upward**: `docs/ideas.md` lines the monthly reviews tagged "strategic".
7. **Open conflicts**: anything raised under the conflict rule and still unresolved.
8. **Deferred decisions due**: every ADR in `docs/decisions/` whose **Status** line contains
   `deferred — <this review>`
   (`grep -l '^- \*\*Status:\*\*.*deferred — ' docs/decisions/*.md` — the **Status** line only,
   so prose elsewhere in an ADR is not a false positive).
   For each: what was deferred, why, what has changed since, and what it is still blocking.
   These are agenda item 3 and each one must leave the session with a verdict.

Format: one markdown document, sections in this order, each ≤ one screen, links to sources.
The agenda checklist (vision audit → architecture audit → deferred decisions → brainstorm → converge)
follows it.
