# 0090 — The quotes track builds now, beside the mandate, not from March

- **Date:** 2026-12-17
- **Status:** accepted — amends [0087](0087-mandate-finalized-everything-by-2027-02-28-dated-overlapping-calendar-tier-1-built.md)
  (decision 1's "the quotes track waits for March apart from its kickoff documents") and
  [0082](0082-quotes-shared-quote-runs-as-a-parallel-track-beside-the-dec-feb-mandate.md) (the lane starts
  building now); 0087's deadline and its "mandate first" rank stand
- **Decided by:** owner (the mock review session, 2026-12-17)
- **Source:** the session that reviewed the two design mocks of the shared quote;
  [plans/quotes-shared-document.md](../plans/quotes-shared-document.md)

## Context

ADR 0087 finalized the mandate on 2026-12-10 and put the quotes track behind it: the kickoff documents
could land, and the eleven build PRs waited for March. On 2026-12-17 the owner reviewed both design mocks
of the shared quote (the customer's side and Lev Yam's side), approved them — *"this is looking good! let's
go ahead to make it work in real life"* — and asked for the build to start.

That contradicts 0087's decision 1, so it was raised as a conflict before any code, with three ways
through: documents now and the build in March (what 0087 says); documents and the customer page now, the
rest in March; or the whole build now, beside the mandate.

## Decision

1. **The build starts now.** The owner's answer: *"Build everything now."* PRs 1–11 of the plan run beside
   the mandate from 2026-12-17, one PR at a time, each through the full gate and staging.
2. **The mandate's deadline does not move.** Everything in the mandate still finishes by 2027-02-28. The
   quotes track takes no date from it and gives none to it.
3. **"Mandate first" stands for a shared week.** When a mandate step and a quotes PR need the owner in the
   same week, the mandate step goes first (0087, decision 1, first sentence). *This is Claude's reading of
   the answer, not the owner's words: the question offered "in parallel with the mandate", and nothing
   said the rank changes.*
4. **The prerequisites stand.** PR 2 still waits for the staging database password reset; PR 6 is still
   re-checked against the community-tiers design; PR 9 still waits for the lawyer's word before production.

## Consequences

- About eleven rounds of the owner's localhost check and staging sign-off fall inside a window that is
  already full. The cost was stated in the question and accepted.
- Step 7 of the mandate no longer decides "where the quotes track runs from March"; it reads the track's
  state on that day.
- The weekly review's drift check reads quotes build PRs as on the roadmap from this date.
- If the two lanes collide in a week, the quotes PR is the one that waits, and the roadmap says so.
