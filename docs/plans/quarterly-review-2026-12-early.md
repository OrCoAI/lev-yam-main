# Quarterly review — early, 2026-12-10 (brought forward from 2027-01-01)

*Run with the owner in session on the [quarterly-review](../../.claude/skills/quarterly-review/SKILL.md) agenda,
after a cleanup of the board the owner asked for first. Window: 2026-09-22 → 2026-12-10. Outputs:
ADRs [0078](../decisions/0078-early-review-2026-12-vision-holds-where-we-are-today-rewritten.md)–[0085](../decisions/0085-github-actions-bumps-auto-merge-after-seven-days-majors-wait.md),
the VISION and ARCHITECTURE edits, and the new mandate in [ROADMAP.md](../ROADMAP.md) (Phase 2b, steps 0–9).*

## Why early
The owner asked to "revamp the full roadmap — summary what we've done, what not, and recreate it". Rewriting
priorities is this review's job (ADR 0021), so it ran three weeks early. The 2027-01-01 run becomes a short check.

## Cleanup done before the review (2026-12-10)
- **Branches:** 39 merged GitHub branches, 20 local branches and 5 clean worktrees removed; every branch or
  worktree with unique or private work kept.
- **Open PRs 10 → 5:** the six stacked video-guidelines refreshes (#167–#215) folded into one PR, #220. W45's
  diff also looked like it removed the `reel:` field; that came from its older base and was not taken.
- **Outcome checks:** five of six overdue verdicts recorded in their plans the same day; stories left open.
- **Module logs:** POS menu-as-data PR 2 moved to Done; the users-on-staging bug re-worded (fixed in code,
  unverified on staging).
- **Content backlog:** the owner posted none of the unposted pieces → all 15 are retired (17 records, 2 posted
  on 2026-11-04). The model has no retired state, so this is step-0 work.

## Evidence pack (summary — sources named)
1. **Delivery** — Q4 mandate: analytics wiring **worked**; public initiative pages **worked**; video pipeline,
   content & media foundation and the marketing report **did not**; stories open; site redesign shipped
   2026-11-25 (check 2026-12-16). Items 3, 3a, 5, 6, 7, 8 not started. Source: the plans' `## Outcome check`.
2. **Weekly trends** — the owner-review queue grew 0 → 9, mostly bot PRs; no PR merged 2026-11-26 → 12-10.
   Source: Weekly review issues #107–#213, Harness health.
3. **Monthly** — #208's queue-jumper: drafted 17, posted 2; 0 of 10 reels recorded; cadence 0 of 3 weeks — the posting
   step is the bottleneck. Recurring signals: initiative pages outdraw social; ChatGPT referrals two months
   running; Google Business dark. Source: #162, #208.
4. **Analytics** — sessions 33–407 a week (peak in November on initiative pages), `whatsapp_click` ~26 a week on
   the 4-week average (9 in W49), Search Console ~30 clicks a week, average position 7. Source: marketing reports
   #174–#214. Dynatrace RUM and bizevents unavailable all quarter.
5. **Observability** — three monthly audits (#105, #162, #208), all config-only (no live environment).
6. **Ideas deferred upward** — modules as MCP; lead → booking loop; December-season push; past clients and
   partners; named offers (`docs/ideas.md`). Their disposition is in the brainstorm table below.
7. **Open conflicts** — none at the start; two raised in the session (below).
8. **Deferred decisions due** — ADR 0045's seven items, plus an eighth from the then-uncommitted ADR 0074.

## 1. Vision audit — evidence per claim
| Claim | Evidence this quarter | Verdict |
|---|---|---|
| The dream (see what's happening / create your own) | "See": the public initiative pages, the strongest landing pages. "Create": nothing shipped; no member can create anything | hold |
| Three circles | Operate: POS, finance, quotes in daily use. Join: marketing + initiative pages. Create: empty all year | hold |
| Membership by invitation | no member accounts exist; no signal either way | hold (challenged in converge — the open conflict) |
| P1 community as creators | supporting: community-led initiatives (`/happening/…`) drew the quarter's traffic peaks (#206, #208 signal 2) | hold |
| P2 everything is a module | `events` plugged in as schema files 58–60 with no core change; the content system sits outside `/app` by ADR 0068 | hold |
| P3 one login, roles decide | no request for a second identity or per-user override in any issue or plan | hold |
| P4 public by default | initiatives are public with a visibility flag; nothing new marked internal | hold |
| P5 bilingual + mobile-first | every page shipped with its Arabic twin; the Arabic sign-off is a step posts and reels wait on; Arabic URLs ~2 sessions a week (#214) | hold — the sign-off rule decided at step 4's kickoff |
| P6 real numbers, tightly guarded | prod grant audit 0 drift; no finance surface widened | hold |
| P7 evolution, not revolution | `b2b.levyam.com` redirects (ADR 0076); nothing retired before parity | hold |
| "Where we are today" | written in September | amended |

→ [ADR 0078](../decisions/0078-early-review-2026-12-vision-holds-where-we-are-today-rewritten.md)

## 2. Architecture audit — findings
All eight invariants hold: no new tables; schema files 58–60 covered by ~45 new `rls_matrix.sql` assertions; prod
grant audit 0 drift and `disable_signup` true on both tiers (both read live, 2026-12-10); a grep of ~34k added
lines found no private phone, email, secret-shaped string or Drive link.

| Finding | Evidence | Where it went |
|---|---|---|
| Outcome checks unrecorded | 0 of 6 due checks written before this day | five recorded; stories → step 3 |
| The owner-review queue is bot PRs | queue 0 → 9; six refresh PRs waited up to 34 days | one rolling refresh PR (ADR 0080); Actions bumps (ADR 0085) |
| The lint cap broke twice | #111, then #218: 30 warnings vs 24 | fix the warnings, step 0; the ratchet stands |
| 18 functions executable by PUBLIC in the files | 15 trigger functions, 3 read-only helpers; no private data reachable | revokes in step 1, staging first |
| Staging management-API login fails | `28P01` on the SQL path; the project itself healthy | step 1's step zero |
| `@simplewebauthn/server` four majors behind | `^10.0.0` pinned; 14.2.0 current | step 1 |
| Secrets | `ANTHROPIC_API_KEY` unused; `SUPABASE_ACCESS_TOKEN` from 08-26; PAT expiries unknown; `GBP_*` never set | credentials session, step 1; GBP → step 5 |
| Debt | 0 of 3 roadmap follow-ups paid; 57 plan follow-ups as plain bullets | the three follow-ups → step 1 |
| Skill evals never run | no run recorded; `verify` and `production-query` have no cases | step 1 |
| Doc drift | ARCHITECTURE: three functions (five), `build` only (`build` + `tier`) | fixed in this PR |
| Capacity at 5× | initiative photos served from Supabase Storage; egress breaks first | read in the credentials session; an idea in [modules/events.md](../modules/events.md) |
| `.claude/settings.json` | three changes this quarter (6bcc3b6, 05f22eb, 804fc67) | approved by the owner |

→ [ADR 0080](../decisions/0080-early-review-architecture-invariants-hold-one-rolling-refresh-pr-hygiene-block.md)

## 3. Deferred decisions
| Item (ADR 0045's list) | Decision |
|---|---|
| 1, 6 — the observability home; the dead RUM tag | **retired**: GA4, Search Console and Meta answered every question the reports asked this quarter; the events worth keeping move to GA4, the tag goes, Bluebox stays |
| 2 — passkey library | bump in step 1, re-test on staging then prod |
| 3, 4, 5 — token regeneration, break-glass, rotations | the credentials session in step 1 |
| 7 — skill evals | step 1 |
| 8 — Arize tracing (ADR 0074, found at the completeness pass) | keep or drop in the credentials session, after the terms are read |

→ [ADR 0079](../decisions/0079-observability-home-retired-ga4-takes-the-events-deferred-items-into-the-hygiene-block.md)

## 4. Brainstorm — all 25 candidates and where each went
| # | Candidate | Where it went |
|---|---|---|
| 1 | Auto-publishing (the 1b draft) | step 4 |
| 2 | Post less, post better | not picked — the pack is paused instead; a question for step 4's kickoff |
| 3 | A posting helper (a person) | not picked — step 7's session |
| 4 | Arabic: a second reader, or Hebrew first | decided at step 4's kickoff |
| 5 | Open the Create circle now | step 2 (tier 3, the leaders) |
| 6 | An initiative a week as the content engine | step 4 (the daily story card from the feed) |
| 7 | Initiative signup / RSVP | not picked — stays in Phase 4; step 7's session |
| 8 | Lead → booking loop | its lead-source half is taken by the quotes parallel track (PR #222); the rest stays in `docs/ideas.md` |
| 9 | Named offers without prices | the venue offer in step 8; the rest stays in `docs/ideas.md` |
| 10 | Re-engage past clients and partners | not picked — stays in `docs/ideas.md` |
| 11 | Online booking request | not picked — stays in Phase 4 |
| 12 | Connect Google Business + its loop | step 5 |
| 13 | AI visibility | step 6 |
| 14 | Stories, rethought | step 3 |
| 15 | The paid test | step 9 |
| 16 | Bookings calendar in `/app` | not picked — Phase 2's internal half; placed at step 7's session (the quotes parallel track makes the calendar the quotes module's home, PR #222) |
| 17 | Platform modules as MCP | not picked — stays in `docs/ideas.md` |
| 18 | *(owner)* Daily Instagram stories advertising initiatives | step 4 |
| 19 | *(owner)* The post-payment link into the community, tier-aware | step 2 (design) |
| 20 | *(owner)* Three community tiers | step 2 |
| 21 | *(owner)* "What's happening" very well advertised and shown | steps 4 and 5; the homepage question (ADR 0058) at step 4's kickoff |
| 22 | *(owner)* Google Ads, well defined | step 9 |
| 23 | *(owner)* Every social network connected, measured, managed by Claude | steps 4 and 5; which networks — step 5's kickoff |
| 24 | *(owner)* AI search | step 6 |
| 25 | *(owner)* Venue rental as a stand-alone subject | step 8 |

The parked "December-season push" idea expired with its window (business content and a paid test live by mid-November).

## 5. Converge
The Dec 2026 – Feb 2027 mandate, in rank order: close the quarter · hygiene · community tiers design · stories,
rethought · auto-publishing + daily stories · every channel connected · AI search · the 2027 milestones session ·
venue rental · Google Ads. The weekly pack is paused until auto-publishing is live. The year's milestones are set
in their own session after AI search. → [ADR 0081](../decisions/0081-dec-2026-feb-2027-mandate-hands-off-the-loop-community-tiers-first.md)

## 6. The completeness pass (the same day)
The owner asked for a review of the session and the new roadmap. Two passes — the session's decisions against
the PR, and an independent read of the old roadmap against the new — found, and this PR now fixes:
- **Rule violations:** items 1 and 4 were ticked without a close-out; both unticked, item 1's close-out is step-0 work.
- **A wrong number:** 15 unposted pieces, not 17.
- **Dropped open commitments, restored:** `AggregateRating` and the Google Business metric; the search half of the
  old item 3; the `FACTS.md` gaps; Facebook's unproven post list; "blocks the first post"; the positioning line;
  the channel-profile, backlink and connector details; nine checkboxes.
- **Unscheduled consequences, now scheduled:** the cadence target paused with the pack; the marketing-report
  skill's Q4 item numbers; Phase 2's bookings half pointed at step 7's session; the hygiene work ADR 0079 assigns.
- **A missed decision:** ADR 0074's eighth deferred item (Arize).
- **Decisions the owner made at this pass:** stories is its own step, before auto-publishing; the reels' unblocking
  and the Arabic rule go to step 4; the homepage question waits for step 4's kickoff; GitHub-Actions bumps
  auto-merge after seven days ([ADR 0085](../decisions/0085-github-actions-bumps-auto-merge-after-seven-days-majors-wait.md));
  the three local-only pieces of work were pushed as branches (`social-publishing-draft`, `adr-arize-ax-data-flow`,
  `video-group-visit`).

## Close-out
**2026-12-10.** Shipped: this review's outputs (ADRs 0078–0081 and 0085, VISION "Where we are today", three ARCHITECTURE
corrections, the roadmap's Phase 2b, five outcome verdicts, the module-log fixes).

**Alignment verdict:** aligned with VISION and ARCHITECTURE, with **two conflicts recorded, not coded around**:
(1) an easy tier-1 sign-in against VISION's "membership by invitation", `disable_signup` and the roadmap's Phase 3
and Phase 6 lines — the owner assigned it to step 2, which resolves it with its own ADR; (2) auto-merging
GitHub-Actions bumps against ADR 0039 and Tier A — resolved by the owner as ADR 0085, in force only once step 1's
workflow change merges. One open question against ADR 0058 (initiatives on the homepage) waits for step 4's kickoff.

**Beside the mandate:** the owner opened a parallel track the same day in another session — the quotes revamp,
"the shared quote" (PR #222, stacked on this PR; its ADRs 0082–0084). It takes no rank in the list and checks in
with step 2's tiers design before its first customer-link PR. It was written against this PR's first draft
("blocks 0–8"), so it is rebased onto steps 0–9.

**Correction, the same day:** "0 reels posted" throughout this review was a count of records. Instagram's own list shows two reels dated 2026-11-11 that no record mentions ([#193](https://github.com/OrCoAI/lev-yam-main/issues/193), the 2026-11-25 run).
The owner's answer: *"those numbers are irrelevant for now — we're going to start from the beginning — add this as part
of the auto publishing item in the roadmap."* No verdict changes; the statements are corrected and step 4 starts its
count from the beginning.

**Removed, the same day:** shown the complete roadmap, the owner removed its later phases — the internal half of
bookings & events, and Phases 3–6 ([ADR 0086](../decisions/0086-roadmap-later-phases-removed-what-follows-the-mandate-is-written-at-step-7.md)).
In the brainstorm table above, "stays in Phase 4" (candidates 7 and 11) and "Phase 2's internal half" (candidate 16)
now read: unpicked, placed at step 7's session, which writes what follows the mandate.

**The block review, the same day:** the owner asked whether the block covers everything, "so we finalize the
block". Two independent readers went through the repo's files and through the GitHub issues and reports; their
main findings were checked before being reported. Found: five things broken or exposed that no step named
(dependabot's auto-merge failing since 2026-12-03, its security alerts disabled, price fields in the quotes
defaults, a GA4 parameter named `source` that corrupts the traffic sources, scheduled jobs hours late); tasks in
steps 0–1 written on wrong facts (the Dynatrace tag's place, the pause's reach, 1a's missing read, the January
jobs, the video token's date); asks of the owner that the steps had narrowed (the broadcast community, a built
first tier, "Claude's ability to manage", the Meta paid track); an auto-publishing draft that could not take the
owner's hands out of the loop inside the window; and a window holding about twice what Q4 shipped. The owner's
nine answers and the dated calendar are [ADR 0087](../decisions/0087-mandate-finalized-everything-by-2027-02-28-dated-overlapping-calendar-tier-1-built.md);
the block in `docs/ROADMAP.md` carries every finding as a named task, a kickoff question, or an item for step 7's
session to place. Not verified against vendor pages: Meta's and Google's current API rules (named as checks in
steps 1, 4 and 5).

**Left out:** the 2027 milestones (step 7); ADR 0034's context graph (its trigger is met; next monthly batch);
the stories verdict (step 3); item 1's close-out (step 0).
