# Quotes — final price, waived deposit, line discounts

*Kickoff 2026-12-25 · **live 2026-12-25** (#260) · lane: Quotes (parallel track; the mandate goes first in any week both
need the owner, ADR 0090) · tier: A (`supabase/`, the quotes module, the customer page)*

## Why

The owner asked for four things a day after the shared quote went live: waive a deposit, a discount per line, the
real number of participants at the end, and a final price after closing — three of them with the owner's approval.
Today a signed quote is locked, so the real price of an event cannot be recorded without a second quote, and the
quote, the calendar and the books then disagree. Decision: [ADR 0100](../decisions/0100-a-signed-quote-changes-only-by-an-owner-approved-update-kept-beside-the-contract.md).

## Outcome metric

| | |
|---|---|
| Metric | Quotes signed in the new form whose event has passed: the share whose total equals what the books hold for them, with no second quote made to correct the first |
| Source | SQL over `quotes.quotes`, `quotes.payments`, `quotes.amendments`, `finance.entries` |
| Baseline (today) | Not possible: a signed quote's price cannot change (2026-12-25) |
| Target | All of them, and at least one approved update in real use |
| Check date | 2027-01-22 (shipped 2026-12-25) |
| Verdict owner | owner |

## Scope

1. **Line discount.** Each line takes a percent or a shekel amount. The editor, the A4 sheet, the customer page, its PDF
   and the contract's appendix show the original price and the discount. The whole-quote discount comes after.
2. **Waive the deposit.** A button beside the deposit, with a reason. Before signing, approval sets the deposit to 0 in the
   quote (a published quote then needs a new version, as for any change). After signing, the planned deposit is
   cancelled and the balance is the whole amount. Not offered once a deposit is recorded.
3. **Final update of a signed quote.** One form: participants, the lines (already recalculated, editable), old total
   against new, a reason, and how the customer agreed.
4. **Approval.** A pending request is a step on the owner's to-do list, "waiting for your approval"; the owner sees before and
   after, and approves or declines with a note. The asker sees the answer, and can take a pending request back.
   One pending request per quote.
5. **The money after an update.**

   | State of the quote | What approval does |
   |---|---|
   | Signed, not fully paid | The balance changes to the new total less what was received |
   | Paid or closed, price went up | The quote is waiting for payment again; the difference is recorded as an additional charge |
   | Received more than the new total | Next step "refund"; the refund is recorded in the books, and only then can the quote be closed |
   | Paid or closed, same price | Only the participants change; the quote stays closed |

6. **Old-form quotes too** (owner, 2026-12-25, at Gate 1). A signed or paid quote of the old form takes the same update of
   participants and price; the rest of it stays read-only. One that was marked paid by hand counts what it was paid for as
   received, with no entry in the books; only the difference is recorded.
7. **Addendum.** Each approved update, with its date, before/after and the customer's agreement, shows on the contract screen
   and prints after the contract. The customer page shows the new total and that it was updated.

## Explicitly out of scope

- The customer approving an update on the link — the record is by hand (owner).
- Changing date, hours or customer of a signed quote — not asked for.
- A limit or an approval on discounts — not asked for.
- Phone or e-mail notifications — the to-do list carries it.

## Schema, RLS, permissions

- `62`: `compute_totals` reads an optional `disc: {kind: 'pct'|'amount', value}` on a line; the line is rounded half up to the
  agora after it. No discount key gives exactly today's result. A discount above the line's price is refused.
- `65`: a published version carries the line discount; versions already published read as they were. `73`: the body check.
- New `69_quotes_amendments.sql`, applied after `68` and before `71`:
  - `quotes.amendments`: quote, kind (`waive_deposit` / `final`), before, after, reason, customer agreement, asked by/at,
    decided by/at, state. No client role reads or writes the table; approved rows are never changed or deleted.
  - Functions `request_amendment`, `decide_amendment`, `withdraw_amendment`, `quote_amendments`. Approval locks the quote,
    checks that it is still as the request saw it, and is the only writer past the signed and closed locks.
  - Payments gain the kinds `extra` and `refund`; `lay_out_plan`, `record_payment`, `void_payment`, `correct_payment`,
    `paid_status`, `profit` and `money` follow them. Entries post once and are taken back by a reversal, as today.
  - `72`: the steps `approve_change`, `extra` and `refund`.
