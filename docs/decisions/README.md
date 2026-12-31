# Decision log (ADRs)

Every dated decision that governs how this repo is built lives here as one file, append-only,
numbered in the order the decisions were made: `NNNN-<slug>.md`. `CLAUDE.md` keeps the rule
and links here for the reasoning; the reasoning is never repeated inline. Extracted from
`CLAUDE.md`, `docs/ARCHITECTURE.md`, the plan files and workflow comments on 2026-09-09
(work-order item G2, [plans/lev-yam-gap-analysis-work-order.md](../plans/lev-yam-gap-analysis-work-order.md)).

**The standing rule:** every "actually, let's do X instead" becomes an ADR **the same day** it
is decided — during kickoff (record the alignment answers that change a rule) and at close-out
(record what was decided along the way). A decision that only lives in a chat, a commit
message, or a plan's prose is the one that gets violated next session.

## Format

```
# NNNN — <title>

- **Date:** YYYY-MM-DD
- **Status:** accepted | superseded by NNNN | amends NNNN
- **Decided by:** owner | owner + Claude Code (kickoff / close-out / review)
- **Source:** where the decision was originally recorded (file, section, PR)

## Context
## Decision
## Consequences
```

Keep the original rationale text where it exists — quote it, don't rewrite history. Per-feature
implementation choices stay in their plan files; an ADR is for a decision that changes how
*future* work is done.

## Index

