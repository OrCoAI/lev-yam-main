# 0096 — The contract follows the quote on guests and cancellation; empty fees only warn; Lev Yam's approval needs the contracts permission

- **Date:** 2026-12-23
- **Status:** accepted — amends [0084](0084-quotes-agreed-by-version-contract-generated-in-the-database-link-signed-record-is-the-row.md)
  (how the contract is generated)
- **Decided by:** owner (1–3, asked one by one in the whole-branch review of the shared quote); 4 follows from
  the permission model and was found by the same review
- **Source:** [plans/quotes-shared-document.md](../plans/quotes-shared-document.md), "After stage 9", step 1

## Context

The customer signs one document: the contract, with the quote attached as its appendix. The review of the whole
branch read the two side by side and found that they could contradict each other:

- the contract's guest limit was the template's number, whatever number of guests the quote was for;
- the contract's cancellation clause set its own notice period and fee, and the quote has a cancellation policy of
  its own;
- two clauses charge a fee "as set in the key facts" (special cleaning, late exit), and nothing said so when the
  template held no amount for them.

It also found that approving as Lev Yam, which completes an agreement and creates the contract, needed only the
permission to edit quotes.

## Decision

1. **The guest limit follows the quote.** The template's number (30) is the default; when the quote is for more
   guests, the contract's limit is the quote's number. It is never lowered.
2. **The quote's cancellation rules win.** The contract's clause refers to the cancellation policy of the attached
   quote (נספח א׳) in place of terms of its own.
3. **Empty fee amounts only warn.** The share tab says which fees have no amount, and whether Lev Yam's signature
   is missing, before Lev Yam approves; so does a quote with no cancellation policy, which the contract now points
   at. Nothing is blocked.
4. **Lev Yam's own approval needs `quotes.contracts` as well as `quotes.manage`.** Recording that the customer
   approved by phone still needs `quotes.manage` alone.

## Consequences

- A template saved with the old cancellation sentence, word for word, is updated when `64` is applied. A clause the
  owner has edited is left as it is and has to be changed by hand.
- The lawyer approved the earlier wording. **The new cancellation sentence is worth showing them before the link is
  switched on in production.**
- A contract can still be signed with a fee that has no amount. That is the owner's choice, made with the warning in
  view.
- A role that edits quotes without the contracts permission can publish, share and talk, and leaves the approval to
  someone who holds it.
