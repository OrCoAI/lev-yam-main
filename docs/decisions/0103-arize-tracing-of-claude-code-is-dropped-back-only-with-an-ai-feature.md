# 0103 — Arize tracing of the owner's Claude Code sessions is dropped; it comes back only with an AI feature of our own

- **Date:** 2026-12-31
- **Status:** accepted — closes §5 of [0079](0079-observability-home-retired-ga4-takes-the-events-deferred-items-into-the-hygiene-block.md)
  and §5 of [0087](0087-mandate-finalized-everything-by-2027-02-28-dated-overlapping-calendar-tier-1-built.md). Number 0074
  belonged to the draft that recorded the tracing; it was never merged and never will be
- **Decided by:** owner ("yes, drop arize", 2026-12-31)
- **Source:** the session of 2026-12-31; Arize's terms, privacy policy, pricing page and data processing agreement,
  read that day

## Context

From 2026-11-04 the owner's Claude Code sessions in the main checkout were traced to the Arize AX cloud: prompts,
replies and subagent briefs crossed, other tool arguments and output did not. Keep or drop waited for its terms to be
read. What they say:

- Traces are kept 15 days on the free plan, 30 on the first paid one.
- The general terms let Arize use customer data to improve its product, and cap liability at 100 dollars where no fees
  are paid.
- The data processing agreement bars training on personal data and promises deletion within 30 days of a request and
  90 from backups. It speaks to the customer named on an order form, so whether it covers a free account is not clear.

Neither the site nor `/app` runs an AI model, so the only thing there was to trace was the work itself. The next step,
the business plan, is an interview full of private numbers.

## Decision

1. **Tracing is off** in the one checkout that had it (`ARIZE_TRACE_ENABLED=false`, local settings).
2. **ADR 0074's draft is not merged.** Its branch, `adr-arize-ax-data-flow`, can be deleted.
3. **It comes back only for an AI feature of our own,** such as an assistant that answers customers, for that feature
   alone, and with its own ADR.

## Consequences

- What already crossed stays at Arize until its retention ends or the owner deletes the account.
- The plugin and its key stay on the owner's machine, switched off, until the owner removes them.
- A setting in one checkout is not a lock: tracing starts again if it is switched back or added to another checkout.
