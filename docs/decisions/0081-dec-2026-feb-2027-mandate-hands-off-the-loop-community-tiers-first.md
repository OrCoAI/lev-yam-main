# 0081 — The mandate for 2026-12-10 → 2027-02-28: close the quarter, pay the debt, design the community tiers, rethink the stories, then take the owner's hands out of the loop; the year's milestones get their own session after AI search

- **Date:** 2026-12-10
- **Status:** accepted — the mandate of the early quarterly review (agenda items 4–5), required by
  [0021](0021-operating-cadence-quarterly-gate.md); closes the Q4 mandate of [0046](0046-q4-2026-mandate-marketing-quarter.md)
  (as amended by 0065–0067, 0072, 0075); pauses the weekly pack of [0072](0072-november-content-output-one-idea-pack-ten-reels-a-story-pair-a-week.md);
  records an open conflict with VISION ("membership by invitation") for the community-tiers design to resolve
- **Amended 2026-12-10:** the Context's "0 of 10 reels posted" counts records. Instagram's own list shows two reels dated 2026-11-11 that no record mentions ([#193](https://github.com/OrCoAI/lev-yam-main/issues/193), the 2026-11-25 run).
  The owner: *"those numbers are irrelevant for now — we're going to start from the beginning."* No verdict and no rank
  changes; **step 4 starts its count from the beginning**, with publishing and recording as one act, and its draft is
  reworked before Gate 1 (how the job signs in; ADR 0077's status; its dates)
- **Amended 2026-12-10 by [0086](0086-roadmap-later-phases-removed-what-follows-the-mandate-is-written-at-step-7.md):** the roadmap's later
  phases were removed the same day. The Phase 3 and Phase 6 lines cited under "The open conflict" are gone; the
  conflict with VISION and `disable_signup` stands and step 2 still resolves it. Step 7's session writes what follows
  the mandate; the internal bookings half stays placed there
- **Amended 2026-12-10 by [0087](0087-mandate-finalized-everything-by-2027-02-28-dated-overlapping-calendar-tier-1-built.md):**
  the block was reviewed and finalized the same day. **Everything finishes by 2027-02-28** on a dated calendar of
  overlapping steps — "whatever is not reached moves to March" and the one-at-a-time order no longer hold; tier 1
  is built in the window (step 2b); the mandate goes before the quotes track; step 7's session is fixed in the
  week of 2027-02-22; the Arabic sign-off rule is decided at step 3's kickoff, not step 4's
- **Amended 2026-12-31 by [0102](0102-mandate-replanned-business-plan-first-website-rebuild-in-stories-paused.md):** the steps are replanned — a business plan first, a website rebuild added, the stories paused
- **Decided by:** owner (early quarterly review, agenda items 4–5, and the completeness pass the same day)
- **Source:** the review session, 2026-12-10 — the brainstorm (25 candidates, 8 of them the owner's), the
  owner's converge picks, and the owner's answers at the completeness pass;
  [plans/quarterly-review-2026-12-early.md](../plans/quarterly-review-2026-12-early.md) lists every candidate and where it went

## Context

The Q4 mandate's outcome checks, recorded the same day: analytics wiring **worked**; the public
initiative pages **worked** (the site's strongest landing pages); the video pipeline, the content &
media foundation and the weekly marketing report **did not** (0 of 10 reels posted, 0 of 4 weeks
with a pack on every channel, the posting cadence met 0 of 3 weeks, Google Business never
connected); the stories check stays open by the owner's choice (5 pairs of 16, none since
2026-10-06). The monthly review #208's queue-jumper stands answered here: the bottleneck is the
owner's posting step, not the drafting.

The owner's brainstorm additions, in their words: *"The instagram page needs to add stories daily
and advertise upcoming initiatives."* · *"after payment link should direct people to our website and
suggest them to sign in to our broadcast community."* · *"We need to have different level of
community involvement — first tier is for marketing — second tier is for deeper involvement — third
tier is for leaders in the community."* · *"what is happening in lev yam should be very well
advertised and shown."* · *"google ads needs to be very well defined."* · *"all social platform should
be connected and measured with claude ability to manage — the goal is to be visible in all the social
networks."* · *"AI search is extremely important."* · *"complete strategy and executions to promote lev
yam as a stand alone venue for people to rent and use."* On the stories, at the completeness pass:
*"the stories should be defined as part of the new roadmap — I want to rethink about it this
initiative."*

## Decision

### The mandate — in order; the number is the rank

The roadmap calls these lines **steps**: a *block* is a `## ` section of `ROADMAP.md` (its Blocks rule).

| # | Step | Outcome it moves |
|---|---|---|
| 0 | **Close the quarter** (by 2026-12-16) — this review's docs PR; #220; item 1's close-out; a `retired:` state for content records, the 15 unposted pieces retired (17 records, 2 posted) and the cadence target paused; #218's lint warnings paid down; 1a's outcome check; the local-only work pushed | a clean board |
| 1 | **Hygiene** (from 2026-12-14, done in the first days of January at the latest) — [ADR 0080](0080-early-review-architecture-invariants-hold-one-rolling-refresh-pr-hygiene-block.md) §3 and [ADR 0079](0079-observability-home-retired-ga4-takes-the-events-deferred-items-into-the-hygiene-block.md) | debt paid, nothing expiring |
| 2 | **Community tiers — the design** — three tiers, all in the platform: tier 1 followers (marketing; a very easy sign-in), tier 2 deeper involvement, tier 3 community leaders (the Create circle, earlier than planned); the post-payment link checks the customer's tier and shows the next step; resolves the conflict below; **its outcome may reorder the steps after it** | a designed ladder the rest of the roadmap is re-checked against |
| 3 | **Stories, rethought** — the story pages as an initiative of their own: what they are for, their pace, whether they continue; its kickoff settles the open outcome check | a stories plan the owner can keep |
| 4 | **Auto-publishing + daily Instagram stories** — the 1b draft (plan + ADR 0077 on the branch `social-publishing-draft`, Gate 1 open): owner-approved pieces published by a fixed job, then approved comment replies; plus a daily story card advertising upcoming initiatives built from the יוזמות feed, the five built reels unblocked, and the Arabic sign-off rule | approved pieces out on time; initiatives advertised daily |
| 5 | **Every channel connected and measured** — Google Business connected and its loop (incl. `AggregateRating` on the site), the channel-profile fixes, UTM on every owned link, Instagram / Facebook numbers, the marketing report covering every channel | visible and measured on every network |
| 6 | **AI search** — the same facts everywhere, `facts.txt` / `llms.txt`, answer-first FAQ, the AI-citation check; the search half of the old item 3; backlinks | citations and referrals from AI answers; local-pack impressions |
| 7 | **The 2027 milestones** — a session with the owner, right after step 6: the year's milestones, the order of whatever moved to March, the unpicked candidates, the internal bookings half | a year plan |
| 8 | **Venue rental — a stand-alone subject** — its own strategy, offer (no prices in the repo) and marketing, distinct from business events | rental inquiries |
| 9 | **Google Ads programme** — the paid path proven end to end first (the old item 8's prerequisite), then defined campaigns | cost per WhatsApp conversation |

### Rules that bind it

- **The order is the rank.** Whatever is not reached by 2027-02-28 moves to March and is ordered at step 7's
  session; nothing jumps ahead.
- Steps 2, 3, 4, 5, 6, 8 and 9 are each their own initiative through `feature-spec`, with an Outcome metric and
  a check date (ADR 0019); one spec per session. Steps 0, 1 and 7 are not initiatives.
- **The weekly content pack is paused** until step 4 is live; then the Sunday session becomes approving
  what goes out. No new pack is drafted meanwhile, and the cadence target is paused with it.
- **Where the old mandate's open items went:** 3 Search & AI visibility → step 6 · 3a channel profiles and 5 the
  Google Business loop → step 5 · 6 backlinks → step 6 · 7 connect social + GBP → steps 4 and 5 · 8 paid test →
  step 9 · 1b social publishing → step 4 · 4 stories and its three sub-items → step 3 · the video follow-ups and
  the built reels → step 4 · item 1a's follow-ups stay ordinary items. Items 1 and 4 stay unticked in the closed
  block until their plans carry a close-out (item 1's is step-0 work).

### Decided at the completeness pass (the same day)

- **The five built reels and the Arabic sign-off rule belong to step 4.** The 1b draft left "unblocking the
  reels" with item 1, which this ADR closes; the first draft of this ADR put the Arabic question in the tiers
  design without the owner's decision. The owner placed both in step 4's kickoff.
- **Open question for step 4's kickoff:** the owner's "what is happening in lev yam should be very well
  advertised and shown" against [ADR 0058](0058-initiatives-stand-alone-cost-booking-fields-section-named-yozmot.md)'s
  "the homepage shows no initiatives". Not decided here; ADR 0058 stands until then.
- **Open question for step 5's kickoff:** which networks "all the social networks" means beyond Instagram,
  Facebook, Google Business and WhatsApp.

### The open conflict

A very easy tier-1 sign-in contradicts VISION's "membership starts by invitation from the team" (held
by [ADR 0078](0078-early-review-2026-12-vision-holds-where-we-are-today-rewritten.md)), the platform's
security setting (`disable_signup` is true on both tiers), and the roadmap's own Phase 3 ("created by team
invitation only") and Phase 6 ("open the membership door") lines. The owner chose to resolve it **in step 2,
with its own ADR** — for example, a self sign-in that grants only the follower role while higher tiers
stay by invitation. Until then VISION and the sign-up setting do not change.

## Consequences

- ADR 0072's November output targets (ten reels, a story pair a week) are closed, unmet.
- ADR 0046's positioning line ("focus on private and business events") was not revisited at this review and
  carries on; step 8 adds venue rental as its own subject beside it, and step 7's session may revisit it.
- "Mandate item N" in a skill, plan or ADR written before this date means the Q4 number; the roadmap's closed
  block carries the mapping. The marketing-report skill's two such references are renamed in step 1.
- The roadmap's "Phase 2 — bookings & events" internal half was waiting for the 2027-01-01 review; it is
  placed at step 7's session instead.
- The 2027-01-01 quarterly review becomes a short check of this mandate's progress; the next full
  review is due 2027-04-01 and takes in step 7's milestones.
