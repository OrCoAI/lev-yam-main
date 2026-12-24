# 0097 — A contract can close with Lev Yam's signature alone, by the owner role only

- **Date:** 2026-12-23
- **Status:** accepted — amends [0084](0084-quotes-agreed-by-version-contract-generated-in-the-database-link-signed-record-is-the-row.md)
  (how a contract is signed)
- **Decided by:** owner (asked for it on the localhost check, and chose who decides)
- **Source:** [plans/quotes-shared-document.md](../plans/quotes-shared-document.md), "After stage 9", step 2

## Context

A contract was signed by the customer, on the link or on paper. On the localhost check the owner asked
for a way to close one when the customer does not sign, with the owner's signature in its place.

## Decision

1. **The owner decides, contract by contract,** with a button on the contract screen. Until it is
   pressed the customer can still sign on the link.
2. **It never reads as the customer's signature.** The record's method is `owner`; the signer's name
   carries "ללא חתימת הלקוח"; the contract, its PDF and the customer's page say the same, and leave out
   the customer's declaration.
3. **The customer's approval stands behind it.** Only a published quote both sides approved, on the
   link or by phone, can be closed this way.
4. **Its own permission, `quotes.sign_alone`,** granted to the owner role only. A manager holds
   `quotes.contracts` and `quotes.settings`, so neither of those would keep it to the owner.
5. From there it is a signed contract like any other: locked, the event confirmed, the payments planned.

## Consequences

- What such a contract is worth without the customer's signature is a legal question; the lawyer sees
  it together with the new cancellation sentence, before sharing is switched on in production.
- The outcome metric counts signings on the link (`method = 'link'`), so these count as fallbacks.
