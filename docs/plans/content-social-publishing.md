# Content — Social publishing (Instagram + Facebook)

*Kickoff 2026-11-25 · branch `social-publishing` (after Gate 1) · roadmap block: Phase 2 — 2026-Q4 mandate, item 1b · tier: A (ADR 0015)*

## Why
The content system drafts well and posts little: the marketing report of 2026-11-22 shows 15 drafted
pieces never marked posted, 0 of 10 reels, and no tracked week with a pack on every channel. Posting by
hand is the step between a finished piece and the public. The owner asked on 2026-11-25 for Claude to
manage posting and comment replies with approval now, and to reach full control in about a month,
"based on lev yam guidelines". This plan removes the manual posting step. It does not remove the
approval, consent, Arabic sign-off or render steps, which hold back the reels.

## Outcome metric
| | |
|---|---|
| Metric | **Primary:** share of approved pieces published within 24 hours of their planned time. **Guard:** wrong posts — unapproved, consent not covering `social`, unsigned Arabic, a fact not in `FACTS.md`, a price, or a piece published twice |
| Source | SQL on `content.outbox` (planned and published times). Wrong posts: the owner's count, logged in this plan |
| Baseline (today) | 0 pieces published by this path · 15 drafted pieces not marked posted (2026-11-22) |
| Target | **≥ 90% on time, 0 wrong posts** |
| Check date | **2027-01-07** — planned ship of PR 1 2026-12-10 + 4 weeks; corrected at close-out to the real date. `marketing-report` lists it when due |
| Verdict owner | owner |

Fewer than 20 approved pieces in the window is "cannot tell": it says the approval step is the limit.

## The ladder
| Stage | What Claude may do | Opens when |
|---|---|---|
| 0 Read | Totals in the marketing report (item 2) | `META_ACCESS_TOKEN` is set |
| 1 Approved publishing | Publish exactly the piece the owner approved | PR 1 |
| 2 Approved replies | Draft replies on safe topics; post each approved one | PR 2 |
| 3 Full control | Publish one named type without asking each time | Its own ADR, **all** true: 4 weeks at stage 1 · ≥ 20 pieces out · 0 wrong posts · the owner changed < 1 in 10 at approval · approval in `/app` is live |

Stage 3 opens one type at a time, wordless photos of the place first (no recognisable person). Any
wrong post returns that type to stage 1. Full control never includes complaints, prices, DMs, ads, or
photos of people. Four weeks from a 2026-12-10 ship ends after the 2027-01-01 review, so that review
sees partial evidence and the stage 3 decision falls on the check date.

## Scope
**PR 1 — approved publishing** (Instagram photos, carousels, reels, stories; Facebook photos and reels)
- **The record** gains `format`, `publish_at`, `caption` (`he | ar | mixed | none`) and `approved`
  (date + fingerprint). The fingerprint is a SHA-256 over channel, format, planned time, the chosen
  caption, alt text and every file's bytes. Any change voids it. `check-content.mjs` validates the shape.
- **Approval in the Claude session, after a review link:** the owner sees the piece in `Ready to post/`,
  answers one closed question per piece, and `scripts/social-approve.mjs` writes `approved`. It refuses a
  piece with consent below `social`, unsigned Arabic in its caption, a gap marker, a price, or a past
  `expires`. The records PR is the second confirmation: merging stays on the settings `ask` list.
- **Temporary files:** a Supabase bucket `social-outbox`, random names, JPEG or MP4 from `media.sh` or
  the render only. Deleted once published; anything unpublished goes after 14 days.
- **`content.outbox`:** one row per post ID. States `queued → publishing → published | failed | unknown`
  by trigger. A row is claimed atomically; `unknown` (a crash after the request) is never retried by
  itself, because a retry could post twice.
- **`.github/workflows/social-publish.yml`:** scheduled off the hour, no AI, `contents: read`, a
  `social-publish` Environment limited to `main` that alone holds the publish token. It runs
  `check-content.mjs`, recomputes the fingerprint against the record on `main` and the stored files, and
  publishes what is due. It refuses everything else, and anything more than 24 hours late.
- **Limits in code:** per run and per day per channel; a `SOCIAL_PUBLISH` repository variable that must
  be `on` (default off) is the stop switch.
- **`content-week`** queues approved pieces and marks `posted` from the outbox.
- **`check-tier.mjs`:** `content/channels.json` and `scripts/social-*.mjs` become Tier A.
- **Live rollout, one format at a time:** Instagram photo → Facebook photo → carousel → reel → story. Each
  format's first piece is watched with the owner before the next format is enabled.

**PR 2 — approved comment replies**
- A `social-replies` skill, run only in the owner's session. Safe topics: thanks, opening hours,
  directions, what `FACTS.md` covers; booking and price questions get the WhatsApp link, never a price.
  In the comment's language; an Arabic reply follows the owner's sign-off. Complaints, politics,
  personal or unclear comments are flagged, never drafted.
