# 0101 — Customer links stay on in production, for now, before the community-tiers decision

- **Date:** 2026-12-25
- **Status:** accepted — amends [0095](0095-the-rest-of-the-shared-quote-ships-as-one-pr-one-owner-check-at-the-end.md)
  ("build now, link off on live")
- **Decided by:** owner ("leave the links open for now", 2026-12-25)
- **Source:** [plans/quotes-shared-document.md](../plans/quotes-shared-document.md), [plans/quotes-final-price.md](../plans/quotes-final-price.md)

## Context

ADR 0095 kept `quotes.settings.sharing_enabled` false in production until the community-tiers ADR. Installing the
final-price update on 2026-12-25 showed it had been switched on in the app's settings on 2026-12-24, after the go-live,
and that two links were in use. Switching it off would have closed them.

## Decision

Customer links stay on in production for now. The two checks ADR 0095 put before the switch are still owed, and now
run while links are on: the link against the community-tiers design (mandate step 2), and the lawyer's look at the
cancellation sentence, at a contract signed by Lev Yam alone, and at an update agreed without a new signature.

## Consequences

- A customer with a link can comment, approve and sign today.
- The shared quote's outcome check is counted from 2026-12-24: 2027-01-21.
- The way back is the same: the switch in the settings, or per quote, with no deploy.
- If the tiers design identifies customers differently, links already sent are part of that change.
- An install never assumes the switch's state; it reads it first.
