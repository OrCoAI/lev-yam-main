# 0087 — The mandate, finalized: everything finishes by 2027-02-28 on a dated, overlapping calendar; tier 1 is built in the window; the mandate goes before the quotes track; the milestones session is fixed; the Arabic rule moves to the stories' kickoff; prices leave the repo

- **Date:** 2026-12-10
- **Status:** accepted — amends [0081](0081-dec-2026-feb-2027-mandate-hands-off-the-loop-community-tiers-first.md)
  (its "whatever is not reached by 2027-02-28 moves to March", its one-step-at-a-time order, step 7's "right after
  step 6", and the Arabic rule's home) and [0078](0078-early-review-2026-12-vision-holds-where-we-are-today-rewritten.md)
  (the Arabic sign-off rule is decided at the stories' kickoff, not auto-publishing's)
- **Amended 2026-12-31 by [0102](0102-mandate-replanned-business-plan-first-website-rebuild-in-stories-paused.md):** a new calendar; the table's order is the rank; step 2b folds into the website rebuild; the milestones session becomes a short review. The 2027-02-28 deadline stands
- **Decided by:** owner (2026-12-10, at the review of the mandate's block, by closed questions)
- **Source:** the session of 2026-12-10; [plans/quarterly-review-2026-12-early.md](../plans/quarterly-review-2026-12-early.md),
  "The block review"

## Context

After the early review wrote the mandate (ADR 0081) and the later phases were removed (ADR 0086), the owner asked for
a review of the block alone: *"does it cover everything or we are missing something? make a great review so we
finalize the block."* Two independent readers went through the repo's files and through the GitHub issues and
automated reports; the main findings were checked against the files and GitHub before they were reported.

What the review found, in short (the block now carries each item):

- **Broken or exposed, in no step:** dependabot's auto-merge failing at start-up since 2026-12-03; dependabot security
  alerts disabled; price fields in the quotes module's defaults; the GA4 `whatsapp_click` event sending a parameter
  named `source`; scheduled jobs running 4 to 23 hours late.
- **Tasks written on wrong facts:** the Dynatrace tag is in about two dozen pages, not in `js/vendor-tags.js`; the
  pause of the content flags reached one flag of four; 1a's outcome check lacks a read for half its measure; the
  2027-01-01 jobs would run a full review; the video token's likely end date is a run day.
- **The owner's asks, narrowed:** "broadcast community" and "direct people to our website" were in no step; the tiers
  were designed and never built; "Claude's ability to manage" held for two networks; the Meta paid track had dropped
  out of the paid step.
- **Auto-publishing as drafted could not take the owner's hands out of the loop** inside the window: full control
  needs four weeks, 20 pieces and an approval screen no step builds.
- **Capacity:** Q4 shipped six initiatives in eleven weeks, with no merged work in three of its last five weeks; the
  block held seven initiatives, a hygiene step and a parallel quotes track of eleven build PRs.

## Decision

The owner's answers, in order:

1. **When the mandate and the quotes track need the owner in the same week: "Mandate first."** The quotes track waits
   for March apart from its kickoff documents.
2. **The 2027 milestones session: "Fixed: week of Feb 22."** It no longer waits for step 6.
3. **The Arabic sign-off rule: "At step 3's kickoff."** The stories now come before auto-publishing, and a pair cannot
   merge without that sign-off; the rule then holds for step 4.
4. **The price fields in the quotes defaults: "Remove this week."** A Tier-A PR in step 0.
5. **Arize tracing until the credentials session: "Leave it until January."** The owner chose this knowing that the
   terms are unread and that the archived quotes folder is reachable from a traced session.
6. **A line for Ramadan (about 2027-02-08): "No, nothing changes."**
7. **AI search, which would not have started before March:** *"everything must be finished until the end of
   february."*
8. **The calendar: "All by Feb 28."** The steps overlap, each has its own dates, each ships a first version; the
   outcome checks fall in March.
9. **The first tier: "Build tier 1 too."** The follower sign-in, the post-payment link and a privacy page with consent
   wording are live by 2027-02-28, as step 2b.

| Dates | Step |
|---|---|
| 2026-12-10 → 12-16 | 0 Close the quarter |
| 2026-12-14 → 12-31 | 1 Hygiene — all of it before 2027-01-01 |
| 2026-12-20 → 2027-01-09 | 2 Community tiers, the design |
| 2027-01-03 → 01-16 | 3 Stories, rethought, and the Arabic sign-off rule |
| 2027-01-03 → 02-06 | 4 Auto-publishing + daily stories — Gate 1 by 01-09, live by 02-06 |
| 2027-01-10 → 02-27 | 2b Tier 1, built |
| 2027-01-24 → 02-13 | 5 Every channel connected and measured |
| 2027-02-01 → 02-20 | 6 AI search |
| 2027-02-08 → 02-27 | 8 Venue rental · 9 Google Ads (paid path proven by 02-20) |
| 2027-02-22 → 02-26 | 7 The 2027 milestones session |

The number stays the rank: when two steps need the owner in the same week, the lower number goes first. Step 2b's
rank among steps 4–9 is set by step 2's design. "One spec per session" stands — overlapping steps run in separate
sessions.

## Consequences

- **The price of the calendar, as Claude estimated it for the owner before the answer:** about twice the pace of Q4,
  four to five hours of the owner's time every week, and no empty week. The estimate is not a measurement.
- "Finished" means live and closed out. An outcome check needs two to four weeks after shipping (ADR 0019), so the
  checks of steps 2b, 4, 5, 6, 8 and 9 are due in March; step 7's session decides what becomes of anything unfinished.
- Two requests with an unknown wait start in December, ahead of their steps: Google's Business Profile API access
  (step 0) and the three Meta console answers (step 1's credentials session).
- Step 4's draft is reworked before Gate 1 against four findings the block lists: how a daily card goes out without
  the owner's hand every day, the late scheduler, the daily card's source and measure, and Meta's open questions.
- Everything the review found without a home is either a named task in steps 0–1, a question for a named kickoff, or
  listed under step 7's session to be placed.
- `docs/ROADMAP.md`: the block is rewritten; two facts in the closed Q4 block are corrected (Facebook's post list is
  proven, and the two reels of 2026-11-11 are on Facebook as well as Instagram); the big-media trigger joins "Parked
  until a trigger", where its plan said it already was.
