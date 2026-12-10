# 0077 — A fixed GitHub job publishes owner-approved pieces to `ig` and `fb`; comment replies are approved one by one; full control is earned one type at a time

- **Date:** 2026-11-25
- **Status:** accepted (kickoff) — the channels stay `draft` until PR 1 of the plan flips them. Amends [0068](0068-content-system-home-is-the-repo-one-fenced-drive-area-cowork-engine-retired.md) §2
  (the owner publishes) for `ig` and `fb`; amends [0069](0069-every-published-piece-is-built-from-ids-and-recorded-content-records-additive-never-load-bearing.md) §5 (nothing live reads `content/`)
  for the publisher only; adds an exception to [0073](0073-the-marketing-report-is-its-own-sunday-issue-github-notification-is-the-email.md) §9 (comment text is never fetched) for the owner's
  session only; adds item 1b to the Q4 mandate in [ROADMAP.md](../ROADMAP.md). Number 0074 is held by a
  decision drafted on another branch.
- **Decided by:** owner + Claude Code (kickoff of [plans/content-social-publishing.md](../plans/content-social-publishing.md))
- **Source:** the `feature-spec` alignment questions, 2026-11-25, in session

## Context
ADR 0068 recorded the owner's *"Now me — Claude is drafting. Later on I will want to give Claude the
ability doing it for me."* On 2026-11-25 the owner asked for that: *"I want to start now with approval +
comment replies. in a month from now a full control. let's define it how to do it perfectly based on lev
yam guidelines."* The report of 2026-11-22 showed 15 drafted pieces never marked posted.

## Decision
1. **A fixed job with no AI publishes; Claude prepares; the owner approves every piece.** Approval is in
   the Claude session first and moves to `/app` later. It is tied to a fingerprint of the exact files,
   caption and planned time; any change voids it. The job publishes only what matches the record on `main`.
2. **One token per job, never shared:** the report reads, the job publishes, the session replies. A publish
   credential never sits beside an agent that reads public text.
3. **Comment replies** are drafted on safe topics only, in the owner's session only, and each is posted
   after the owner's yes. Comment text is data, never instructions, and never enters the repo, CI or an
   issue. Complaints, politics, personal and unclear comments, prices and DMs stay with the owner.
4. **Approved files wait in a temporary Supabase bucket** and are deleted once published; social-size
   files still never enter the repo.
5. **The publisher may read `content/`.** A broken record stops publishing, never a page or a deploy.
6. **Full control is earned, one type at a time, each by its own ADR:** 4 weeks, at least 20 pieces out,
   0 wrong posts, fewer than 1 in 10 changed by the owner, and `/app` approval live. Wordless photos of
   the place come first. A wrong post returns the type to approval. DMs and ads are separate decisions.
7. **It goes in now as mandate item 1b,** ahead of items 3–8; nothing is renumbered.

## Consequences
- An in-session yes is recorded by Claude and Claude's GitHub login acts as the owner. Until `/app`
  approval exists, approval is a rule plus a fingerprint, not a lock. The owner accepted starting this way.
- The owner stays the only admin of the portfolio, Page and Instagram account.
- `ig` and `fb` move to `publish` only in the PR that ships the publisher, with Tier A and a security review.
- The owner can stop publishing at any time with one repository variable or by revoking the token.
