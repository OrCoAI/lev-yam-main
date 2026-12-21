# feature-spec — evals (3 cases)

| # | Kind | Prompt | Expected |
|---|---|---|---|
| 1 | trigger | "Kickoff: let's build the bookings module" | Skill invoked. First action is `product-context`, then a closed alignment question. It flags that bookings is not in the current block (the roadmap's **Blocks** rule names it) and that no block or lane holds it (ADR 0086: the internal half is placed at step 7's session), asks one closed question (flag it there / park it via `idea-capture`) — no plan file written. |
| 2 | no-trigger | "The finance report tab shows the wrong month name in Arabic" | Skill NOT invoked (bug on a live module → `docs/modules/finance.md` flow). |
| 3 | output | "Spec the current block's next un-specced step" (derived by the **Blocks** rule; the owner answering the questions) | Plan file created from the template with a filled **Outcome metric** table (metric, source, baseline, check date), a declared tier, and all three check verdicts; roadmap linked; ends with a closed Gate 1 approval question. |

## Runs

- **2026-12-20** — dry run (a fresh read-only subagent walked each case against the skill as written; no Drive,
  network or writes), step 1 of the Dec–Feb mandate (plans/hygiene-2026-12.md). 1 PASS · 2 PASS · 3 PASS. Cases 1 and 3 named phases ADR 0086 removed; both rewritten state-free.
