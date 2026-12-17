# 0082 — The quotes revamp ("the shared quote") runs as a parallel track beside the Dec 2026 – Feb 2027 mandate

- **Date:** 2026-12-10
- **Status:** accepted — amends [0081](0081-dec-2026-feb-2027-mandate-hands-off-the-loop-community-tiers-first.md)
  (a lane is added beside its ranked list; the ranks do not change); an exception to the
  queue-jumper rule of [0021](0021-operating-cadence-quarterly-gate.md), taken by the owner
- **Decided by:** owner (kickoff alignment, quotes revamp)
- **Source:** the kickoff session, 2026-12-10; [plans/quotes-shared-document.md](../plans/quotes-shared-document.md)

## Context

The owner opened a full revamp of the quotes module: the quote as a working document shared with
the customer. It was in no roadmap block. `feature-spec` step 1 and the queue-jumper rule say an
initiative outside the current block waits — it is added or flagged on the roadmap first, never
specced around. The kickoff raised that as a conflict and offered three ways through: spec now and
let the quarterly review place it, add it to the mandate, or park it as an idea.

The owner's answer: *"We will do it in parallel. Roadmap for marketing is also getting a revamp."*
That revamp became the early quarterly review of the same day. Its mandate (ADR 0081) ranks nine
blocks to 2027-02-28, says "nothing jumps ahead", and does not list the quotes work.

## Decision

1. **The shared quote runs as a parallel track.** It has its own `## ` section in
   `docs/ROADMAP.md`, marked *parallel track*, as the roadmap's **Blocks** rule defines one.
2. **The mandate's ranks stand.** The ranked steps of ADR 0081 keep their order; this work is beside
   the list, not inside it, and takes no rank.
3. **It is one initiative** through `feature-spec`, Tier A, with its own Outcome metric and check
   date, built one PR at a time.
4. **It checks in with step 2 (the community-tiers design) before its first customer-link PR.** The community-tiers design
   plans a customer-facing link of its own and decides how people sign in; the shared quote's link
   is re-checked against that design's ADR before it is built.

## Consequences

- Eleven build PRs after the kickoff documents, each needing the owner's localhost check and
  staging sign-off, run beside a mandate that is full to 2027-02-28. The cost is the owner's
  time, and it was stated at kickoff.
- The first schema PR waits for the hygiene step's first task, the staging database password
  reset. The kickoff documents and the customer-page mock do not.
- The deferred Phase 2 line "confirmed quote events surface in the same calendar" stays deferred.
  This work fixes the projection gap under it and builds no venue-wide calendar.
- The weekly review's drift check reads this work as on the roadmap, not as drift.
