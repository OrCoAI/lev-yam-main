# 0081 — The mandate for 2026-12-10 → 2027-02-28: close the quarter, pay the debt, design the community tiers, then take the owner's hands out of the loop; the year's milestones get their own session after AI search

- **Date:** 2026-12-10
- **Status:** accepted — the mandate of the early quarterly review (agenda items 4–5), required by
  [0021](0021-operating-cadence-quarterly-gate.md); closes the Q4 mandate of [0046](0046-q4-2026-mandate-marketing-quarter.md)
  (as amended by 0065–0067, 0072, 0075); pauses the weekly pack of [0072](0072-november-content-output-one-idea-pack-ten-reels-a-story-pair-a-week.md);
  records an open conflict with VISION ("membership by invitation") for the community-tiers design to resolve
- **Decided by:** owner (early quarterly review, agenda items 4–5)
- **Source:** the review session, 2026-12-10 — the brainstorm (25 candidates, 8 of them the owner's)
  and the owner's converge picks; [plans/quarterly-review-2026-12-early.md](../plans/quarterly-review-2026-12-early.md)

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
yam as a stand alone venue for people to rent and use."*

## Decision

### The mandate — in order; the number is the rank

| # | Block | Outcome it moves |
|---|---|---|
| 0 | **Close the quarter** — this review's docs PR; merge #220; a `retired:` state for content records and the 17 unposted pieces retired; #218's lint warnings paid down | a clean board |
| 1 | **Hygiene** — [ADR 0080](0080-early-review-architecture-invariants-hold-one-rolling-refresh-pr-hygiene-block.md) §3 and [ADR 0079](0079-observability-home-retired-ga4-takes-the-events-deferred-items-into-the-hygiene-block.md); runs in the first days of January at the latest | debt paid, nothing expiring |
| 2 | **Community tiers — the design** — three tiers, all in the platform: tier 1 followers (marketing; a very easy sign-in), tier 2 deeper involvement, tier 3 community leaders; the post-payment link checks the customer's tier and shows the next step; resolves the conflict below; **its outcome may reorder the blocks after it** | a designed ladder the rest of the roadmap builds on |
| 3 | **Auto-publishing + daily Instagram stories** — item 1b (its plan, `content-social-publishing.md`, and ADR 0077 are drafted on an unmerged branch; Gate 1 still open), extended so a daily story card advertising upcoming initiatives is built from the יוזמות feed and approved in one step | posts out on time; initiatives advertised daily |
| 4 | **Every channel connected and measured** — Google Business connected and its weekly loop, Instagram / Facebook numbers, UTM on every owned link, the marketing report covering every channel, Claude able to manage them within the earned-control ladder | visible and measured on every network |
| 5 | **AI search** — the same facts everywhere, `facts.txt` / `llms.txt`, answer-first FAQ, the AI-citation check; the **stories decision** is made here, with the owner | citations and referrals from AI answers |
| 6 | **The 2027 milestones** — a session with the owner, right after block 5, that sets the year's milestones | a year plan |
| 7 | **Venue rental — a stand-alone subject** — its own strategy, offer (no prices in the repo) and marketing, distinct from business events | rental inquiries |
| 8 | **Google Ads programme** — the paid path proven end to end first (the old item 8's prerequisite), then defined campaigns | cost per WhatsApp conversation |

### Rules that bind it

- **The order is the rank.** Whatever is not reached by 2027-02-28 moves to March; nothing jumps ahead.
- Each building block is its own initiative through `feature-spec`, with an Outcome metric and a check
  date (ADR 0019); one spec per session.
- **The weekly content pack is paused** until block 3 is live; then the Sunday session becomes approving
  what goes out. No new pack is drafted meanwhile.
- **Out of the old mandate:** the backlink programme folds into block 5; the channel-profile fixes
  (old 3a) and the Google Business loop (old 5) into block 4; "connect social + GBP to Claude" (old 7)
  into blocks 3–4; CTA sharpening, content automation and the story scripts wait for block 5's stories
  decision; item 1a's follow-ups (the photo round, one chrome, one planner vocabulary, a 404 page) stay
  ordinary items.

### The open conflict

A very easy tier-1 sign-in contradicts VISION's "membership starts by invitation from the team" (held
by [ADR 0078](0078-early-review-2026-12-vision-holds-where-we-are-today-rewritten.md)) and the platform's
security setting (`disable_signup` is true on both tiers). The owner chose to resolve it **in block 2,
with its own ADR** — for example, a self sign-in that grants only the follower role while higher tiers
stay by invitation. Until then VISION and the sign-up setting do not change.

## Consequences

- ADR 0072's November output targets (ten reels, a story pair a week) are closed, unmet.
- ADR 0046's positioning line ("focus on private and business events") is not revisited here;
  block 7 adds venue rental as its own subject beside it.
- The 2027-01-01 quarterly review becomes a short check of this mandate's progress; the next full
  review is due 2027-04-01 and takes in block 6's milestones.
