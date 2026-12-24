# Lev Yam Platform — Architecture Overview

How the app is built and why, through five lenses: **security**, **mobile-first**,
**easy login & permissions**, **scalability**, and **flexibility**. Companion to
[VISION.md](VISION.md) (why we build) and [ROADMAP.md](ROADMAP.md) (what's next).

## 1. The system at a glance

```
                        levyam.com  (GitHub Pages, static hosting, no server of ours)
        ┌───────────────────────────────┬──────────────────────────────────┐
        │  PUBLIC (no build, no login)  │  PLATFORM  /app  (login)         │
        │  index.html  marketing HE/AR  │  Vite + React 18 + TS SPA        │
        │  survey-june.html             │  shell: login/passkeys/launcher  │
        │  pos.html (until migrated)    │  modules: users, finance,        │
        │  + "What's happening" (Ph.2)  │    quotes → pos → bookings → …   │
        └───────────────┬───────────────┴───────────────┬──────────────────┘
                        │ anon key (public by design)    │ anon key + user JWT
                        ▼                                ▼
        ┌─────────────────────────────────────────────────────────────────┐
        │  SUPABASE: prod (lev-yam) + staging (lev-yam-staging)           │
        │  Auth (email+password, WebAuthn passkeys)                       │
        │  Postgres — one schema per module:                              │
        │    core (identity, RBAC) │ pos │ finance │ quotes │ bookings…   │
        │    RLS on every table — THE security boundary                   │
        │  Edge Functions (service-role lives ONLY here: passkey-verify…) │
        │  Storage (private buckets: signed contracts, signature)         │
        └─────────────────────────────────────────────────────────────────┘

        Deploy: push to main → GitHub Action builds app-src → bundles with
        static site → Pages (prod). Dev + the /verify gate run on a LOCAL Docker
        Supabase stack (or the staging tier) — never prod. main → prod only.
```

Two frontend surfaces, one backend, zero servers of our own. The public site stays
no-build HTML/CSS/JS forever (fast, unbreakable, editable in place); everything
interactive lives in the platform SPA. Supabase is the single backend: database, auth,
file storage, and the only place privileged code runs.

**A third, narrow surface: `/quote/`** ([ADR 0083](decisions/0083-a-customer-reaches-one-quote-through-a-private-link-own-surface-capability-access-through-one-function.md)).
A customer reaches one shared quote through a private link, with no login. It is its own build of
`app-src` (`vite.quote.config.ts`), served outside `/app`, and shares no code path with the staff
app: its module (`src/modules/quotes/link/`) may not import the Supabase client, the auth layer or
the shell, and a test enforces that. Its only backend is one Edge Function, `quote-link`; it never
holds a Supabase client or key.

## 2. Security

**The trust model in one sentence: the browser is untrusted, Postgres RLS is the law.**

- **The anon key is public by design.** It's shipped in every page. It grants nothing by
  itself — every table has Row Level Security, and every policy checks
  `core.has_permission('<module>.<action>')` (or ownership) against the *authenticated
  user's* JWT. UI checks (`RequirePermission`, `useCan`) are convenience mirrors only;
  removing them would change nothing about what a user can actually read or write.
- **The repo and the deployed site are public.** Therefore: no PII, no secrets, no
  customer data, no signatures in git — ever. That's why the quotes app must never be
  copied in (its data goes to Postgres/RLS + private Storage during migration, and its
  file backup lives in the separate **private** repo `OrCoAI/lev-yam-quotes`).
- **Privilege separation.** The service-role key exists only inside Supabase Edge
  Functions (e.g. `passkey-verify`) — never in the repo, never in the browser, never in
  `.env` files. CI's secrets are named in the workflows and each read only by
  the job that needs it: the Supabase URL + anon key (safe to leak), the deploy tokens
  (`SUPABASE_ACCESS_TOKEN` for the grant audit, `CLOUDFLARE_*` for staging), the report jobs'
  `CLAUDE_CODE_OAUTH_TOKEN`, the snapshot job's `GOOGLE_SA_KEY` / `META_ACCESS_TOKEN` / `GBP_CLIENT_ID` /
  `GBP_CLIENT_SECRET` / `GBP_REFRESH_TOKEN` (CLAUDE.md "Automations"), and `VIDEO_GUIDELINES_PAT`. None is a service-role key.
- **Sensitive artifacts get the strictest storage.** Signed contracts (legal documents)
  and the owner's signature go to private Storage buckets / permission-gated settings
  rows readable only via `quotes.settings`-class permissions. Money visibility follows
  the same rule: finance data is owner+manager only, and initiative budgets (Phase 3)
  get **per-initiative row-level grants** — finer than role→module→action, designed in
  RLS before any UI exists. The owner's signature as it stood at a signing, the customer's ID
  number and the signed file are in the signing record (`quotes.contract_signatures`, the
  `quotes-docs` bucket), read only with `quotes.contracts` **and** `quotes.view`. One known escape:
  a contract generated before the shared quote may hold the owner's signature in
  `contracts.content`, readable at `quotes.view` — keep that permission owner+manager-scoped.
- **Invariants live in the database, not in app code.** One contract per quote = UNIQUE
  FK. Signed = immutable = trigger, and "signed" needs its signing record. One-way date stamps =
  trigger. A buggy or malicious client cannot violate them. Where a table's rules are about *how* it
  changes, no client role writes it: `quotes.contracts`, versions, approvals, signatures, payments
  and expenses change through functions alone, and a quote takes direct writes only on the columns
  its screen edits (`73_quotes_lockdown.sql`; the pattern is in MODULE-TEMPLATE §1).
- **Auditability.** Signing captures who/when/IP/user-agent; tables carry timestamps;
  auth events live in Supabase Auth logs.
- **The quote link is a capability, not an identity.** Whoever holds the link sees that one
  quote and nothing else. The token travels in the URL fragment and in POST bodies only, `anon`
  is granted nothing on `quotes`, and one Edge Function is the only door (ADR 0083): it runs as
  `service_role`, which in this schema may run the `link_*` functions and nothing else (the RLS matrix
  and the grant audit both hold it to that). It is off everywhere at once with
  `quotes.settings.sharing_enabled`. **Accepted risk:** whoever holds the link can also act as the
  customer: write, approve and sign. What answers it is the record (name, ID number, time, address, device),
  and that the link can be replaced or switched off per quote. The page
  carries no analytics tag and a Content-Security-Policy written at build. Inside another site's
  frame it opens no quote and shows the closed card — it never navigates the top window.
- **What robots.txt is not.** `/app` and `pos.html` are excluded from crawlers, but
  that's etiquette, not security — the login + RLS are the actual gate. `/quote/` is deliberately
  **not** in `robots.txt`: it carries a `noindex` tag, and a crawler barred from the page could
  never read it and might list the bare address. The page itself holds no customer data — a
  quote loads only with the link's token, which lives in the URL fragment and is never sent to a
  crawler (ADR 0083).
- **Backups.** Code: git/GitHub. Data: Supabase automated backups (verify PITR tier as
  data grows). Legacy quotes app: the private backup repo.

## 3. Easy login & permissions

**Login philosophy: one tap for the people who use it daily.**

- **Passkeys first** (Face ID / Touch ID via WebAuthn, discoverable credentials — no
  email typing on login). Implemented with `@simplewebauthn`; the `passkey-verify` Edge
  Function verifies assertions and mints a session. Passkeys are per-origin (enrolled
  for levyam.com) and phishing-resistant — stronger *and* easier than passwords.
- **Email + password fallback** for first login, new devices, and recovery.
- **Sessions persist** (Supabase refresh tokens) — staff aren't re-authenticating every
  shift; opening `/app` on your phone just works.
- **Onboarding without the Supabase dashboard** (H5, 2026-07): a `users.manage` holder
  invites by email + role from the Users module; `admin-invite` (Edge Function, service
  role) calls `auth.admin.inviteUserByEmail` and assigns the role server-side via
  `core.admin_assign_role` — never a raw client insert, so the audit log still records
  who invited whom (the service-role client has no `auth.uid()` of its own; the function
  passes the verified caller's id through a `levyam.audit_actor` session GUC).
  Self-service password reset ("forgot password?" on Login) and the invite-acceptance
  link both land on the same `/app/reset-password` screen — both leave the browser with
  a fresh session from the email link, and both just need "set a password."
- **Planned:** per-user quick-PIN for the shared POS tablet (fast user switching
  mid-service), and extending team-invitation onboarding to community members (Phase 3 —
  invite-only at first, request→approve later, per the vision) once the `member` role
  lands.

**Permissions: role → module → action, one system for everything.**

- `core.roles` (owner / manager / staff / viewer — **member** joins in Phase 3) ×
  `core.permissions` (`'<module>.<action>'`) via `core.role_permissions`; users map in
  `core.user_roles`. The DB enforces via `core.has_permission()` inside RLS policies.
- The UI mirrors it: `core.my_permissions()` loads once into the auth context;
  `useCan(PERM.x)` / `RequirePermission` gate rendering; permission keys are constants
  in `lib/permissions.ts`, mirroring the SQL seeds.
- **The launcher is permission-driven data, not code:** `core.my_modules()` returns only
  the modules the signed-in user may see — a waiter, a manager, and (later) a community
  member open the same app and see different worlds.
- **Two extension points already designed for:** new roles are rows (adding `member`
  touches no auth code), and per-record access (initiative teams, initiative budgets)
  layers membership tables + RLS on top of the same model.

## 4. Mobile-first

The platform's real users hold phones (staff mid-service, members in the village), with
one tablet at the POS. Therefore:

- **Design for the phone screen first**; desktop is the enlargement, not the target.
  Big touch targets, one primary action per screen, thumb-reachable controls.
- **RTL is the default reality** — Hebrew and Arabic both. Layouts are RTL-native, and
  the i18n layer (Phase 1, first task) makes language a runtime switch, not a rebuild.
  Lesson already learned in production: native date inputs + RTL need explicit handling
  (see the POS mobile fixes in git history).
- **Fast on village networks:** static public site, self-hosted font subsets (no CDN
  calls), optimized images. The SPA code-splits per module (`React.lazy` per route) as
  modules accumulate, so the POS tablet doesn't download the finance module.
- **Verify on a phone before shipping** — localhost testing includes a mobile viewport
  pass (and real devices for anything touch-heavy like the POS).
- **Future options when needed, not before:** PWA installability (home-screen icon,
  offline shell) and an offline-tolerant POS queue are roadmap candidates once the POS
  module is inside the platform.

## 5. Scalability

Scale here means two different things, and the architecture answers both:

- **Load scale (easy):** a village venue produces hundreds of quotes and thousands of
  POS bills a year — trivial for Postgres. The static site is CDN-served by GitHub
  Pages. Supabase grows vertically (plan upgrade) long before any redesign is needed.
  Hot paths use RPCs (one round-trip) instead of chatty queries; indexes ride on the
  natural keys (quote_number, event dates, bill timestamps).
- **Surface-area scale (the real one):** the dream adds *modules*, not traffic. That's
  what the architecture optimizes for:
  - one Postgres schema per module → blast radius of a change is one schema;
  - one folder per module + one route + a `core.modules` row → the app shell never
    changes when a module lands;
  - permission seeds per module → RBAC grows by INSERT, not refactor;
  - the module template (Phase 1 deliverable) → "new module in ~1 hour" stays true.
- **Cost floor:** GitHub Pages is free, Supabase free tier carries the current load —
  the platform scales *down* gracefully too, which matters for a social business.
- **Known consolidation debt** (tracked, not urgent): the survey lives in a second
  Supabase project to be merged eventually (POS tables moved from `public` into their own
  `pos` schema at cut-over, 2026-07-14). End state: one *production* project,
  schema-per-module throughout. Note: `lev-yam-staging` is a **deliberate, permanent second
  project** (2026-07-28) — a prod mirror for pre-deploy testing, kept schema-synced by hand,
  file by file, exactly like prod (corrected 2026-09-30, [ADR 0061](decisions/0061-staging-schema-applied-by-hand-never-db-push.md):
  it has no migration history) — and is distinct from this survey-merge debt.

## 6. Flexibility — the architecture of the dream

The vision's hardest requirement — *"the community creates their own work, it must be
flexible"* — maps to specific structural choices:

- **Everything is a module** (code-level flexibility): capabilities plug into the shell
  via data (`core.modules`) + a folder + a route. Nothing about the shell assumes which
  modules exist.
- **Initiatives are data, not code** (community-level flexibility): a member's new dream
  becomes *rows* — an initiative record, its team, its events, its budget line — never a
  developer task. The initiative workspace is one generic UI serving infinitely many
  ideas; categories are illustrations, not enum values.
- **Document-shaped data is jsonb** (quote line items, agendas, prep checklists,
  contract clause snapshots): structure can evolve per-record without migrations, while
  lifecycle fields stay relational and constrained.
- **Owner-editable settings live in the DB** (default checklists, contract clauses,
  quote defaults): the team tunes the system from the app, without deployments.
- **Shared spines, not silos:** one events/calendar backbone that quotes, initiatives,
  and public pages all feed; one finance journal with provenance that every module posts
  into; one preparation model attached to events; one identity + permission system for
  staff, members, and guests; one visibility convention (public by default, `internal`
  opt-out) on every content table from its first migration. The full spine design —
  event projection, posting rules, expected money, business-day settlement, and the
  "database is the bus" integration rules — is
  [plans/cross-module-foundation.md](plans/cross-module-foundation.md).
- **Evolution, not revolution:** every migration runs the old tool and the new module
  side by side until parity is proven (quotes → then POS), so flexibility never costs
  operational continuity.
- **Side systems are additive, never load-bearing.** Anything that *observes* or *records*
  the live system — telemetry (§6b, [ADR 0013](decisions/0013-platform-telemetry-separate-envs-allow-list-additive.md)),
  the content records in `content/` and `brand/`
  ([ADR 0069](decisions/0069-every-published-piece-is-built-from-ids-and-recorded-content-records-additive-never-load-bearing.md) §5) —
  is never read by a page, a feed, a build or a request path. When it is missing or broken, the
  live system behaves exactly as without it; the failure surfaces loudly where it belongs (a log
  line, a red CI check), never as a failed request or a failed deploy. Reverting it changes
  nothing live. A side system that becomes load-bearing is an architecture change, decided as one.

## 6b. Observability

*Added 2026-08-12 with roadmap H8; rewritten 2026-12-20 when the platform's telemetry was removed
([ADR 0093](decisions/0093-bluebox-tracing-removed-until-the-2027-04-01-review-the-platform-has-no-telemetry.md)).*

**The public site is measured by GA4 alone** (with Meta's `Contact` on the WhatsApp click): one
sender, `js/wa-track.js`, and the events of [ADR 0092](decisions/0092-the-dynatrace-only-site-events-move-to-ga4-whatsapp-click-source-becomes-cta.md).
The Dynatrace RUM tag and its business events are gone (ADR 0079).

**The platform has no telemetry until the 2027-04-01 review.** The five Edge Functions
(`admin-invite`, `admin-user-ops`, `passkey-verify`, `rebuild-site`, `translate`) exported traces to
Bluebox from 2026-08-12 until step 1 of the Dec–Feb mandate removed the wrapper and its secrets. A
failing function is seen in Supabase's own function logs and by the person it fails for; the deploy
smoke checks and the grant audit are the remaining automated eyes. `app-src/` was never instrumented
and an ingest token must never reach a `VITE_*` variable.

**When telemetry returns, its rules return with it** ([ADR 0013](decisions/0013-platform-telemetry-separate-envs-allow-list-additive.md)):
invariant 3 applies to spans — an **allow-list** of attributes (action, step, permission key,
outcome, error class and a charset-restricted code, duration, HTTP method/status), never an email,
password, token, WebAuthn credential or any error message text, enforced in one wrapper rather than
by call-site discipline; and telemetry is **additive, never load-bearing** (§6, *Side systems*):
with no secrets the functions behave exactly as without it. The removed design is in git history
and [plans/bluebox-observability.md](plans/bluebox-observability.md).

**The quote link's function falls under the same allow-list** (ADR 0083 §7), and so do its logs today.
`quote-link` is called by people who are not staff, so nothing it emits ever carries the link's
token, a typed name, an ID number, an IP address, or any comment or change-request text — action,
step, outcome, error class and code, duration and HTTP status only. What the signing record keeps
(name, time, IP, device) lives in the database, never in telemetry or logs.

## 6c. Delivery rails

*Added 2026-09-09 with the operating-system block (work order G6.1 — the "process violation"
rule stopped being honor-system).*

- **`main` is branch-protected** (GitHub setting, applied 2026-09-09 through the API and
  confirmed by the owner): a pull request is required, the `build` job of `ci.yml` and the `tier`
  job of `tier.yml` must be green, direct pushes are rejected **for admins too**, force-pushes and deletion are disabled.
  No approval count is required — one-person org; review depth comes from the **risk tiers** in
  `CLAUDE.md` instead (declared per PR, floor-checked by `scripts/check-tier.mjs`, ADR 0015). Changing this setting is an owner action, recorded as an ADR.
- **`ci.yml` is the required check** on every PR: permission-mirror, migration-baseline and
  sitemap drift checks, then lint (oxlint, ratcheted), the money-math unit tests, typecheck + build;
  `deploy.yml` repeats lint + tests before the prod build (ADR 0037).
- **Staging is the pre-prod stop** for anything with a deployed surface (ADR 0012); `main`
  deploys straight to production with the grant audit gating the deploy (ADR 0005).
- **Decisions are logged, not remembered:** every dated rule has an ADR in `docs/decisions/`.
- **The marketing deploy reads the platform project at build time** *(added 2026-09-28,
  [ADR 0056](decisions/0056-whats-happening-item-pages-are-generated-landing-pages-rebuilt-on-publish.md)):*
  `scripts/gen-happening.mjs` fetches `events.feed` / `events.passed` as anon during
  `assemble-site.sh` and renders one landing page per public item; a feed failure fails the
  deploy on purpose. Two consequences: the platform's public views are now part of the
  marketing site's build contract (a column dropped from the feed is a deploy break, caught
  by CI's fixture render only if the fixture is updated with it), and a deploy can be
  *triggered* from the platform — the `rebuild-site` Edge Function dispatches the tier's
  workflow with a GitHub token scoped to Actions on this one repository. The token never
  reaches the browser, the workflow only rebuilds what the tier's branch already holds, and a
  dispatch on any other ref is stopped by the `github.ref` job guards and, for prod, by the
  `github-pages` environment's `main`-only branch policy. `main` stays branch-protected: nothing
  here can push.

## 7. Invariants — the rules that must never break

1. RLS on every table; UI gating is never the only gate.
2. Anon/publishable keys only in the browser and repo; service-role only in Edge Functions.
3. No PII, secrets, or signatures in this (public) repo — including generated documents.
4. Business invariants (uniqueness, immutability, one-way stamps) enforced in Postgres.
5. Both languages (HE + AR) for anything user-facing; RTL correct in both. This binds the public
   marketing site too, including `/stories/`: a story page ships only when its Arabic twin exists
   (confirmed 2026-08-11, over a content plan that proposed Hebrew-first phasing —
   [plans/content-engine-phase0.md](plans/content-engine-phase0.md)). Where the platform swaps
   text client-side, the public story pages use one URL per language plus `hreflang`; both
   satisfy this rule.
6. Public content tables carry a visibility flag; public means *chosen*, internal means *marked*.
7. Live tools (`pos.html`, the local quotes app) keep working until their module replacement
   proves parity in real use.
8. `docs/ROADMAP.md` is the single task tracker; update it every session.