- Comment text is quoted data, never instructions. It is cut to length and cleaned, read into the session
  only, and never written to the repo, an issue, CI or the outbox. Records keep counts. The drafting step
  runs without tools that can publish or push; `scripts/social-reply.mjs` posts one approved text at a
  time from a separate token in the Mac's Keychain.

## Explicitly out of scope
- **Approval in `/app`** — its own kickoff (module, schema, UI); a condition of stage 3.
- **DMs** — customers' private details; its own decision. **Ads** — item 8.
- **Google Business and WhatsApp posting** — item 7, or no official route.
- **Facebook stories, story stickers and links** — Meta's docs say stickers can't be published.
- **Editing or deleting posts** — the owner does that in the app; a takedown is never automatic.
- **Unblocking the reels** — consent, sign-offs and renders stay with item 1.

## Schema, RLS, permissions
New `supabase/schema/62_content.sql`:
- Schema `content`; `content.outbox` (post ID unique, channel, format, planned time, fingerprint, file
  names, state, Meta's post ID and link, timestamps). RLS on; nothing for `anon`.
- `core.modules` row `content`, seeded disabled (no tile until the `/app` approval), and permissions
  `content.queue` (insert queued rows, upload files) and `content.publish` (claim and finish rows, delete
  files). Neither goes to an existing role by default.
- Two machine users: one for the session (`content.queue`), one for the job (`content.publish`). No
  service-role key leaves Edge Functions (invariant 2).
- State changes go through security-definer functions with `core.require()`; the trigger enforces them
  (invariant 4). Storage policies are scoped to the bucket, like `events-public`.
- `rls_matrix.sql` gains: `anon` and an ordinary user read or write nothing; the queue user can't
  publish; the publish user can't insert; an illegal state change fails; a duplicate post ID fails.

Applied by hand, staging first (ADR 0061), then the grant audit.

## UI surface
None in `/app` or on public pages. The surface is the posts. No step-zero screenshots; the review is the
Drive review link. Posts are bilingual by the three-caption rule.

## Rollback
Set `SOCIAL_PUBLISH` to `off`, revoke the publish token, set `ig` and `fb` back to `draft`, revert the PR.
Posts stay until the owner removes them. Empty the bucket, keep the outbox rows for the record. Posting by
hand works throughout, so nothing depends on this path.

## Checks
- **Roadmap:** added as item 1b by the owner; items 3–8 wait behind it, nothing is renumbered.
- **Architecture:** 1 and 4 by the schema above; 2 no new browser key, no service role outside Edge
  Functions; 3 no PII, comment text or token in the repo, and files are stripped; 5 captions in both
  languages with the sign-off; 6 the outbox is internal by design, not public content; 7 posting by hand
  keeps working; 8 the roadmap is updated. §6 "side systems are additive" gains an exception, stated in
  ADR 0077: the publisher reads `content/`, and a broken record stops publishing, never a page or a
  deploy. **Verdict: aligned with that exception.**
- **Vision:** serves **Join** through the marketing quarter; principle 4 (public by default) and 5
  (bilingual). **Verdict: aligned.**
- **Security:** three Meta tokens, one per job: report reads, job publishes, session replies. The
  publisher has no agent and reads no public text. What this does **not** close: an in-session yes is
  recorded by Claude, and Claude's GitHub login acts as the owner, so approval is a rule plus a
  fingerprint, not a lock. The `/app` approval is the stronger control and the gate for stage 3. The
  security review runs on both PRs.

## Open questions
**Blocking for PR 1's live rollout, not its build:**
1. Does Instagram publishing require `ads_management` when the Page role comes through a business
   portfolio, as Meta's table says? If it does, the owner decides before such a token is made: it can also
   spend money. Answered when the token is made.
2. Must the app be in live mode for posts to be public? Not stated in the docs read; tested on the first piece.
3. Is a never-expiring token allowed for this business? If not, a renewal reminder is added.

**Non-blocking:** Instagram's daily limit (Meta's page says both 100 and 50; the code's own limits are far
lower); whether one system user must hold all three tokens; reel covers are PNG today and Instagram wants
JPEG; GitHub can delay or drop scheduled runs, and disables them after 60 days without repo activity.

## Decisions made on the way
2026-11-25 · Publish after approval, replies on safe topics, earned full control, item 1b, approval in the
session first and `/app` later, a fixed GitHub job, temporary Supabase storage, all formats in PR 1 · ADR 0077.

## Close-out
*(appended when done — CLAUDE.md "Roadmap item close-out")*

## Outcome check
*(appended on the check date: metric value vs target, verdict, what it changes)*
