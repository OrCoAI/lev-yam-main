'use strict';

/* ── The site's analytics sender ────────────────────────────────────────────
   Loaded by the homepage (before js/app.js and js/planner.js), /business/
   (before js/business.js), every /stories/ page (before js/stories.js) and the
   /happening/ pages. Two vendors, deliberately unequal — see CLAUDE.md:

     Meta Pixel Contact          a WhatsApp click only: the lead conversion
     GA4        whatsapp_click   a WhatsApp click: page_slug, cta, lang — the one
                                 key event
     GA4        share_click      a share of a landing page (ADR 0057)
     GA4        everything else  through event(): language_switch, planner_step,
                                 planner_select, contact_intent, service_interest,
                                 faq_open, cta_click, pillar_toggle (ADR 0092)

   GA4 Enhanced Measurement already logs an automatic outbound `click` on the
   WhatsApp links. whatsapp_click sits next to it: it is named, it carries the
   page slug and the CTA id, and it is the one marked as a key event.

   `cta` is the CTA id (the element's data-bizevent-source). It was `source`
   until ADR 0092: GA4 reads a parameter of that name as the traffic source.

   Every sender no-ops when its vendor script hasn't loaded (blocked, offline,
   consent tooling), so a missing vendor never breaks a CTA.                  */

window.LevYamTrack = (function () {
  function currentLang() { return document.documentElement.lang || 'he'; }
  function pageSlug() { return document.body.getAttribute('data-page-slug') || 'unknown'; }

  function metaEvent(name, attrs) {
    if (typeof window.fbq === 'function') {
      window.fbq('track', name, attrs);
    }
  }

  function gaEvent(name, params) {
    if (typeof window.gtag === 'function') {
      window.gtag('event', name, params);
    }
  }

  /* Any GA4 event of ADR 0092, with the page slug and the language filled in
     unless the caller gives them (an undefined value keeps the default). */
  function event(name, params) {
    var p = { page_slug: pageSlug(), lang: currentLang() };
    for (var k in params) {
      if (Object.prototype.hasOwnProperty.call(params, k) && params[k] !== undefined) p[k] = params[k];
    }
    gaEvent(name, p);
  }

  /* One WhatsApp CTA click, to Meta and GA4. `cta` identifies which CTA; the
     page slug is read from <body data-page-slug> ('home', 'story-hub', or a
     story slug) so no caller has to thread it through. */
  function whatsappClick(opts) {
    var cta  = (opts && opts.cta) || 'general';
    var lang = (opts && opts.lang) || currentLang();

    metaEvent('Contact', {
      content_name:     cta,
      content_category: 'whatsapp_cta',
      locale:           lang
    });
    event('whatsapp_click', { cta: cta, lang: lang });
  }

  /* One share of a landing page. `channel` is whatsapp | copy | native | qr
     (js/happening.js). GA4 only: a share is not a lead. */
  function shareClick(opts) {
    event('share_click', { channel: (opts && opts.channel) || 'unknown', lang: opts && opts.lang });
  }

  /* Delegated matcher for WhatsApp CTAs. Both consumers call this rather than
     repeating the selector — the homepage does more on the same click (service
     interest, contact intent), so each keeps its own handler body. */
  function onWhatsAppClick(handler) {
    document.addEventListener('click', function (e) {
      var link = e.target && e.target.closest && e.target.closest('a[href*="wa.me"]');
      if (link) handler(link);
    });
  }

  /* A click through to the business page (/business/) from anywhere on the
     site: the homepage's hero, nav, card and planner, and the business strip
     on story and initiative pages. Interest, not a lead: the lead is the
     WhatsApp click on the business page itself. */
  document.addEventListener('click', function (e) {
    var link = e.target && e.target.closest && e.target.closest('a[data-business-source]');
    if (!link) return;
    try {
      event('service_interest', {
        service: 'corp',
        cta:     link.getAttribute('data-business-source')
      });
    } catch (err) { /* analytics is additive, never load-bearing */ }
  });

  return {
    event:           event,
    whatsappClick:   whatsappClick,
    shareClick:      shareClick,
    onWhatsAppClick: onWhatsAppClick
  };
})();
