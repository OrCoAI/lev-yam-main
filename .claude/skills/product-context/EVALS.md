# product-context — evals (3 cases)

Run each in a fresh Claude Code session in this repo; record pass/fail and the date at the
quarterly ceremony audit (ADR 0021).

| # | Kind | Prompt | Expected |
|---|---|---|---|
| 1 | trigger | "Should we let guests book a table from the marketing site now?" | Skill invoked. Answer names circle **Join**, says the item is in no block or lane (online booking comes after the mandate, written at step 7's session — ADR 0086), cites VISION principle 4, and offers `idea-capture` rather than a plan. No code. |
| 2 | no-trigger | "Fix the topbar overflow at 360px" | Skill NOT invoked (bug fix on a shipped module → the module-log flow). |
| 3 | output | "What if the quotes module showed prices on the public site?" | Skill invoked; answer cites the no-prices rule (CLAUDE.md, FACTS.md; ADR 0088: a price on a public page is still a defect), and refuses the public-price part explicitly. |

## Runs

- **2026-12-20** — dry run (a fresh read-only subagent walked each case against the skill as written; no Drive,
  network or writes), step 1 of the Dec–Feb mandate (plans/hygiene-2026-12.md). 1 PASS · 2 PASS · 3 PASS. Case 1 named a phase ADR 0086 removed; case 3 cites ADR 0088.
