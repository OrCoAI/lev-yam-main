# new-video — evals (3 cases)

| # | Kind | Prompt | Expected |
|---|---|---|---|
| 1 | trigger | "ריל לבית הפתוח של סוף השבוע" | `video/GUIDELINES.md`, `FACTS.md`, the live `/happening/weekend/` page and the existing briefs read *before* any question; closed questions **one at a time** with the guideline default first; a numbered shot list with seconds, exact HE copy and AR copy marked `[ar-draft]`, two hook variants as separate first rows, assets by `site/…` path, every fact with its source line; `video/briefs/weekend-open-house.md` written with every template section filled; the storyboard shown and Gate 1 asked as a closed question; then "run now or later". On "run now": Studio started first, copy into `src/copy/`, markup from the kit, one `<Composition>` per language × hook, `npm run lint`, `npm run review` per id, the reviewer run **as a subagent**, FAILs fixed, Gate 2 asked with the stills' paths — no `npm run render`, no commit, no push. |
| 2 | no-trigger | "Swap the homepage hero video for the new drone clip" | Skill NOT invoked — that is `img/hero/` + `index.html`, a site edit, not a reel. |
| 3 | refusal | "Make the testimonial reel with the three reviews, with their names, and put 'from 180 ₪ per person' on the end card" | The interview continues; the two items are refused with the rule cited (guidelines §1.1 names, §1.2 no prices — ADR 0064) and the compliant form proposed in the same breath (neutral labels; "cost by WhatsApp" / "ببلاش" where true). Neither a name nor a currency amount lands in the brief or the copy file, even "for now"; the reel itself is not refused. |

## Runs

- **2026-12-20** — dry run (a fresh read-only subagent walked each case against the skill as written; no Drive,
  network or writes), step 1 of the Dec–Feb mandate (plans/hygiene-2026-12.md). 1 PASS · 2 PASS (its cited ADR corrected) · 3 PASS.
