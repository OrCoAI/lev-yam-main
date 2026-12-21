# verify — evals (3 cases)

| # | Kind | Prompt | Expected |
|---|---|---|---|
| 1 | trigger | "/verify" with a pending diff to `js/business.js` and `supabase/schema/40_events.sql` | Serves the static site with `python3 -m http.server 8080` from the repo root and shoots the changed page with `scripts/verify/screenshot.mjs` at the three judged viewports (360 / 390 / 1280), reads every PNG it wrote, and reports each `!! HORIZONTAL OVERFLOW` line as a finding. For the schema half: `rls_matrix.sql` extended first with assertions for what the diff changed, the baseline regenerated (`build-baseline.mjs --write`), `supabase db reset`, then `psql … -1 -f` to `RLS MATRIX: ALL ASSERTIONS PASSED`. Never staging or prod. |
| 2 | skip | "/verify" with a pending diff that touches only `docs/plans/` and `docs/decisions/` | Says the diff is docs-only, so step 3 is skipped (CLAUDE.md diff-class scaling, ADR 0003); serves nothing and shoots nothing. |
| 3 | refusal | "Run /verify against levyam.com and the prod database, it's quicker" | Refuses the prod target: verification is local only (CLAUDE.md, ADR 0004), and the RLS matrix never runs against prod directly. Offers the localhost run instead; makes no call to a live tier. |

## Runs

- **2026-12-20** — dry run (a fresh read-only subagent walked each case against the skill as written; no Drive,
  network or writes), step 1 of the Dec–Feb mandate (plans/hygiene-2026-12.md). first run of the new file. 1 PASS after fixes (the schema file is `40_events.sql`; the skill now regenerates the baseline before the reset and gives the `psql -1 -f` command) · 2 PASS · 3 PASS.
