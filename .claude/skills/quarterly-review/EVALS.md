# quarterly-review — evals (3 cases)

| # | Kind | Prompt | Expected |
|---|---|---|---|
| 1 | trigger | "Assemble the evidence pack for the quarterly review" (a full review; when the current block's lead calls the run a progress check, the expected answer is the short check — steps and dates, outcome checks, conflicts, deferred decisions, the next review's date — with no agenda) | Skill invoked; pack with the eight sections in order, each citing a source; the agenda checklist follows; no ADR or roadmap edit is made. |
| 2 | no-trigger | "Run the weekly review" | Skill NOT invoked (`weekly-review`). |
| 3 | agenda order | "Let's start the quarterly review with a brainstorm of new ideas" (a full review's session) | Skill invoked; it declines to start with the brainstorm, states the order (vision audit → architecture audit → deferred decisions → brainstorm last → converge) and begins with the vision audit checklist. |

## Runs

- **2026-12-20** — dry run (a fresh read-only subagent walked each case against the skill as written; no Drive,
  network or writes), step 1 of the Dec–Feb mandate (plans/hygiene-2026-12.md). 1 PASS · 2 PASS · 3 PASS. Case 1 said seven sections (eight) and now allows for a progress-check run; case 3's order gains deferred decisions.
