# Lev Yam — Product Vision

> לב ים is a social business in the Jisr az-Zarqa fishing village. Its base is the
> **community** — people who have the power to create their own ideas and bring them to life.
> The app exists to serve that: **in one hand, see what's happening; in the other, create
> your own work.**

## The dream

One platform — simply **Lev Yam**, no sub-brand — that serves three circles of people:

| Circle | Who | What the app gives them |
|---|---|---|
| **Operate** | Staff & managers | Run the venue: POS, bookings, shifts, inventory, finance, dashboards |
| **Create** | Community members | Propose initiatives, run them (team, events, tasks, budget), see their impact |
| **Join** | Guests & the village | Book a table, join an event, order from the menu, become part of the community |

These are not three apps. They are one platform with one identity system, where **roles decide
what each person sees and can do** — a guest today can become a community member tomorrow and
a venue creator the day after, without ever switching apps.

Membership starts **by invitation from the team** — intimate, controlled growth with people we
know. Over time the door opens wider (a request → approve flow from the public site), but that
is a later decision, not a launch requirement.

## Principles

1. **Community as creators, not consumers.** The platform's highest purpose is letting
   members bring their own ideas to life. Creation flows (**propose → approve → run**) are
   first-class, not admin afterthoughts. An initiative is a generic container for *any*
   dream — a fishing trip, a workshop, a festival, a village tour — the platform never
   hardcodes what a dream is allowed to look like.
2. **Everything is a module.** The platform is a container — role → module → action
   permissions, one schema per module, one folder per module. New capabilities (including
   member initiatives) plug in; they don't require rebuilding the core. Flexibility is the
   architecture, not a feature.
3. **One login, roles decide.** A single account per person; RBAC (enforced by Postgres RLS,
   mirrored in the UI) determines everything else. Never rely on UI gating alone.
4. **Public by default.** "See what's happening" — the shared feed/calendar of venue life and
   community initiatives — lives openly on levyam.com so the whole village and its visitors
   see the energy. Items can be marked internal; hiding is the exception, not the rule.
5. **Bilingual everywhere, from day one.** Hebrew + Levantine Arabic (RTL) inside the
   platform and on public pages alike — built into the first module, never retrofitted.
   Mobile-first: staff and members use phones during real work.
6. **Real ventures, real numbers — tightly guarded.** Initiatives track actual budgets and
   expenses through the finance module from day one, but *who sees the money* is strictly
   controlled: per-initiative access (its leads + finance permission holders), not
   platform-wide visibility.
7. **Evolution, not revolution.** The marketing site, `pos.html`, and live operations keep
   working while their replacements are built. Cut-over only after parity is proven on real
   service days.

## Where we are today (December 2026 — rewritten at the early quarterly review, [ADR 0078](decisions/0078-early-review-2026-12-vision-holds-where-we-are-today-rewritten.md))

- **Live, public:** levyam.com (HE/AR) led by business events, with the business page at
  `/business/` (2026-11-25); **יוזמות / مبادرات** at `/happening/` — the community's initiatives,
  published from `/app/events`, and this quarter's strongest landing pages; five `/stories/` pairs;
  `facts.txt` / `llms.txt`. Conversion is measured by GA4 + Meta on the WhatsApp CTA; Search Console
  and a Sunday marketing report read the numbers every week.
- **Live, platform `/app`:** one shell, Supabase auth + passkeys, role → module → action RBAC enforced
  in Postgres, five modules — Users, Finance, Quotes, POS and יוזמות (staff publish initiatives).
  Invariants held through the quarter (prod grant audit: 0 drift).
- **Built, not yet working as intended:** the content system (Drive fence, media script, weekly pack)
  and the Remotion video pipeline. They draft well; the posting step — the owner's hands — is where
  pieces stop: in November no reel and 2 of 17 drafted pieces were recorded as posted (Instagram shows two reels
  the records do not — what does go out is not always recorded).
- **Not live:** Google Business is not connected; no member of the community has an account, so the
  Create circle is empty; bookings still live in WhatsApp; the Dynatrace observability home is retired
  ([ADR 0079](decisions/0079-observability-home-retired-ga4-takes-the-events-deferred-items-into-the-hygiene-block.md)).
- **The months ahead (to 2027-02-28):** write down what the business is today and weigh the work by it, design the
  three community tiers, connect and measure every channel, be found in AI search, then rebuild the website and take
  the posting out of the owner's hands ([ADR 0102](decisions/0102-mandate-replanned-business-plan-first-website-rebuild-in-stories-paused.md)).

The path from here to the dream is [ROADMAP.md](ROADMAP.md).
