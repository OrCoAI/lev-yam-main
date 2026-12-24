# 0099 — A paid quote is closed by hand; a recorded payment can be corrected in one step

- **Date:** 2026-12-24
- **Status:** accepted — amends [0091](0091-a-signed-quote-is-paid-in-two-recorded-payments-and-every-quote-names-its-next-step.md)
  (when a paid quote leaves the work, and how a recorded payment is put right)
- **Decided by:** owner (his second check of the shared quote on staging)
- **Source:** [plans/quotes-shared-document.md](../plans/quotes-shared-document.md), "After stage 9", step 3

## Context

A paid quote left the to-do list by itself once one expense was recorded, so nobody said that the work on
it was finished. And a deposit recorded with a wrong amount could only be voided and recorded again.

## Decision

1. **Lev Yam closes a quote.** A fully paid quote stays under "פעיל" until it is closed; then it moves to
   "לקוחות מרוצים" and leaves the to-do list. It can be closed once the event took place and everything is
   paid. It needs `quotes.manage`.
2. **No expenses is a warning, not a block.** The screen asks once and closes. A quote of the old form cannot
   hold expenses, so it is not asked about them.
3. **A closed quote is locked:** its status, payments and expenses do not change, whoever writes. Notes and
   the archive stay open. It can be opened again at any time.
4. **A recorded payment is corrected in one step** (amount, day, method, reference). In the books it is still
   a reversal and a new entry, never an edit. The deposit is corrected before the balance is recorded; after
   that the balance is taken back first. A balance is still only what is left to pay.

## Consequences

- Paid quotes of the old form whose event has passed are closed once, by the schema file that adds the
  column, so they stay among the satisfied customers.
- A finance entry is still corrected in the finance module by its own rules; closing a quote does not lock
  the books.
