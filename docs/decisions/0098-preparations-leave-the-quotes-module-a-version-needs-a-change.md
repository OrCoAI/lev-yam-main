# 0098 — Preparations leave the quotes module; a version is published only when something changed

- **Date:** 2026-12-24
- **Status:** accepted — amends [0084](0084-quotes-agreed-by-version-contract-generated-in-the-database-link-signed-record-is-the-row.md)
  (when a version is published)
- **Decided by:** owner (his check of the shared quote on staging)
- **Source:** [plans/quotes-shared-document.md](../plans/quotes-shared-document.md), "After stage 9", step 3

## Context

The quotes module still carried the preparations list of the first version: a button on a quote, a
column in the table and a default list in the settings. And a new version could be published with nothing
new in it, which voided both approvals and deleted an unsigned contract for no reason.

## Decision

1. **No preparations in the quotes module.** The button, the list, the table's mark and the settings tab
   are gone. Preparations will be handled somewhere else; where is not decided here.
2. **The data stays.** `quotes.prep_checklist` and `settings.default_prep_checklist` keep what was written,
   and the seeding of `30_quotes.sql` still runs; no screen reads them. They are dropped, or moved to
   `events.tasks`, when the new place is built.
3. **A version needs a change.** The database refuses one that would hold exactly what the last one holds:
   what the customer reads, and the copy the contract takes (which also has the phone and the e-mail). The
   button is off then and says why.
4. **The same for the contract:** "refresh from the quote" is off when it would change nothing.

## Consequences

- A preparations list written on a quote until now cannot be seen until the new place exists.
- A version published before `67_quotes_agreement.sql` kept no copy, so it can be published again as it is.
- An approval recorded by mistake can no longer be voided by publishing the same quote again: a detail
  has to change first.
