# 0083 — A customer reaches one quote through a private link: its own surface at `/quote/`, access by capability through one Edge Function, nothing granted to `anon`, no analytics on the page

- **Date:** 2026-12-10 (amended 2026-12-17)
- **Status:** accepted — the platform's first customer-facing surface. Adds a principal
  `docs/ARCHITECTURE.md` §2 did not describe (a link holder); uses `docs/MODULE-TEMPLATE.md` §1's
  function-scoped `service_role` exception (the third precedent, after `01_passkeys.sql` and
  `00_core.sql`); a stated exception to the WhatsApp-click fan-out of
  [0006](0006-ga4-carries-whatsapp-click-tier-separation-console-side.md); leaves sign-up
  untouched — the tier-1 sign-in conflict stays with the community-tiers design
  ([0081](0081-dec-2026-feb-2027-mandate-hands-off-the-loop-community-tiers-first.md))
- **Decided by:** owner + Claude Code (kickoff alignment)
- **Source:** the kickoff session, 2026-12-10; [plans/quotes-shared-document.md](../plans/quotes-shared-document.md)

## Context

The owner chose a **private link with no login** as the way a customer opens a quote. Until now:

- nothing on the platform is reachable by anyone outside staff — every policy checks a signed-in
  user's permission, and `rls_matrix.sql` asserts `anon` cannot read `quotes.quotes`;
- `/app` is internal by rule (`CLAUDE.md`), and a deep `/app/*` link is answered by `404.html`
  first, so a WhatsApp preview of such a link would read "page not found";
- the public pages load `js/vendor-tags.js` — a page that reused them would send its URL to Meta
  and Google;
- the roadmap's precedent for outsiders acting on data is "verification via an edge function …
  never a direct anon insert policy", and the first quotes plan deferred online signing as
  "public token links + an edge function" ([plans/quotes-module.md](../plans/quotes-module.md) §5).

## Decision

1. **Its own surface.** The customer page is a second Vite entry in `app-src/`, served at
   `levyam.com/quote/`. It never lives under `/app`; "/app is internal" stands unchanged.
2. **The token travels in the URL fragment.** The page keeps it in memory and sends it only in
   POST bodies, so it never reaches a server log, a Referer header or a preview crawler. The page
   carries `noindex`, `no-referrer` and a content-security policy by meta tag; it is not in the
   sitemap and has no `robots.txt` line, so the `noindex` tag can be read.
3. **No analytics on the page** — no `vendor-tags.js`, no `wa-track.js`. Its WhatsApp button is
   a plain link.
4. **One gateway.** An Edge Function, `quote-link`, is the only outside path. It calls
   `security definer` functions in the `quotes` schema that are granted to `service_role` only.
   `anon` and `authenticated` hold no grant on them, and the RLS matrix asserts it.
5. **The link is a capability, not an identity.** Whoever holds it can read that one quote,
   comment, approve and sign. The record keeps the typed name, the time, the IP address and the
   device. The owner can switch a link off or replace it, and an unknown, switched-off or replaced
   link all answer the same way.
6. **Rate limits, kept in the database,** per IP and per link — the first in the repo.
7. **Telemetry stays on the allow-list** ([0013](0013-platform-telemetry-separate-envs-allow-list-additive.md)):
   never the token, a name, an IP address or comment text.
8. **The link code imports nothing from the staff client** (`lib/supabase.ts`, `lib/auth.tsx`,
   `shell/`); a test enforces it.
9. **Customers get no account.** `disable_signup` and anonymous sign-ins stay as they are. Whether
   a customer ever signs in is decided by the community-tiers design, not here.

## Consequences

- `CLAUDE.md` (the surface table, the smoke list), `docs/ARCHITECTURE.md` §1 / §2 / §6b and
  `docs/MODULE-TEMPLATE.md` are amended in the PR where the surface first ships — a Tier A change.
- A forwarded link carries its power with it. Accepted for the first version; the record shows
  who typed what, from where.
- GitHub Pages cannot send response headers, so the page's protections are meta tags and a
  frame-bust script.
  Amendment 2026-12-17: the frame guard seals instead of busting — inside any frame the page opens
  no quote and shows the closed card; it never navigates the top window (a script that redirects
  the top frame can itself be abused, and `sandbox` can switch it off).
- The hard stop is deleting the function: with it gone there is no outside path to a quote.
