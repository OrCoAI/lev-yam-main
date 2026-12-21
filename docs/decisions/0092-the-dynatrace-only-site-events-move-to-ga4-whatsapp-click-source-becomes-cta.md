# 0092 — The site's Dynatrace-only events move to GA4; `whatsapp_click`'s `source` becomes `cta`

- **Date:** 2026-12-20
- **Status:** accepted — amends [0006](0006-ga4-carries-whatsapp-click-tier-separation-console-side.md) (GA4's
  hand-written events were `whatsapp_click` and, from [0057](0057-ga4-carries-share-click-for-happening-landing-pages.md),
  `share_click`; this adds the events below) and carries out the "name the events that move" line of
  [0079](0079-observability-home-retired-ga4-takes-the-events-deferred-items-into-the-hygiene-block.md)
- **Decided by:** owner (2026-12-20, by closed questions, in the session that planned step 1)
- **Source:** [plans/hygiene-2026-12.md](../plans/hygiene-2026-12.md), "Dynatrace out"; the inventory of the
  site's event calls taken that day

## Context

ADR 0079 retired the Dynatrace observability home and said the events worth keeping move to GA4. Taking the RUM tag
out of the public pages also ends every event that goes to Dynatrace alone. On 2026-12-20 those were: on the
homepage, `levyam.service_interest`, `levyam.contact_intent`, `levyam.language_switch`, `levyam.faq_open` and
`levyam.planner_step`; on `/business/`, `levyam.language_switch`, `levyam.planner.step`, `levyam.planner.select`,
`levyam.whatsapp.click` (the planner's payload on a WhatsApp click), `levyam.cta.click` and `levyam.pillar.toggle`.
Step 8 (venue rental) counts "rental inquiries" from the planner, and Arabic reach cannot be read without the
language switch. ADR 0006 makes every new hand-written GA4 event a decision, not a default.

Separately, GA4's `whatsapp_click` carries the site's own CTA id in a parameter named `source`. GA4 very likely reads
that name as the traffic source: the "service_week / (not set)" row two monthly reviews flagged (#162, #208) is a CTA
id. Steps 5 and 9 need clean sources.

## Decision

1. **All four groups move to GA4** (the owner picked every option offered):
   - `language_switch` — `from`, `to`, `page_slug` (homepage and `/business/`).
   - `planner_step` — `planner` (`home` | `business`), `from`, `to`, `via`, `page_slug`, and the homepage's `path`:
     one name for both planners, which until now used `planner_step` and `planner.step`. `planner_select` carries
     `/business/`'s selections (`group`, `option`, `selected`) — `option`, not Dynatrace's `value`, which GA4 reads
     as a monetary amount.
   - `contact_intent` — `intent`, `page_slug`; `service_interest` — `service`, `cta`, `page_slug`.
   - `faq_open` — the question's key, not its text; `cta_click` — `cta`, `target`; `pillar_toggle` — `pillar`,
     `action`, `via` (`head` | `more` a click, `nav` | `hash` an open the page made — added at the gate, so a
     forced open is never counted as a reader's toggle).
   Every one goes through `js/wa-track.js` (`LevYamTrack`), the one sender, with `lang` and `page_slug` as today;
   the homepage's `app.js` events keep a plain-`gtag` fallback for when `wa-track.js` failed to load.
2. **`levyam.whatsapp.click` on `/business/` is not carried over:** the same click already sends `whatsapp_click`,
   and the planner's state at that moment is recorded by `planner_step` / `planner_select`.
3. **`whatsapp_click`'s `source` parameter becomes `cta`** (`page_slug`, `cta`, `lang`). The value stays the CTA id;
   the HTML attribute `data-bizevent-source` that feeds it keeps its name, since it sits inside stamped chrome and
   generated pages and renaming it buys nothing. Meta's `content_name` keeps the same value.
4. **None of these is a key event.** `whatsapp_click` stays the one conversion. The owner registers the new
   parameters as event-scoped custom dimensions in the GA4 console after the merge.

## Consequences

- GA4 reports that split `whatsapp_click` by CTA read `source` up to the merge and `cta` after it; the old dimension
  keeps the history.
- The marketing report and the weekly review read the new names; their queries change in the same PR.
- CLAUDE.md's analytics paragraph is rewritten: no event goes to Dynatrace, and GA4's hand-written events are listed
  by this ADR.
- The Dynatrace event harnesses in `tests/` are deleted with the tag.
