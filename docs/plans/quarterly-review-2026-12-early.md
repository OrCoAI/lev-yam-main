# Quarterly review — early, 2026-12-10 (brought forward from 2027-01-01)

*Run with the owner in session on the [quarterly-review](../../.claude/skills/quarterly-review/SKILL.md) agenda,
after a cleanup of the board the owner asked for first. Window: 2026-09-22 → 2026-12-10. Outputs:
ADRs [0078](../decisions/0078-early-review-2026-12-vision-holds-where-we-are-today-rewritten.md)–[0081](../decisions/0081-dec-2026-feb-2027-mandate-hands-off-the-loop-community-tiers-first.md),
the VISION and ARCHITECTURE edits, and the new mandate in [ROADMAP.md](../ROADMAP.md) (Phase 2b).*

## Why early
The owner asked to "revamp the full roadmap — summary what we've done, what not, and recreate it". Rewriting
priorities is this review's job (ADR 0021), so it ran three weeks early. The 2027-01-01 run becomes a short check.

## Cleanup done before the review (2026-12-10)
- **Branches:** 39 merged GitHub branches, 20 local branches and 5 clean worktrees removed; every branch or
  worktree with unique or private work kept.
- **Open PRs 10 → 5:** the six stacked video-guidelines refreshes (#167–#215) folded into one PR, #220. W45's
  diff also looked like it removed the `reel:` field; that came from its older base and was not taken.
- **Outcome checks:** five of six overdue verdicts recorded in their plans the same day; stories left open.
- **Module logs:** two stale lines moved to Done (users on staging; POS menu-as-data PR 2).

## Evidence pack (summary — sources named)
1. **Delivery** — Q4 mandate: analytics wiring **worked**; public initiative pages **worked**; video pipeline,
   content & media foundation and the marketing report **did not**; stories open; site redesign shipped
   2026-11-25 (check 2026-12-16). Items 3, 3a, 5, 6, 7, 8 not started. Source: the plans' `## Outcome check`.
2. **Weekly trends** — the owner-review queue grew 0 → 9, mostly bot PRs; no PR merged 2026-11-26 → 12-10.
   Source: Weekly review issues #107–#213, Harness health.
3. **Monthly** — #208's queue-jumper: drafted 17, posted 2; 0 of 10 reels; cadence 0 of 3 weeks — the posting
   step is the bottleneck. Recurring signals: initiative pages outdraw social; ChatGPT referrals two months
   running; Google Business dark. Source: #162, #208.
4. **Analytics** — sessions 33–407 a week (peak in November on initiative pages), `whatsapp_click` ~26 a week on
   the 4-week average (9 in W49), Search Console ~30 clicks a week, average position 7. Source: marketing reports
   #174–#214. Dynatrace RUM and bizevents unavailable all quarter.
5. **Observability** — three monthly audits, all config-only (no live environment).
6. **Ideas deferred upward** — modules as MCP; lead → booking loop; December-season push; past clients and
   partners; named offers (`docs/ideas.md`).
7. **Open conflicts** — none at the start; one raised in converge (below).
8. **Deferred decisions due** — ADR 0045's seven items.

## Agenda outcomes
1. **Vision audit** — every principle holds; "Where we are today" rewritten; P5's Arabic sign-off and an earlier
   Create circle go to the community-tiers design. → [ADR 0078](../decisions/0078-early-review-2026-12-vision-holds-where-we-are-today-rewritten.md)
2. **Architecture audit** — the eight invariants hold (prod grant audit 0 drift; `disable_signup` true on both
   tiers, read live); the findings are process: bot PRs, the lint cap, unpaid debt, 18 PUBLIC-executable
   functions, the staging management-API login failing (`28P01`). The owner approved the quarter's three
   `.claude/settings.json` changes. → [ADR 0080](../decisions/0080-early-review-architecture-invariants-hold-one-rolling-refresh-pr-hygiene-block.md)
3. **Deferred decisions** — the observability home retired (GA4 takes the events worth keeping, Bluebox
   stays); the passkey bump, the credentials session and the skill evals go to the hygiene block.
   → [ADR 0079](../decisions/0079-observability-home-retired-ga4-takes-the-events-deferred-items-into-the-hygiene-block.md)
4. **Brainstorm** — 25 candidates: 17 from the evidence, 8 from the owner (daily Instagram stories for upcoming
   initiatives; a post-payment link into the community; three community tiers; "what's happening" advertised
   everywhere; Google Ads well defined; every social network connected, measured and managed; AI search;
   venue rental as a stand-alone subject).
5. **Converge** — the Dec 2026 – Feb 2027 mandate, in rank order: close the quarter · hygiene · community tiers
   design · auto-publishing + daily stories · every channel connected · AI search · the 2027 milestones session
   · venue rental · Google Ads. The weekly pack is paused until auto-publishing is live. The year's milestones
   are set in their own session after AI search. → [ADR 0081](../decisions/0081-dec-2026-feb-2027-mandate-hands-off-the-loop-community-tiers-first.md)

## Close-out
**2026-12-10.** Shipped: this review's outputs (ADRs 0078–0081, VISION "Where we are today", three ARCHITECTURE
corrections, the roadmap's new Phase 2b block, five outcome verdicts, two module-log fixes).

**Alignment verdict:** aligned with VISION and ARCHITECTURE, with **one open conflict recorded, not coded
around**: an easy tier-1 sign-in against VISION's "membership by invitation" and `disable_signup`. The owner
assigned it to block 2 (the community-tiers design), which resolves it with its own ADR; nothing changes
before then.

**Left out:** the 2027 milestones (their own session, block 6); ADR 0034's context graph (its trigger is met;
next monthly batch); the stories verdict (block 5).
