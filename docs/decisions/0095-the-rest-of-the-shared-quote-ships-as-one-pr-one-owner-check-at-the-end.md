# 0095 — The rest of the shared quote ships as one PR, built in gated stages, with one owner check at the end

- **Date:** 2026-12-21
- **Status:** accepted — amends [0090](0090-quotes-track-builds-now-beside-the-mandate-not-from-march.md) · amended by [0101](0101-customer-links-stay-on-in-production-before-the-community-tiers-decision.md) (links are on in production)
  (decision 1's "one PR at a time, each through the full gate and staging" and decision 4's prerequisites)
  and, for this track only, the order of [0008](0008-ui-confirmed-on-localhost-before-gate.md) (the owner's
  localhost look) and of [0012](0012-staging-verification-mandatory-before-main.md) (one staging sign-off
  for the whole track); 0090's "mandate first" and the mandate's deadline stand
- **Number:** written as 0094 on the branch; renumbered 0095 on 2026-12-21, when `main` gave 0094 to the
  credentials decision. The branch's commits up to stage 1 say "ADR 0094" and mean this one.
- **Decided by:** owner (the session that finished PR 2's gate, 2026-12-21)
- **Source:** that session's closed questions; [plans/quotes-shared-document.md](../plans/quotes-shared-document.md)

## Context

The shared quote was approved as twelve PRs (0–11), one at a time, each Tier A with the owner's localhost
check and staging sign-off. PRs 0 and 1 are live. On 2026-12-21 PR 2 had passed every gate step and waited
for the owner's localhost look. On localhost he saw the old quote screen — PR 2 adds the saved lists and the
totals in the database, not the new screen — and asked: *"I want to complete the full work on one pr - can
you make an execution plan for it?"*

That contradicts the plan's build sequence and ADR 0090, so it was raised with its cost before any change:
nothing ships until all of it is done; one long click-list replaces ten short ones; a single review of a
diff that size would be weak; and production gets one large go-live. Five closed questions followed.

## Decision

1. **One PR carries everything that is left** — the old PRs 2 to 11. The owner's answer: *"Everything in
   one PR."* PR 2's finished work is that branch's first commit.
2. **One owner check, at the end** — *"One check at the end."* It is a localhost walk through the whole
   life of a quote, then one staging sign-off. No checkpoints on the way.
3. **The gate does not shrink; it moves.** The work is built in stages on one branch, one commit per
   stage, and every stage commit passes the full gate on its own diff (`/simplify`, `/code-review high` +
   `/security-review` as subagents, `/verify` with the RLS matrix). The owner's localhost look, which ADR
   0008 puts before each gate, happens once after the last stage; the whole branch is then reviewed again
   for what crosses stages, and anything the owner's check changes goes back through the gate. *The
   per-stage gate and the final whole-branch review are Claude's design, approved with the execution plan
   the same day.*
4. **The customer link is built now and stays off in production** until the community-tiers decision
   (mandate step 2) is written — *"Build now, link off on live."* `settings.sharing_enabled` is false on
   production; when the tiers ADR exists the link is re-checked against it, and a conflict is raised with
   the owner before sharing is switched on.
5. **Signing on the link goes live with the merge.** The plan held it for a lawyer's word on the drawn
   signature, on storing ID numbers and on the privacy line; the owner's answer: *"I already have the
   lawyer's word."* No separate switch is built for it.
6. **Old quotes become read-only in the new screen** — viewable and printable, with status, notes and the
   manual `paid` step as today; their lines and prices are no longer editable, and a change is a new quote.
   The old page and `defaults.ts` were deleted in stage 1, when the new screen took the route: a second
   editor kept "as a fallback" would have been unreachable code holding a second totals rule. The old A4
   design survives as the read-only `FlatSheet`.
7. **One rehearsal on staging, Claude's own,** after the first link stage: the schema so far, the function
   and the branch go to staging to learn early what only a real tier shows. It asks nothing of the owner
   but one tap on a link from his phone.

## Consequences

- The track's schema files are renumbered by dependency, since none but `62_` exists on any tier: `63`
  spine, `64` contract template, `65` share, `66` comments, `67` agreement, `68` signing, `71` money,
  `72` board (it reads everything before it), `73` lockdown.
- Production's go-live is one event at a quiet hour: files 62–72, the function, sharing confirmed off, the
  lockdown, the grant audit, then the merge. From `68` until the client's
  deploy the old page cannot save a signed quote, and from the lockdown it can save no quote's details or lines and
  no contract. The lockdown ships with a tested undo script, because a
  reverted client needs contracts writable again; every other file is additive.
- The weekly review sees one long-lived branch and no quotes PRs until the end; the plan file's stage
  table is where progress is read.
- The outcome metric's clock starts when sharing is switched on in production, not at the merge.
- ADR 0090's "about eleven rounds of the owner's localhost check and staging sign-off" becomes one round.
