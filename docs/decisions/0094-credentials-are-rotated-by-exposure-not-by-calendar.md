# 0094 — Credentials are rotated by exposure, not by calendar; the 2026-12-21 session rotated four and kept four on purpose

- **Date:** 2026-12-21
- **Status:** accepted — amends [0079](0079-observability-home-retired-ga4-takes-the-events-deferred-items-into-the-hygiene-block.md)
  §3 (which listed every credential for rotation and `ANTHROPIC_API_KEY` for deletion)
- **Decided by:** owner (the credentials session of 2026-12-21, item by item)
- **Source:** [plans/hygiene-2026-12.md](../plans/hygiene-2026-12.md), the owner's action 2; the roadmap's Phase 2b
  step 1 line "The credentials session"

## Context

ADR 0079 §3 scheduled one credentials session in the hygiene step. It would regenerate or rotate every credential
the automations hold, delete the unused `ANTHROPIC_API_KEY` and read the expiries that were unknown. Going through
them one at a time, the owner asked of each "why rotate, it doesn't expire?" Three of them had no reason to
change beyond the calendar.

## Decision

**A credential is rotated when it expires soon, when it is broader than its job, or when a copy may have left
its two homes (the vendor and the GitHub secret). Otherwise it is kept, and why it was kept is written down.**

| Credential | Outcome | Why | Expires |
|---|---|---|---|
| `VIDEO_GUIDELINES_PAT` | renewed (fine-grained, `lev-yam-main` only, Contents + Pull requests write) | the old one was a 90-day token ending around 01-04 | never (owner's choice; the scope is narrow) |
| `CLAUDE_CODE_OAUTH_TOKEN` | regenerated (`claude setup-token`) | a year old by 2027-09 | about 2027-12-21 |
| `SUPABASE_ACCESS_TOKEN` | replaced; old legacy token revoked | it was account-wide. The new one is scoped to the two Lev Yam projects, **Database: Read + Auth: Read**, which is all the grant audit needs | never |
| Supabase CLI token (this Mac's keychain) | replaced; old one revoked | a prefix was printed in a session transcript on 2026-12-10 (ADR 0079) | never |
| `CLOUDFLARE_API_TOKEN` | **kept** | Pages read + write on one account; read only by `deploy-staging.yml`'s deploy step, which runs no agent | never |
| `GOOGLE_SA_KEY` | **kept** | the account holds Viewer on GA4 and Restricted on Search Console only; read only by the snapshot job, which runs no agent (ADR 0047) | never by default (Google keys don't expire unless an org policy says so); the Keys tab's *Expiration date* was not read in the session, and if it shows a date before 2027-04-01 the key is rotated |
| `META_ACCESS_TOKEN` | **kept** | a system-user Page token, read-only, set 2026-11-25; same snapshot job | never |
| `ANTHROPIC_API_KEY` | **kept, unused** | the owner wants it available. It bills per use, so it is never wired into anything without the owner being told it costs money and saying yes | — |
| `GITHUB_DISPATCH_TOKEN` (function secret) | read only | | **2027-09-30**: renew before |

Also confirmed:
- The break-glass owner account signs in on prod.
- Supabase usage is far inside the free tier: egress 0.04 GB of 5 GB, database 32 MB of 0.5 GB, storage 0.06 GB
  of 1 GB.
- Log ingestion billing starts in early 2027 (0.00 GB of 1 GB so far).

## Consequences

- No credential falls due before the 2027-04-01 review. `GITHUB_DISPATCH_TOKEN` (2027-09-30) and
  `CLAUDE_CODE_OAUTH_TOKEN` (about 2027-12) are the next dates, and the review that precedes each carries it.
- A token with no expiry is acceptable only while it is as narrow as its job. Widening one, or letting an agent's
  job read it, makes it due for rotation.
- A suspected leak of any of these rotates it at once, whatever this table says.
