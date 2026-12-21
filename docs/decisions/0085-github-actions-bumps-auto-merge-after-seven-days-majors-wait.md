# 0085 — Dependabot's GitHub-Actions bumps auto-merge: minor and patch, CI green, the release at least seven days old; major versions wait for the owner

- **Date:** 2026-12-10
- **Status:** accepted — amends [0039](0039-dependabot-auto-merge-scope.md) (GitHub-Actions bumps no longer
  "keep a human" for minor and patch); an exception inside [0015](0015-risk-tiers-abc.md)'s Tier A (a workflow
  change with no owner checkpoint, for this one class) and to [0012](0012-staging-verification-mandatory-before-main.md)'s
  staging verification. **In force since 2026-12-21**, when the workflow change of the mandate's step 1 merged
  ([#246](https://github.com/OrCoAI/lev-yam-main/pull/246))
- **Amended 2026-12-21** (the step-1 gate's security review): bumps of `anthropics/claude-code-action` wait for the
  owner at any version, like a major — it runs the report and `@claude` agents beside `CLAUDE_CODE_OAUTH_TOKEN` and
  the snapshot secrets, so a bad release there reaches the most. Every other action stays as decided. Also from
  the build: the Tier-A line is not written by the workflow but derived by `scripts/check-tier.mjs`, which declares A
  for a dependabot PR that touches only workflow files — one rule in the tier script instead of a PR-body edit by a
  job holding a write token
- **Decided by:** owner (early quarterly review, the completeness pass). Numbers 0082–0084 are held by the quotes
  kickoff decided the same day (PR #222), 0074 and 0077 by draft branches
- **Source:** the review session, 2026-12-10; the audit finding in [plans/quarterly-review-2026-12-early.md](../plans/quarterly-review-2026-12-early.md)

## Context

ADR 0039 left GitHub-Actions bumps to the owner: they change `.github/workflows/`, the path floor is
Tier A, and the owner writes the Tier line by hand. The architecture audit of 2026-12-10 found the
owner-review queue filled mostly by bot PRs; two such bumps were waiting that day (#216, #217). Asked
for the rule, the owner said: *"It should be pushed and merged automatically."*

That conflicts with ADR 0039 and with why Tier A exists for workflows: they hold the repo's tokens
(Claude, Supabase, Cloudflare, Meta, Google), actions are SHA-pinned ([ADR 0048](0048-report-agents-hold-no-write-and-actions-are-sha-pinned.md))
precisely so that a new release enters only through a reviewed bump, and an auto-merged bump of a
compromised release would reach those tokens unseen. The conflict was raised with the owner, who chose
the version with a delay.

## Decision

1. **Minor and patch GitHub-Actions bumps merge by themselves** once `build` and `tier` are green **and
   the release is at least seven days old.** Dependabot's `cooldown` holds the PR back for those days;
   a compromised or broken release is usually caught and pulled inside that window.
2. **Major versions still wait for the owner,** who writes the Tier line and merges.
3. **The workflow declares Tier A itself** on the PRs it will merge, so the tier check passes without a
   hand-written line; the declaration says the bump is covered by this ADR.
4. **SHA pinning stays** (ADR 0048): the bump moves the pin, the version stays in the trailing comment.

## Consequences

- The change lands in step 1 of the Dec–Feb mandate as one Tier-A PR: `.github/dependabot.yml`
  (`cooldown`), `dependabot-auto-merge.yml`, `scripts/check-tier.mjs` if the declaration needs it, and
  CLAUDE.md's "Risk tiers" and "Automations" paragraphs.
- A bump of `anthropics/claude-code-action` changes how the report and `@claude` jobs run; the acceptance
  test stays each caller's `workflow_dispatch` (CLAUDE.md "Automations"), and the Sunday reports are the
  first place a bad bump shows.
- #216 (`actions/setup-node` 7.1.0 → 7.2.0, released 2026-12-02) was merged on 2026-12-10 on the owner's
  instruction, with a hand-written Tier line. #217 (`anthropics/claude-code-action` → 1.0.296, released
  2026-12-05) reaches seven days on 2026-12-12.
