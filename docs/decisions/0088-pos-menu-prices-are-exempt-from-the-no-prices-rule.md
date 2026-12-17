# 0088 — The POS menu prices are exempt from the "no prices in the repo" rule; the rule covers the venue's offer

- **Date:** 2026-12-17
- **Status:** accepted — narrows CLAUDE.md's "No prices anywhere in the repo" (the stories section) and the
  same line in [0087](0087-mandate-finalized-everything-by-2027-02-28-dated-overlapping-calendar-tier-1-built.md)'s
  "prices leave the repo"; the CLAUDE.md wording is changed in step 1 (Tier A, the leash)
- **Decided by:** owner (2026-12-17, by a closed question, in step 0's session)
- **Source:** the reviews of step 0, task A (PR #236), which found the POS menu's prices in
  `supabase/schema/51_pos_menu.sql` and the dev-preview fixtures that mirror them

## Context

Step 0, task A took the prices out of the quotes module: the default quote lines, the contract's fee defaults
and the dev fixtures. Its review then found the real café menu prices in the POS schema seed
(`51_pos_menu.sql`, and `43_pos_cutover.sql` / the generated baseline), mirrored in `app-src/src/dev/fixtures.ts`.
The POS cannot sell without them, and they are the prices printed on the menu at the counter.

## Decision

The rule "no prices anywhere in the repo" is about **the venue's offer** — events, rentals, packages, quotes and
contracts — which stays inquiry by WhatsApp only. **The POS menu prices are exempt**: they live in the POS schema
seed and the fixtures that mirror them. Nothing else gains an exemption: a price on a public page, in `FACTS.md`, a
story, an initiative, a content record or the quotes module is still a defect.

## Consequences

- PR #236 stands as the whole of task A; nothing moves out of the POS schema.
- Step 1 rewrites CLAUDE.md's line to name the exemption (Tier A) — until then this ADR is the reading.
- A future move of the menu into owner-edited data (`docs/modules/pos.md`, "Full menu-as-data") would take the
  prices out of the repo anyway; it is not required by this rule.
