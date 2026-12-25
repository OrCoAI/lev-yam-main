# 0100 — A signed quote changes only by an owner-approved update, kept beside the contract; waiving the deposit goes the same way; a line can carry its own discount

- **Date:** 2026-12-25
- **Status:** accepted — amends [0084](0084-quotes-agreed-by-version-contract-generated-in-the-database-link-signed-record-is-the-row.md)
  ("a change after signing is a new quote"), [0091](0091-a-signed-quote-is-paid-in-two-recorded-payments-and-every-quote-names-its-next-step.md)
  (two payments only), [0095](0095-the-rest-of-the-shared-quote-ships-as-one-pr-one-owner-check-at-the-end.md) (old quotes read-only) and [0099](0099-a-paid-quote-is-closed-by-hand-and-a-recorded-payment-can-be-corrected.md)
  (a closed quote's money stands still until it is opened again)
- **Decided by:** owner (1–7, closed questions; 8, at the plan's approval; 2026-12-25)
- **Source:** [plans/quotes-final-price.md](../plans/quotes-final-price.md)

## Context

The number of participants, and with it the price, is often known only at the end of an event. A signed quote is
locked and a closed one more so, so the only way to record the real price was a new quote. A deposit could be
dropped only by setting it to 0% before signing, by anyone who edits quotes. And the one discount was on the whole quote.

## Decision

1. **A signed quote can be updated,** from its signing on, paid and closed ones included: the number of
   participants and the final price.
2. **The price is worked out from the lines.** Lines whose quantity equals the previous number of participants
   follow the new one; quantities and prices can be put right by hand before the request is sent.
3. **Whoever edits quotes asks; the owner approves.** A request carries its reason and changes nothing until it is
   approved. The owner's own request is approved as it is made.
4. **After signing, the request says how the customer agreed** (one line, required). The signed contract is never
   touched: the update is kept beside it, dated, as an addendum.
5. **What the new price leaves is recorded as an additional charge or a refund,** in the finance books.
6. **Waiving the deposit is such a request too,** before signing or after it, as long as no deposit was recorded. The
   whole amount is then one payment at the end.
7. **A line can carry its own discount, in percent or in shekels.** The whole-quote discount stays and is taken after
   the lines' discounts. A line discount needs no approval.
8. **Quotes of the old form are updated the same way.** Their participants and price only; the rest stays read-only. What such a
   quote was marked paid by hand counts as received, without an entry in the books.

## Consequences

- A new permission, `quotes.approve_changes`, for the owner role only.
- A deposit of 0% can no longer simply be typed; lowering it to another percent stays free.
- That new quotes start with no deposit is set by the owner role only, or it would be a way around the approval.
- A request is approved only while the quote is what the request was worked out from; otherwise it is asked again.
- An approved update is a record: a quote that has one is archived, not deleted. Whoever asked can take a waiting
  request back; anybody else's is the owner's to decide.
- What an update without a new signature is worth is a legal question; it joins what the lawyer sees before
  customer links are switched on in production.
