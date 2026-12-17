# 0084 — A quote is agreed version by version; its contract is generated in the database; a link-signed contract's record is the row itself; a quote's expenses are posted once, in finance

- **Date:** 2026-12-10
- **Status:** accepted — supersedes [plans/quotes-module.md](../plans/quotes-module.md) §2's
  "`document_path` required for signed contracts" for contracts signed on the link; replaces the
  client-side contract insert and the browser-only totals
- **Decided by:** owner + Claude Code (kickoff alignment)
- **Source:** the kickoff session, 2026-12-10; [plans/quotes-shared-document.md](../plans/quotes-shared-document.md)

## Context

Today the number a customer agrees to is computed in the browser and saved as given. A contract is
a row the client inserts from clauses hard-coded in the repo, and "signed" is a status the owner
sets by hand after a PDF round trip — the audit columns `signed_name`, `signed_at`, `signer_ip`
and `signer_user_agent` have never been written. The owner's saved signature is stamped into a
contract the moment it is generated. No quote is linked to what it cost.

The shared quote puts a customer on the other side of each of these: a customer approves a
number, signs a contract, and must be shown exactly what they agree to.

## Decision

1. **The customer sees only published versions,** and a published version never changes. An
   approval belongs to one version; publishing a new one voids it.
2. **Totals are computed in Postgres** (invariant 4). The editor's preview is a mirror, tested
   against the same vectors as the database function.
3. **The six stored statuses stay.** The stage a screen shows is derived. The new rules bind only
   quotes that have a published version, so old quotes and an old client keep working.
4. **The contract is generated in the database** from a template the owner edits in settings,
   when both sides have approved the same version. That version is attached as its appendix.
5. **Signing is one statement:** the signature record, `signed`, the signer fields, the content
   hash and the owner's signature are written together. A hash that does not match what the
   customer was shown is refused.
6. **A link-signed contract's record is the row:** the immutable contract, its hash, the
   signature record and the audit fields. There is no server-side PDF. `document_path` is for a
   signed file the owner uploads — the fallback — and nothing else.
7. **The owner's signature appears only when the customer signs.** A link holder who has not
   signed never sees it.
8. **The fallbacks are the owner's acts.** An approval recorded "by phone" needs a note; a paper
   signature needs the signed file. Both are stored as done by the owner and counted separately.
9. **A quote's expenses are posted once, in finance,** under three categories the quotes module
   owns — one per vertical — with the event's id. A posted row is never edited; a correction is a
   reversal.

## Consequences

- A lawyer's word on the drawn signature, on storing ID numbers and on the privacy line is needed
  before signing reaches production. ID numbers live in the database only.
- PITR ([0002](0002-pitr-deferred-until-20-signed-contracts.md)) is revisited at the first
  link-signed contract: the row is now the legal record.
- New work goes into new numbered schema files; `30_quotes.sql` and `40_events.sql` are not
  re-applied on a live tier.
- The events-projection fix changes existing event rows; a counts-only dry run is shown to the
  owner before it is applied to production.
- The contract clauses, fee figures and sample prices now hard-coded in the repo move into the
  database, which also closes a standing gap against the no-prices rule.
