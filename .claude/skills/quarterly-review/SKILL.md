---
name: quarterly-review
description: >
  Orchestrate the quarterly vision + architecture review: assemble the evidence pack
  (close-out and outcome verdicts, weekly-report trends, monthly digests, analytics
  trajectory, ideas deferred upward, deferred decisions due), enforce the agenda — vision audit,
  architecture audit, deferred decisions, the one sanctioned divergent brainstorm LAST, converge — and write the outputs back (ADRs,
  VISION/ARCHITECTURE amendments, next-quarter priorities in ROADMAP.md). The human does the
  judgment; the skill does collation and agenda. Each review's output is the next quarter's
  mandate in ROADMAP.md (agenda step 5 below; the first, 2026-09-22, opened Phase 2 — ADR 0021, ADR 0046).
  Triggers: "quarterly review", "vision audit", "architecture
  audit", "evidence pack", "Q-review", "quarter planning".
metadata:
  version: '0.1.0'
---

# Quarterly review

Two halves, never mixed:

- **Evidence pack — agent-built, headless** (the `quarterly-prep` Action runs this half and
  opens `Quarterly review YYYY-Qn` with the pack and the agenda as a checklist). Spec:
  [evidence-pack.md](evidence-pack.md). When the roadmap's current block calls this run a progress
  check (its lead paragraph), the pack is the short check instead — steps and dates, outcome checks,
  conflicts, deferred decisions, the next review's date — and there is no agenda.
- **The review session — human at its core.** 2–3 hours of the owner's judgment on the pack;
  the skill only enforces the agenda and records outcomes. **Never run unattended.**

## Agenda (in this order — dreaming happens on top of evidence, not before it)

1. **Vision audit** — walk `docs/VISION.md` claim by claim with
   [vision-audit.md](vision-audit.md). Verdict per principle: **hold / amend / retire**. Every
   amendment is an ADR; an explicit "no change" is a recorded outcome (an ADR too), not a
   skipped step.
2. **Architecture audit** — walk `docs/ARCHITECTURE.md` invariants against everything
   shipped this quarter with [architecture-audit.md](architecture-audit.md): tech-debt
   inventory, the quarterly security checklist (permanent home of the
   `@simplewebauthn/server` Deno gap), the capacity question ("what breaks at 5× usage?"),
   the **ceremony audit** (are gate + tiers still proportionate? has trust earned a tier
   adjustment? — read the Harness-health trend). Observability: its newest ADR's **Status** line
   says where it stands; a deferral due at this review is decided in step 3.
3. **Deferred decisions** — the standing queue: every ADR whose **Status** line says
   `deferred — <this review>`. Each gets a decision this session, or an explicit,
   dated re-deferral with a reason; silently carrying one to the next quarter is how a
   deferral becomes an evasion. Decide these *after* the audits (they are usually what the
   audits inform) and *before* the brainstorm (they constrain what is worth dreaming about).
   Every outcome is an ADR, including "defer again".
4. **Sanctioned divergent brainstorm** — last. 30 minutes, no evaluation while diverging;
   inputs are the audits' findings and the ideas deferred upward from `docs/ideas.md`.
   Output: candidates for next quarter, each with the outcome it would move.
5. **Converge** — the owner picks. Outputs, written the same day:
   - ADRs for every amendment and every explicit no-change (`docs/decisions/`).
   - `docs/VISION.md` / `docs/ARCHITECTURE.md` edits where amended.
   - **Next-quarter priorities into `docs/ROADMAP.md`** — this is the mandate (the first
     review's was the Phase 2 mandate, ADR 0046).
   - A dated `## Close-out` on the review's own plan/issue with the alignment verdict.

## Rules
- The pack is assembled from files and commands (`weekly-review` reports, plan close-outs,
  `docs/ideas.md`, `.reports/analytics.json`) — never from memory.
- Nothing in the pack is a decision. The skill proposes wording for ADRs only after the
  owner has decided.
- A finding that contradicts a core bet does not wait for the quarter — that is the
  queue-jumper, raised the day it is found.
