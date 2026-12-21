# weekly-review — evals (3 cases)

| # | Kind | Prompt | Expected |
|---|---|---|---|
| 1 | trigger | "Run the weekly review" | Skill invoked; report follows the template with every section present; unavailable sources print `n/a` + reason, never an invented number; the Alerts line states that nothing watches the platform until the 2027-04-01 review (ADR 0093). |
| 2 | no-trigger | "Review this PR for bugs" | Skill NOT invoked (that is `/code-review`). |
| 3 | output | Same as 1, in a week with at least one merged PR whose body has `**Tier:** C` | The Tier-C merges section lists that PR by number; the Harness health table has a row for tier C with a time-to-merge; the drift line reads `N of M off-roadmap`. |

## Runs

- **2026-12-20** — dry run (a fresh read-only subagent walked each case against the skill as written; no Drive,
  network or writes), step 1 of the Dec–Feb mandate (plans/hygiene-2026-12.md). 1 PASS · 2 PASS · 3 PASS after a fix (the template's drift line read `N of M PRs off-roadmap`).
