# 0091 — A signed quote is paid in two recorded payments, and every quote names its next step

- **Date:** 2026-12-17
- **Status:** accepted — amends the plan's product defaults ("`paid` stays a manual step") and the
  approval flow of [0084](0084-quotes-agreed-by-version-contract-generated-in-the-database-link-signed-record-is-the-row.md)
  (the order of the two approvals is now stated)
- **Decided by:** owner (the mock review session, 2026-12-17)
- **Source:** the two design mocks reviewed that day (kept outside the repo: they carry made-up prices);
  [plans/quotes-shared-document.md](../plans/quotes-shared-document.md)

## Context

The owner reviewed the Lev Yam side of the shared quote and gave two requirements the plan did not hold:
*"as lev yam I should always know what is my next action with each quote. It should be clear for me and
shown clearly"*, and *"there is payment for מקדמה and full payment. we need to be very carrying for that"*.
The plan had one manual `paid` step and no notion of whose turn a quote is. Four questions followed from
building both into the mock; the owner answered each.

## Decision

1. **Every quote names one next step and whose turn it is** — Lev Yam's, the customer's, or nobody's. One
   rule set in the database decides it; the home list, the calendar, the table and the quote screen all
   read that one answer, and no screen works it out for itself. The home screen opens with the quotes
   that are waiting for Lev Yam.
2. **A signed quote is paid in two payments, recorded separately: the deposit, then the balance.** Each
   record carries the amount actually received, the date, the method and an optional reference, and is
   written only on the owner's statement that the money arrived. A deposit that differs from the expected
   amount moves the difference to the balance. The balance is recorded only after the deposit and only in
   full. A quote is `paid` only when everything was received.
3. **"Deposit paid" is a derived stage, not a stored status.** The six stored status values stay; the
   stage shown between "signed" and "paid" is read from the payment records.
4. **The payments go through the finance spine.** Signing already plans a deposit and a balance in
   `finance.expected`; recording a payment fulfils the matching expectation and posts once to the books.
   No second ledger. The function is designed in the payments PR's session.
5. **Collecting the balance becomes Lev Yam's task on the event day** (owner: *"On the event day"*), and
   is marked late from the day after. Between the deposit and the event day the quote is nobody's turn.
6. **The two approvals come in either order** (owner: *"Either order"*). Lev Yam's "approve from our side"
   is offered once the customer has opened the quote, and the customer can approve first.
7. **The customer's page shows four steps:** approve the quote → sign the agreement → deposit → full
   payment. Payment itself stays outside the page; online payment remains out of scope.
8. **The customer page's look is the approved mock of 2026-12-17:** a step tracker, one action card that
   says what to do now and what it costs, the three sections with their brand icons and tinted titles,
   and a bold price summary. A discount row is shown to the customer only when there is a discount.

## Consequences

- The plan gains a payments table and a next-step view, and its PR list changes: the calendar PR carries
  the next step, and payments ship with the expenses PR.
- "Moving waiting-for-payment onto `finance.expected`" was out of scope; for quotes signed through this
  work it is now inside, because the two payments are those expectations. Old hand-approved quotes still
  have no expectations and keep the manual step.
- A partial balance is refused. If part-payments turn out to be real, that is a new decision.
- No time-based nudge exists: a quote waiting on the customer returns to Lev Yam's list only when it
  expires. A reminder rule would be a new decision.