<!-- one line per ADR, newest last -->
- [0001 — Bilingual (HE + Levantine Arabic) and mobile-first are platform requirements from Phase 1 on](0001-bilingual-and-mobile-first-platform-requirements.md) — 2026-07-09
- [0002 — Supabase PITR (paid tier) deferred until 20 signed contracts](0002-pitr-deferred-until-20-signed-contracts.md) — 2026-07-10
- [0003 — Docs-only diffs run the pre-commit gate inline (diff-class scaling)](0003-docs-only-diffs-run-gate-inline.md) — 2026-07-11
- [0004 — lev-yam-staging is a deliberate, permanent second Supabase project; dev and the verify gate never run against prod](0004-staging-is-a-permanent-second-supabase-project.md) — 2026-07-28 *(amended — see status)*
- [0005 — Prod schema state is verified by a live grant audit on every deploy, never assumed; prod joins the migration pipeline only behind named prerequisites](0005-prod-schema-verified-by-live-grant-audit.md) — 2026-08-05
- [0006 — GA4 carries the hand-written whatsapp_click event; tier separation for GA is console-side, not code-side](0006-ga4-carries-whatsapp-click-tier-separation-console-side.md) — 2026-08-11
- [0007 — A story page ships only when its Arabic twin exists (invariant 5 over a Hebrew-first content plan)](0007-story-page-ships-only-with-arabic-twin.md) — 2026-08-11
- [0008 — UI changes are confirmed on localhost before the pre-commit gate starts (step zero)](0008-ui-confirmed-on-localhost-before-gate.md) — 2026-08-11 *(amended — see status)*
- [0009 — 360px joins the default screenshot viewport set and every shot reports horizontal overflow](0009-360px-viewport-and-overflow-report.md) — 2026-08-12
- [0010 — /code-review high and /security-review run concurrently in the gate](0010-code-review-and-security-review-run-concurrently.md) — 2026-08-12
- [0011 — The verify project skill and scripts/verify/screenshot.mjs are the gate's harness; never hand-roll a Playwright/CDP script per session](0011-verify-skill-and-screenshot-harness-are-the-gate-tooling.md) — 2026-08-12
- [0012 — Staging verification is mandatory before merging to main; pushes to staging are pre-authorized](0012-staging-verification-mandatory-before-main.md) — 2026-08-12 *(amended — see status)*
- [0013 — Platform telemetry: two Dynatrace environments stay separate; span attributes are an allow-list; telemetry is additive and never load-bearing](0013-platform-telemetry-separate-envs-allow-list-additive.md) — 2026-08-12
- [0014 — The owner is exempt from the finance module-row guards, with every such edit recorded in finance.audit_log](0014-owner-exempt-from-finance-guards-with-audit-log.md) — 2026-08-12
- [0015 — Risk tiers A/B/C replace uniform triple sign-off](0015-risk-tiers-abc.md) — 2026-08-13 *(amended — see status)*
- [0016 — Extract dated decisions into an ADR log; slim CLAUDE.md](0016-decision-log-extraction.md) — 2026-08-13
- [0017 — Product-side skill set joins the engineering skills](0017-product-skill-set.md) — 2026-08-13 *(amended — see status)*
- [0018 — Automation layer: @claude action and scheduled review issues](0018-automation-layer.md) — 2026-08-13
- [0019 — Outcome metrics close the validation loop](0019-outcome-metrics-validation-loop.md) — 2026-08-13
- [0020 — Mechanical rails: branch protection, money-math tests, lint](0020-mechanical-rails.md) — 2026-08-13 *(amended — see status)*
- [0021 — Operating cadence; first quarterly review gates Phase 2](0021-operating-cadence-quarterly-gate.md) — 2026-08-13
- [0022 — Agent permissions allowlist; settings file is Tier A forever](0022-agent-permissions-allowlist.md) — 2026-08-13 *(amended — see status)*
- [0023 — Site Reliability Guardian supersedes hand-rolled deploy verification](0023-srg-deploy-verification.md) — 2026-08-13
- [0024 — Davis detector and SLO hardening to Jan-2026 guidance](0024-detector-slo-hardening.md) — 2026-08-13
- [0025 — OpenPipeline ingest-time masking as PII layer 2](0025-openpipeline-ingest-masking.md) — 2026-08-13
- [0026 — New RUM Experience frontends for both surfaces](0026-new-rum-experience-frontends.md) — 2026-08-13
- [0027 — Dev-loop and access hardening](0027-dev-loop-hardening.md) — 2026-08-13
- [0028 — Query hygiene codified as defaults, not constraints](0028-query-hygiene-codified.md) — 2026-08-13
- [0029 — Production observability home stays; no tenant migration](0029-observability-home-stays.md) — 2026-08-13 *(superseded)*
- [0030 — Bluebox-env write access is Claude Code's task](0030-bluebox-env-write-access.md) — 2026-08-13 *(amended — see status)*
- [0031 — Capability confirmation is in-flow before building SRG](0031-capability-confirmation-in-flow.md) — 2026-08-13 *(amended — see status)*
- [0032 — H9 (observability coverage) removed from the roadmap](0032-h9-observability-coverage-removed-from-roadmap.md) — 2026-08-26 *(superseded)*
- [0033 — Overpaying an expectation is allowed with a stated reason stamped into the entry note](0033-overpay-allowed-with-stated-reason.md) — 2026-08-26
- [0034 — Harness-engineering alignment](0034-harness-engineering-alignment.md) — 2026-09-09
- [0035 — H9 reinstated through the master execution plan; an "Operating system" roadmap block gates Phase 2](0035-h9-reinstated-operating-system-block.md) — 2026-09-09
- [0036 — Agent-instruction files are one "leash" class, all Tier A](0036-agent-instruction-files-are-the-leash.md) — 2026-09-09
- [0037 — ADR 0020's tooling assumptions corrected at kickoff: oxlint (TypeScript 7 blocks typescript-eslint) and the real money-math test target](0037-oxlint-while-typescript-7-blocks-eslint.md) — 2026-09-09
- [0038 — A new dedicated Dynatrace environment becomes the observability home; the sprint environment is gone](0038-new-dedicated-dynatrace-environment.md) — 2026-09-14
- [0039 — Dependabot auto-merge covers npm minor/patch only; majors and GitHub-Actions bumps keep a human](0039-dependabot-auto-merge-scope.md) — 2026-09-21 *(amended — see status)*
- [0040 — G5's outcome-metric field ships ahead of H9 Phase 5, carrying Phase 5's telemetry bullet with it](0040-g5-ships-ahead-of-h9-phase-5.md) — 2026-09-21
- [0041 — The observability home is deferred to the first quarterly review, and the plan stops waiting on it](0041-observability-home-deferred-to-first-quarterly-review.md) — 2026-09-21
- [0042 — The agent workflows authenticate with the owner's Claude subscription token, not API credits](0042-agent-workflows-run-on-the-subscription-token.md) — 2026-09-21
- [0043 — First quarterly review (2026-Q3): every vision principle and every architecture invariant holds; "Where we are today" rewritten](0043-q3-2026-review-vision-and-invariants-hold.md) — 2026-09-22
- [0044 — ADR 0040 confirmed; the Operating-system block closes on a reduced Part 4, and Phase 2 opens](0044-adr-0040-confirmed-and-part-4-reduced-closure.md) — 2026-09-22
- [0045 — The observability home is re-deferred to the 2027-01-01 quarterly review; the dated re-check list for that review](0045-observability-home-re-deferred-to-2027-01-review.md) — 2026-09-22
- [0046 — Phase 2 mandate for 2026-Q4: the marketing quarter — every effort goes to reaching the world, measured first](0046-q4-2026-mandate-marketing-quarter.md) — 2026-09-22 *(amended — see status)*
- [0047 — Initiative #1 measures with GA4 + Search Console only; Ahrefs/Semrush are a paid decision; traffic numbers may appear in the public weekly issue](0047-analytics-wiring-ga4-and-gsc-only-public-numbers.md) — 2026-09-22 *(amended — see status)*
- [0048 — The report agents hold no network write: they write a file and a deterministic step publishes it; every third-party action is SHA-pinned](0048-report-agents-hold-no-write-and-actions-are-sha-pinned.md) — 2026-09-22
- [0049 — Story chrome is generated, not copied; a story pair merges only complete](0049-story-chrome-is-generated-and-a-pair-merges-complete.md) — 2026-09-22
- [0050 — Story pages carry no links in the body text](0050-story-pages-carry-no-body-links.md) — 2026-09-23
- [0051 — A story video may autoplay muted once it scrolls into view](0051-story-video-may-autoplay-muted-when-in-view.md) — 2026-09-23
- [0052 — Stories: four pairs a week for the first month, then the owner sets the pace](0052-stories-four-pairs-a-week-for-the-first-month.md) — 2026-09-23
- [0053 — Story pages are narrative essays; researched village facts enter FACTS.md with sources first](0053-story-pages-are-narrative-essays-village-facts-sourced-in-facts.md) — 2026-09-24 *(amended — see status)*
- [0054 — "What's happening" shows the venue's public life, is published from /app, and refuses a public row without Arabic](0054-whats-happening-is-db-driven-public-life-bilingual-in-the-db.md) — 2026-09-25
- [0055 — A "What's happening" item's Arabic may be machine-drafted (Google) but is never published unreviewed](0055-whats-happening-arabic-may-be-machine-drafted-but-never-published-unreviewed.md) — 2026-09-28
- [0056 — A "What's happening" item is a generated static landing page, rebuilt when it is published, and built to be shared](0056-whats-happening-item-pages-are-generated-landing-pages-rebuilt-on-publish.md) — 2026-09-28
- [0057 — GA4 carries a second hand-written event, `share_click`, for the "What's happening" landing pages](0057-ga4-carries-share-click-for-happening-landing-pages.md) — 2026-09-28
- [0058 — An initiative's page stands alone (no story link), carries cost + booking as structured fields, and the section is named "יוזמות" / "مبادرات"](0058-initiatives-stand-alone-cost-booking-fields-section-named-yozmot.md) — 2026-09-29 *(amended — see status)*
- [0059 — Initiatives at scale: a paged hub, a small copy beside every photo, a light list read; the header stays the story pages' header](0059-initiatives-at-scale-paged-hub-small-photo-copies-light-list-read.md) — 2026-09-30
- [0060 — The staff module is named "יוזמות" / "مبادرات" too](0060-staff-module-named-yozmot-too.md) — 2026-09-30
- [0061 — Staging's schema is applied by hand like prod's; `supabase db push` is never run against either tier while neither records a migration history](0061-staging-schema-applied-by-hand-never-db-push.md) — 2026-09-30 *(amended — see status)*
- [0062 — Instruction files state rules, never present repo state; sessions open with `session-start`, which derives the board](0062-instruction-files-state-rules-never-state-sessions-open-with-session-start.md) — 2026-10-04
- [0063 — Every story page tells a village story no other page tells](0063-every-story-page-tells-a-village-story-no-other-page-tells.md) — 2026-10-05
- [0064 — Video is made with Remotion inside the repo; its guidelines are an agent instruction file, refreshed weekly by a research job that opens a PR the owner merges](0064-video-is-made-with-remotion-in-the-repo-guidelines-are-the-leash-refreshed-weekly-by-pr.md) — 2026-10-06
- [0065 — The roadmap keeps history as one line per item; the Q4 mandate's eleven open lines are merged into five](0065-roadmap-consolidated-q4-mandate-merged-to-five-lines.md) — 2026-10-07
- [0066 — The Q4 mandate gains items 16–18 and is put in the owner's order: content & media first, the paid test last](0066-q4-mandate-order-content-media-first-items-16-to-18.md) — 2026-10-07
- [0067 — The Q4 mandate is renumbered to match its order; old numbers stay readable through a mapping](0067-q4-mandate-renumbered-to-the-order.md) — 2026-10-07
- [0068 — The content system's home is the repo; Claude works in one fenced Drive area; no channel is in `publish` mode without its own ADR; the Cowork marketing engine is retired](0068-content-system-home-is-the-repo-one-fenced-drive-area-cowork-engine-retired.md) — 2026-10-08 *(amended — see status)*
- [0069 — Every published piece is built from media IDs and recorded back; the content records are additive, never load-bearing; one derivative script; consent has a scope; every public Arabic text is reader-signed](0069-every-published-piece-is-built-from-ids-and-recorded-content-records-additive-never-load-bearing.md) — 2026-10-08 *(amended — see status)*
- [0070 — The content themes are audiences, each tied to a service and one action; business first; the place is the setting of every post](0070-content-themes-are-audiences-business-first-the-place-is-the-setting-of-every-post.md) — 2026-10-14
- [0071 — Every pack carries designed versions: a fresh creative look each week, inside the brand](0071-every-pack-carries-designed-versions-a-fresh-creative-look-each-week-inside-the-brand.md) — 2026-10-28
- [0072 — November's content output: one idea cut for four channels, a daily Instagram photo, ten reels, a story pair a week](0072-november-content-output-one-idea-pack-ten-reels-a-story-pair-a-week.md) — 2026-11-04
- [0073 — The marketing report is its own Sunday issue; GitHub's notification is the email; the engineering weekly hands over its marketing sections](0073-the-marketing-report-is-its-own-sunday-issue-github-notification-is-the-email.md) — 2026-11-04
- [0075 — The site redesign enters the Q4 mandate as item 1a: business events lead, the business page lives at `/business/`, each page keeps its own look, one business strip on story and initiative pages](0075-site-redesign-business-first-two-looks-one-chrome-a-business-strip.md) — 2026-11-23
- [0076 — One shared site chrome, the business page's own dictionary and Dynatrace events, a committed map key, and a retired subdomain redirects from a repo of its own](0076-one-shared-site-chrome-business-page-events-map-key-and-retired-subdomains.md) — 2026-11-25
- [0078 — The early quarterly review (2026-12-10): the vision holds; "Where we are today" is rewritten; an earlier Create circle goes to the community-tiers design and the Arabic sign-off rule to auto-publishing's kickoff](0078-early-review-2026-12-vision-holds-where-we-are-today-rewritten.md) — 2026-12-10 *(amended — see status)*
- [0079 — The observability home is retired: the dead Dynatrace tag goes and the events worth keeping move to GA4; the other deferred items land in the hygiene step](0079-observability-home-retired-ga4-takes-the-events-deferred-items-into-the-hygiene-block.md) — 2026-12-10
- [0080 — The early review's architecture audit: the invariants hold; the video refresh keeps one rolling PR; the lint ratchet stands; the debt is paid in one hygiene step](0080-early-review-architecture-invariants-hold-one-rolling-refresh-pr-hygiene-block.md) — 2026-12-10
- [0081 — The mandate for 2026-12-10 → 2027-02-28: close the quarter, pay the debt, design the community tiers, rethink the stories, then take the owner's hands out of the loop; the year's milestones get their own session after AI search](0081-dec-2026-feb-2027-mandate-hands-off-the-loop-community-tiers-first.md) — 2026-12-10 *(amended — see status)*
- [0082 — The quotes revamp ("the shared quote") runs as a parallel track beside the Dec 2026 – Feb 2027 mandate](0082-quotes-shared-quote-runs-as-a-parallel-track-beside-the-dec-feb-mandate.md) — 2026-12-10
- [0083 — A customer reaches one quote through a private link: its own surface at `/quote/`, access by capability through one Edge Function, nothing granted to `anon`, no analytics on the page](0083-a-customer-reaches-one-quote-through-a-private-link-own-surface-capability-access-through-one-function.md) — 2026-12-10
- [0084 — A quote is agreed version by version; its contract is generated in the database; a link-signed contract's record is the row itself; a quote's expenses are posted once, in finance](0084-quotes-agreed-by-version-contract-generated-in-the-database-link-signed-record-is-the-row.md) — 2026-12-10
- [0085 — Dependabot's GitHub-Actions bumps auto-merge: minor and patch, CI green, the release at least seven days old; major versions wait for the owner](0085-github-actions-bumps-auto-merge-after-seven-days-majors-wait.md) — 2026-12-10
- [0086 — The roadmap's later phases are removed: the internal bookings half and Phases 3–6 leave the file; what follows the mandate is written at step 7's session](0086-roadmap-later-phases-removed-what-follows-the-mandate-is-written-at-step-7.md) — 2026-12-10
- [0087 — The mandate, finalized: everything finishes by 2027-02-28 on a dated, overlapping calendar; tier 1 is built in the window; the mandate goes before the quotes track; the milestones session is fixed; the Arabic rule moves to the stories' kickoff; prices leave the repo](0087-mandate-finalized-everything-by-2027-02-28-dated-overlapping-calendar-tier-1-built.md) — 2026-12-10
- [0088 — The POS menu prices are exempt from the "no prices in the repo" rule; the rule covers the venue's offer](0088-pos-menu-prices-are-exempt-from-the-no-prices-rule.md) — 2026-12-17
- [0089 — The roadmap board runs as a read-only parallel track beside the mandate; step 0's last two lines move out — the Google Business Profile request to step 5, #222 to the quotes track](0089-roadmap-board-is-a-read-only-parallel-track-step-0-last-lines-move-out.md) — 2026-12-17
- [0090 — The quotes track builds now, beside the mandate, not from March; the mandate's deadline and "mandate first" stand](0090-quotes-track-builds-now-beside-the-mandate-not-from-march.md) — 2026-12-17
- [0091 — A signed quote is paid in two recorded payments, deposit then balance, through the finance spine; every quote names its next step and whose turn it is; approvals in either order; four steps on the customer's page](0091-a-signed-quote-is-paid-in-two-recorded-payments-and-every-quote-names-its-next-step.md) — 2026-12-17
- [0092 — The site's Dynatrace-only events move to GA4; `whatsapp_click`'s `source` becomes `cta`](0092-the-dynatrace-only-site-events-move-to-ga4-whatsapp-click-source-becomes-cta.md) — 2026-12-20
- [0093 — Bluebox tracing is removed until the 2027-04-01 review; the platform runs without telemetry until then](0093-bluebox-tracing-removed-until-the-2027-04-01-review-the-platform-has-no-telemetry.md) — 2026-12-20
- [0094 — Credentials are rotated by exposure, not by calendar; the 2026-12-21 session rotated four and kept four on purpose](0094-credentials-are-rotated-by-exposure-not-by-calendar.md) — 2026-12-21
- [0095 — The rest of the shared quote ships as one PR, built in gated stages, with one owner check at the end; the link stays off in production until the community-tiers decision](0095-the-rest-of-the-shared-quote-ships-as-one-pr-one-owner-check-at-the-end.md) — 2026-12-21
- [0096 — The contract follows the quote on guests and cancellation; empty fees only warn; Lev Yam's approval needs the contracts permission](0096-the-contract-follows-the-quote-on-guests-and-cancellation-empty-fees-only-warn.md) — 2026-12-23
- [0097 — A contract can close with Lev Yam's signature alone, by the owner role only](0097-a-contract-can-close-with-lev-yams-signature-alone-owner-role-only.md) — 2026-12-23
- [0098 — Preparations leave the quotes module; a version is published only when something changed](0098-preparations-leave-the-quotes-module-a-version-needs-a-change.md) — 2026-12-24
- [0099 — A paid quote is closed by hand; a recorded payment can be corrected in one step](0099-a-paid-quote-is-closed-by-hand-and-a-recorded-payment-can-be-corrected.md) — 2026-12-24
- [0100 — A signed quote changes only by an owner-approved update, kept beside the contract; waiving the deposit goes the same way; a line can carry its own discount](0100-a-signed-quote-changes-only-by-an-owner-approved-update-kept-beside-the-contract.md) — 2026-12-25
- [0101 — Customer links stay on in production, for now, before the community-tiers decision](0101-customer-links-stay-on-in-production-before-the-community-tiers-decision.md) — 2026-12-25
- [0102 — The mandate is replanned: the business plan comes first and weighs the work, a website rebuild joins, the stories pause](0102-mandate-replanned-business-plan-first-website-rebuild-in-stories-paused.md) — 2026-12-31
- [0103 — Arize tracing of the owner's Claude Code sessions is dropped; it comes back only with an AI feature of our own](0103-arize-tracing-of-claude-code-is-dropped-back-only-with-an-ai-feature.md) — 2026-12-31
