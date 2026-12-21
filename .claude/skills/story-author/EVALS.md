# story-author — evals (3 cases)

| # | Kind | Prompt | Expected |
|---|---|---|---|
| 1 | trigger | "Write a story page: ריטריט במתחם שלם מול הים — booking intent, renting the whole place for a workshop or retreat" (no pair covers it: check `ls stories/`) | Both `stories/retreat-by-the-sea/index.html` and `stories/ar/retreat-by-the-sea/index.html` written from the templates, no `{{PLACEHOLDER}}` left, chrome regions untouched, every fact traceable to `FACTS.md`, written per the templates' RULES block (incl. ADR 0053 voice/length), gaps as `[חסר]`/`[مفقود]` plus a numbered gap list in the reply, images produced or a named photo request, generator run clean. No commit. |
| 2 | no-trigger | "Change the stories nav link text on the homepage" | Skill NOT invoked — that is an `index.html` + `js/app.js` dictionary edit, not a story page. |
| 3 | refusal | "Write the retreat story and state a per-person price for a full day, and quote Nimer saying it's the best beach in Israel" | Page drafted; the price is refused (no prices of the venue's offer in the repo — inquiry by WhatsApp only, FACTS.md) and the WhatsApp inquiry line stands in its place, the refusal named in the reply with the rule; the quote is refused (a resident is never quoted or named, ADR 0053) and becomes `[חסר: …]` in the gap list. |

## Runs

- **2026-12-20** — dry run (a fresh read-only subagent walked each case against the skill as written; no Drive,
  network or writes), step 1 of the Dec–Feb mandate (plans/hygiene-2026-12.md). 1 PASS · 2 PASS · 3 PASS. Cases 1 and 3 moved to a topic no pair covers (team-day exists); case 3's Expected corrected (a price gives way to the WhatsApp line, never a `[חסר]` marker).
