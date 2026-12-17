# 0086 — The roadmap's later phases are removed: the internal bookings half and Phases 3–6 leave the file; what follows the mandate is written at step 7's session

- **Date:** 2026-12-10
- **Status:** accepted — amends [0081](0081-dec-2026-feb-2027-mandate-hands-off-the-loop-community-tiers-first.md)
  (the roadmap lines its "open conflict" cites are gone; the conflict itself stands; the internal bookings half stays
  placed at step 7's session, now without a block of its own)
- **Decided by:** owner (2026-12-10, after the early quarterly review, on being shown the complete roadmap)
- **Source:** the session of 2026-12-10; `docs/ROADMAP.md` as it stood at commit `ceab174`

## Context

Below the current mandate the roadmap carried five blocks written in July–September 2026, when the platform was
planned phase by phase: the internal half of "Phase 2 — bookings & events" (deferred by
[ADR 0046](0046-q4-2026-mandate-marketing-quarter.md), placed at step 7's session by ADR 0081), "Phase 3 — Community
creation", "Phase 4 — Open the doors", "Phase 5 — Deep operations" and "Phase 6 — Community & loyalty". 22 unticked
lines, none scheduled.

The early review the same day had already made two steps of the mandate the place where what comes after it is
decided. On step 2, the community-tiers design, the owner said: *"it will update the rest of the roadmap."* On
step 7: *"I want to have session after AI search to define the rest of the year"* milestones.

Shown the complete roadmap with an explanation of every item, the owner's instruction for the later-phases part was
one word: *"remove"*.

## Decision

1. **The five blocks leave `docs/ROADMAP.md`.** The file now ends at the current mandate, the parked-until-a-trigger
   list and the cross-cutting foundations.
2. **This ADR reschedules nothing and moves nothing.** What follows the mandate is written at step 7's session
   (ADR 0081), after step 2's design; whether a removed line returns is decided there.
3. **The vision is not amended.** The three circles and "membership starts by invitation from the team" stand as
   [ADR 0078](0078-early-review-2026-12-vision-holds-where-we-are-today-rewritten.md) held them. VISION still says
   the path to the dream is the roadmap; from today that path is written only as far as the mandate.
4. **The open conflict of ADR 0081 stands** — a very easy tier-1 sign-in against VISION and `disable_signup` —
   without the two roadmap lines that said the same (Phase 3 "created by team invitation only", Phase 6 "open the
   membership door"). Step 2 still resolves it with its own ADR.
5. **The internal bookings half stays where ADR 0081 put it:** placed at step 7's session. It no longer has a block.
6. **Older documents are not rewritten.** A "Phase 3" … "Phase 6" or "Phase 2 bookings" in a plan, an ADR or
   `docs/ARCHITECTURE.md` means the removed text, which stays in git history (last in the file at `ceab174`).

### What the removed blocks said

One line each, so the record does not depend on git archaeology:

- **Bookings & events, internal half** — a reservations table on the events spine, a day/week calendar with
  reservations, events management, confirmed quote events in the same calendar (prep checklists moved into
  `events.tasks`), and a "happening today" feed on the launcher.
- **Phase 3 — Community creation** — a member role by team invitation; an initiatives module (propose → approve →
  run) with a workspace per initiative; a budget tied to finance with per-initiative access; one activity feed; the
  first real members running one or two initiatives.
- **Phase 4 — Open the doors** — online booking from the site, event signup and tickets (the path is written in
  [plans/events-whats-happening.md](../plans/events-whats-happening.md), "Path to booking"), a QR menu, table
  ordering into the kitchen, and a notifications channel.
- **Phase 5 — Deep operations** — staff and shifts, inventory and suppliers, consolidated dashboards.
- **Phase 6 — Community & loyalty** — returning-guest recognition, a public request → approve door for membership,
  social-impact numbers on the marketing site.

## Consequences

- `docs/ROADMAP.md`: the blocks are cut; a header note says where they went; step 2's and step 7's lines no longer
  point at them.
- `docs/ARCHITECTURE.md` still names Phase 3 in three places (initiative budgets, team-invitation onboarding, the
  member role). They are read through point 6 and left as written; they describe the design the removed phase
  assumed, and step 2's design is where that assumption is next examined.
- `.claude/skills/quarterly-review/vision-audit.md` asks whether the membership door is due "earlier than Phase 6".
  It is a leash file (Tier A), so the rewording joins step 1's instruction-file hygiene rather than this docs PR.
- In the early review's record, three brainstorm candidates were filed against these blocks (7 and 11 "stay in
  Phase 4", 16 "Phase 2's internal half"). They are unpicked candidates, which step 7's session already places.
- The quotes parallel track (PR #222, still unmerged) edits the same file and rebases over this change too.
