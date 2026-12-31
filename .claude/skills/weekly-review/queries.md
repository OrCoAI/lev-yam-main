# weekly-review — data queries

All read-only. The window is `(SINCE, today]` — **exclusive** at its start, so a PR merged on
the boundary day is counted in one week only, however late the Sunday run lands:
`SINCE` is the date seven days before today (`date -u -d '7 days ago' +%F` on the runner; `date -u -v-7d +%F`
on macOS). Shell state does not carry between calls: run it once, then write the literal date into every
later command. A PR is in the window when its `mergedAt` date is **after** `SINCE`.

**GitHub data comes from files, not from `gh`.** In CI the agent has no `gh`; a fixed step
before it writes (`agent-report.yml`, "Dump the GitHub reads for the agent"):

| File | Holds |
|---|---|
| `.reports/github/prs-merged.json` | PRs merged in the caller's window (`pr_days`: weekly 14, monthly 35, quarterly 100): `number, title, body, createdAt, mergedAt, author, url, commits, changes_requested` |
| `.reports/github/prs-open.json` | open PRs: `number, title, createdAt, isDraft, author, url` |
| `.reports/github/issues-<label>.json` | the newest 20 issues of each report label (`weekly-review`, `monthly-review`, `marketing-report`, `quarterly-review`), with `body` and `comments` |

Run on demand in a local session, the same files are made by the same commands (copy them from
that step, with `GH_TOKEN` unset — the local `gh` login reads; on macOS its `date -d "$PR_DAYS days ago"` is
`date -v-14d`), then the agent Reads them.

## 1. PRs merged in the window, with tier and timings
From `prs-merged.json`, the PRs whose `mergedAt` date is after `SINCE`. The tier is the PR
body's `**Tier:** A|B|C` line (`(?m)^\s*\*\*Tier:?\*\*:?\s*([ABC])`); none → `?`. Dependabot's
PRs (`author` = `app/dependabot`) carry a line only when the owner declared one, and it wins;
without it their tier is C for npm and A for GitHub Actions (CLAUDE.md "Risk tiers"). Both merge with no human checkpoint (ADR 0039, ADR 0085), so
both go in the report's no-checkpoint list. Time-to-merge = `mergedAt - createdAt`; median per tier.

## 2. Drift + rework + the Gate-2 queue
- **Off-roadmap:** a window PR whose title + body matches none of `Step [0-9]`, `Phase [0-9]`,
  `docs/plans/`, `docs/modules/`, `ADR ` — **dependabot PRs excluded** (a version bump is
  maintenance, not drift).
- **Rework:** `commits > 1` or `changes_requested > 0` — commits stand in for pushes (the files carry no
  push count), so a PR opened with two commits counts; say "by commits" in the line.
- **Gate-2 queue:** `prs-open.json` entries with `isDraft` false.

## 3. Alerts & problems
The platform has no telemetry until the 2027-04-01 review
([ADR 0093](../../../docs/decisions/0093-bluebox-tracing-removed-until-the-2027-04-01-review-the-platform-has-no-telemetry.md)):
there is nothing to query. The line says so, in the template's words.

## 4. Roadmap ticks this week
`<SINCE>` is the literal date from the top of this file.
```
git log --since=<SINCE> -p -- docs/ROADMAP.md | grep -E "^\+ *- \[x\]" | head -20
```
