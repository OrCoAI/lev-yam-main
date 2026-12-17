# 0089 — The roadmap board runs as a read-only parallel track beside the mandate; step 0's last two lines move out

- **Date:** 2026-12-17
- **Status:** accepted
- **Decided by:** owner (2026-12-17, by closed questions, in the session that built the board)
- **Source:** the owner's request for "a clear clean UI" of the roadmap and the work in progress, raised at
  `session-start`; the conflict rule applied to it (CLAUDE.md)

## Context

The owner asked for a page that always shows the current roadmap and the work running in the project, as an
admin-only module of `/app`, with edits made there taking effect on the roadmap. Two conflicts were raised first:
it is not a step of the Dec–Feb mandate ([0087](0087-mandate-finalized-everything-by-2027-02-28-dated-overlapping-calendar-tier-1-built.md);
the queue-jumper rule), and `docs/ROADMAP.md` is the single tracker (ARCHITECTURE invariant 8), so a second place
that also edits it would split the record. Separately, step 0 (close the quarter) was down to two lines that are not
step 0's to finish: the owner's Google Business Profile API request, which step 5 consumes on 2027-01-24, and the
quotes kickoff PR #222, which its own session rebases and merges.

## Decision

1. **A prototype now, outside `/app`:** a private claude.ai page, read-only, refreshed by a snapshot a session
   pushes. Its generator reads `origin/main` and GitHub only — public repo data, never the Drive fence, never a
   local-only branch.
2. **`docs/ROADMAP.md` stays the single tracker.** The board reads it and never writes it; a change the owner wants
   to see on the board is made in the file and reaches the board at its next snapshot.
3. **It is a parallel track,** like the quotes track: a lane beside the mandate with no rank in it — the mandate's
   steps go first when both need the owner.
4. **The `/app` module and editing from the page are parked** in `docs/ideas.md` for the January monthly batch.
5. **Step 0's last two lines move out:** the Google Business Profile request becomes a line of step 5, and #222
   belongs to the quotes track. Step 0 has no open line left and is ticked at its run sheet's close-out.
6. **Step 0 closes before its last done-when** (owner, 2026-12-17, the same session): the close-out is written and the
   step ticked on 2026-12-17, three days before the Sunday report of 2026-12-20 can show that the pause flags are
   gone. That check moves to step 1 as a line to watch.

## Consequences

- The board shows a "running in parallel" panel read from the roadmap's parallel-track sections.
- Refreshing the board is a manual step of a session. Wiring it into `session-start` or a session's close would
  make that skill write; that is a Tier-A change to the leash and needs its own ADR.
- When #222 is rebased, its quotes section lands next to the roadmap's new board section, just above "Parked until a
  trigger"; the two lanes stay separate sections.