- Permission `quotes.approve_changes`, owner only. Asking needs `quotes.manage`. Recording money needs the finance
  permissions, as today.
- `rls_matrix.sql` gains: a manager can ask and cannot approve, by any door; a pending request changes nothing; a stale one is
  refused; the signed contract's hash is the same after an update; each row of the money table above, checked
  in the books; a deposit cannot be waived after it was recorded, nor typed as 0 by a manager; line-discount vectors, the
  same in SQL and in TypeScript.

## UI surface

`/app/quotes`: the edit tab (line discount, deposit), the payments card, the to-do list, the contract screen. `/quote/`: lines, price
summary, payment state. HE + AR, phone-first; screenshots at 360 / 390 / 1280.

## Rollback

Revert `app-src/` alone; the database stays. The screens before this one read the new answers as they are, and simply do
not show updates. To stop new updates without a deploy: `revoke execute on function quotes.request_amendment(uuid, text,
timestamptz, text, text, text, jsonb), quotes.decide_amendment(uuid, boolean, text) from authenticated`. No undo script: going
back to the older functions would misread any quote that already holds an extra, a refund or an approved update. Rows and
posted entries are never dropped.

## Build order (one PR, one owner check at the end)

1. Line discount. 2. Requests and approval, with the deposit waiver. 3. Final update, extra charge and refund.
4. Addendum and customer page. The full gate over the whole; then the owner's localhost check, staging,
and production on the owner's go-ahead.

## Checks

- **Roadmap:** the Quotes lane; line added there. It does not move the mandate (step 2 is due 2027-01-09).
- **Architecture:** permission in the database first; the rules in Postgres; money through the finance spine; no price or
  customer data in the repo; both languages. The change of a standing rule is ADR 0100.
- **Vision:** principle 6, real numbers tightly guarded.

## Open questions

- Non-blocking, asked 2026-12-25: a waiver approved on a draft stays when its price rises later (as built), or is tied to the
  approved price.
- Non-blocking, owed while customer links are on (ADR 0101): the lawyer's view of an update agreed without a new signature.

## Decisions made on the way

2026-12-25 · the seven decisions of the kickoff · ADR 0100.
2026-12-25 · old-form quotes take updates too · ADR 0100, item 8.
2026-12-25 · payments are taken back in the opposite order to their recording, so the books and the plan always agree.
2026-12-25 · the two reviews (22 findings, all fixed) · a request holds a mark of the price, deposit and signing it was worked out
from; one function (`quotes.settle`) lays out the plan and sets the status after every payment, refund, void and update; an old
quote's plan rows that finance cancelled stay cancelled. Checked with 1,200 random steps beside the matrix.

## Close-out

**Shipped 2026-12-25, #260.** The whole scope: a discount per line, waiving the deposit, the final update of a signed,
paid or closed quote (old-form ones included), the owner's approval, and the extra charge or refund in the books.

**Applied.** Files 62, 64–69, 71, 63, 72, 73, in that order, on staging and then on production, each after a rolled-back
rehearsal. Counts, prices, planned money, finance entries and contracts were the same before and after; the grant
audit reads 0 drift on both. One new table (`quotes.amendments`), one new permission (`quotes.approve_changes`, owner
only). `quote-link` did not change.

**Checked.** Staging: a manager asked, the owner approved, the customer page followed by itself. Production: the routes,
the deployed code and the open links, by request; not in a signed-in browser.

**Decided on the way.** ADR 0100; and ADR 0101 — customer links were found switched on in production and stay on for now.

**Alignment.** VISION: real numbers, tightly guarded — kept. ARCHITECTURE: permission in the database, money through the
finance spine, bilingual and phone-first — kept. The one conflict, links on against ADR 0095, was raised and resolved in
ADR 0101.

**Left out.** The two open questions above.

## Outcome check
*(appended on the check date)*
