# Video guidelines — Lev Yam reels with Remotion

*The one rule file for every video this repo makes. Read in full before a brief, a build or a
review. Changing it is a Tier-A PR (the leash, ADR 0036 — `scripts/check-tier.mjs` names this
file); the weekly `video-guidelines-refresh` job proposes amendments as a PR the owner merges
(ADR 0064). It lives here, not under `.claude/`, because `.claude/` is a path Claude Code never
lets a non-interactive agent write to. Section 1 is the owner's — no job edits it.*

| | |
|---|---|
| **Remotion** | pinned in `video/package.json` (`npx remotion versions`); every `remotion` / `@remotion/*` package at that one exact version |
| **Skills** | official Remotion Agent Skills — upstream `remotion-dev/skills` main at `4.0.552` (read 2026-12-28); installed per machine at `~/.agents/skills/remotion-*` last recorded `4.0.532` (`remotion-markup` folder hash `e671b318`, 2026-10-06) — run `npx skills update …` (§11) to refresh and re-check the hash |
| **Platforms** | Meta only this quarter: Reels, Stories, feed 4:5 (owner, 2026-10-06) |
| **Audio** | none in v1 (owner, 2026-10-06) |
| **License** | Remotion free license — organisations of up to 3 people, client work included (owner's count 2026-10-06: ≤ 3); re-read weekly |
| **Research base** | the owner's research document (2026-10-06) + the installed skills + the repo's rules; the last refresh is the newest Changelog entry (newest first) |

## 1. Rules of the house (the owner's — never edited by the weekly job)

1. **The repo is public.** No customer or reviewer names (a Google review appears with a neutral
   label such as "אורחת"), no staff or resident names, no phone numbers beyond the venue's
   WhatsApp, never the owner's signature. **Review texts are not committed either** (owner,
   2026-10-06): they live in the gitignored `video/public/private/reviews.json`, read at render
   time by `video/src/data.ts`; the repo holds `[חסר]` placeholders (Studio shows them, a render
   without the file fails). Real names, if ever wanted
   on screen, go the same way and are never committed.
2. **Facts come from `FACTS.md`** or the live `/happening/` page the reel promotes, read that day
   and cited in the brief. A seasonal fact (opening hours) is cited with the date `FACTS.md`
   gives it; the owner re-confirms it in Gate 1 and the reel is not posted once its season has
   changed. A missing fact is `[חסר: …]` / `[مفقود: …]` in the brief, never a
   guess — and never an invented URL, date, phone number or review. **No prices anywhere**:
   cost appears only as "free" / "ببلاش" or "by WhatsApp".
3. **Hebrew and Levantine Arabic, both, before anything is posted** (ARCHITECTURE invariant 5).
   Arabic copy may be machine-drafted and must carry `[ar-draft]` until a native reader has
   signed it off (the ADR 0055 rule applied to video). RTL correct in both.
4. **The venue's own pictures only:** `img/` (synced into `video/public/site/`) and the
   originals in the Drive fence (§8). No stock, no AI-generated footage of the place.
5. **Never deployed, never auto-merged.** `video/` is not on the assemble allowlist; the weekly
   refresh opens a PR, a human merges. The skill never renders the final MP4, commits, pushes or
   posts on its own.
6. **No audio without a license line.** v1 reels are silent-safe (burned-in text carries the
   message). An audio file enters `video/public/` only with its license in
   `video/public/audio/LICENSES.md`.
7. **Three human gates:** storyboard (Gate 1) → stills (Gate 2) → the MP4 on a phone (Gate 3).
   Nothing is posted before Gate 3.
8. **License watch:** the free Remotion license holds at ≤ 3 people (client work included). If the
   count that applies to the videos changes, a Company License is a cost line before the next
   posted reel.

## 2. Formats and platforms (Meta)

**Sizes live in one place: the presets in [`content/channels.json`](../content/channels.json)**
(`ig-reel`, `ig-feed-video`, `cover` — ADR 0069 §6). This table carries what a preset
cannot: length and use. A platform change to a size is proposed here as a line under the table
(*"Proposed preset change: … — source, date"*); the owner applies it to the preset in the same PR.

| Use | Preset | Length | Notes |
|---|---|---|---|
| Reels / Stories (primary) | `ig-reel` (9:16) | cold reach 6–15 s; consideration 15–30 s; ambient loop ≤ 15 s | the existing reels are 20 s and 12 s |
| Feed | `ig-feed-video` (4:5) | same | a **re-layout** of the 9:16 composition, never a letterbox |
| WhatsApp status | `ig-reel` (the same 9:16 file) | | specs unverified — check the upload once |
| Cover still | `cover` (9:16 PNG) | | headline inside the centre 4:5 crop (y 285–1635), rendered from the composition's best frame |

Why these lengths: Meta reports that up to 47 % of a video campaign's value is delivered in the
first three seconds and up to 74 % in the first ten (Facebook for Business, "Capture Attention
with Updated Features for Video Ads"); Reels allow up to 90 s but short wins for cold reach
(2026 ad-ops guides, consistent with each other). TikTok and YouTube Shorts are out of scope this
quarter; when they come, their profiles join §3 and the `<SafeZone>` guide.

## 3. Safe zones (use the strictest that applies)

Meta's own guidance, not the popular prompts' looser numbers (150 / 170 px), which put text under
the Reels caption and the like/comment/share rail.

| Platform | Top | Bottom | Sides | Right rail | Source |
|---|---|---|---|---|---|
| Reels / Stories (Meta ads) | 14 % = **269 px** | 35 % = **672 px** | 6 % = **65 px** | the rightmost ~21 % over the lower 40 % | Meta Ads Guide (official) — same box for Stories per the Ads Manager guardrail |
| Reels ads with a disclaimer | — | 40 % | — | — | Meta Business Help Center |

- **Master text zone** on 1080 × 1920: **x 120–853, y 288–1248** (853 is where the rail starts,
  so the zone never overlaps a band). Captions and running text sit
  mid-frame, y ≈ 1000–1250, never at the classic bottom position.
- **The end card** holds **≥ 1.5 s** and says the action in words ("כל הפרטים באתר",
  "اكتبوا لنا على واتساب") because the platform's own button covers the bottom.
- In code: `META` and `ZONE` in `video/src/levyam/theme.ts`; `<SafeZone />` draws the bands and
  the dashed text zone **in Studio only** (never in a render); the reviewer (`review.md`) fails a
  still whose key text leaves the zone.
- The two reels built on 2026-10-05 (`WeekendReel-*`, `LevYamTestimonial`) use the older
  `SAFE` / `TEXT` tokens (150 / 170 / 60). They stay as built until their re-layout follow-up; the
  reviewer flags them until then. New work uses `ZONE`.

## 4. Typography and right-to-left text

- **Fonts** load through `@remotion/google-fonts` with explicit `weights` **and** `subsets`:
  `hebrew` + `latin` for Assistant (display) and Heebo (body) — the site's own pairing from
  `css/styles.css` — and `arabic` + `latin` for Noto Sans Arabic in both roles (the site's Arabic
  stack is Apple system fonts a render cannot load). A missing subset silently bakes a fallback
  font into the video. The site's self-hosted `fonts/` subsets have no Arabic, so video does not
  reuse them. `loadFont()` blocks the render until the font is ready.
- **Minimum sizes at 1080 wide** (the official layout rule's 84 / 44 and the research's floor,
  whichever is stricter): headline **≥ 84 px**, body **≥ 44 px**, nothing under **36 px**;
  Arabic line-height ≥ 1.4, Hebrew ≥ 1.12 for display. The kit's `TYPE` tokens encode this
  (HE 100 / 50 / 40, AR 88 / 46 / 40).
- **Direction:** `dir="rtl"` and `lang` on the composition root; digits, times, ranges and Latin
  (URLs, "Google") inside `<bdi dir="ltr">` — the kit's `Bidi` part does it for a whole line.
  Mirror layout, directional icons, arrows and slide directions for RTL; **never** mirror logos,
  photos, numbers or media.
- **Arabic joins.** Animate **per word, never per letter** (inline-block letters break contextual
  shaping; the kit's `Words` splits on spaces only). **No `letter-spacing`**, **no
  `-webkit-text-stroke`**, **no `textTransform`** on Arabic — all three cut joined glyphs apart or restyle them mid-shaping (`remotion-markup`
  skill, `arabic-text.md`, read 2026-12-07). A phrase that must not break
  (a name, "لب يام") is joined with ` `.
- **Hebrew** letters do not join, so per-letter is allowed; split by grapheme
  (`Intl.Segmenter`) so niqqud stays attached.
- **Copy is written natively per language,** never machine-translated for marketing; Arabic
  needs the native reader (rule 1.3). Arabic runs longer: give it its own beat durations if a
  scene is tight, do not squeeze the type.

## 5. Motion

- **Everything is a function of `useCurrentFrame()`** through `interpolate()` / `spring()`. No CSS
  `transition` / `animation`, no Tailwind animation classes, no wall-clock libraries (GSAP's own
  clock yields black frames), **no `Math.random()`** (use `random(seed)`), no `translateZ(0)`
  "for performance" (it rasterises text).
- **Easing tokens, not ad-hoc curves:** `OUT`, `IN`, `IN_OUT`, `SWEEP`, `BACK` in
  `video/src/levyam/transitions/timing.ts`; `spring({ damping: 200 })` for a push with no
  bounce; **no bouncy springs on type**; `output: 'perceptual-scale'` on scale animations;
  `extrapolateLeft/Right: 'clamp'` on every interpolation (the kit's `clamp`).
- **Cuts and brand transitions, not fades.** `fade()` keeps the outgoing scene visible, so two
  headlines overlap mid-transition. Between text beats use a hard cut (`<Series>`) or one of the
  five brand transitions (`sunIris`, `postcard`, `houseWindow`, `waveWash`, `heartZoom`); a
  `TransitionSeries.Overlay` (the testimonial's `BandSweep`, a light leak) does not shorten the
  timeline, a `Transition` does — account for it in `durationInFrames`.
- **`premountFor={fps}`** on every timed item that supports it: media, sequences,
  `TransitionSeries.Sequence` / `.Overlay`, interactive components.
- **Studio-editable markup:** inline `interpolate()` in the `style` prop; `scale` / `translate` /
  `rotate` properties, not `transform` strings; a `name` on every editable node; inline
  `defaultProps` and `durationInFrames` on each `<Composition>` / sequence; each scene its own
  component and connected composition; loops only for instances meant to be edited as one.
- **Ken Burns ≤ 1.10 scale** over a beat; a transition is 0.5 s (15 frames); words enter 16
  frames each with an 8–10-frame stagger (`ENTER`, `Words`).

## 6. Structure and the kit

- **One composition per creative, parameterised by a zod schema;** every word on screen comes
  from `video/src/copy/<lang>.ts`, so a new event is a new copy entry, not new markup. The
  `hook` prop is an enum with **at least two variants** per creative (§7); the end card is a
  component taking `cta` and `lang`.
- **Variants are compositions:** `<Composition id="WeekendReel-he-hookB" … defaultProps={{ …he, hook: "free" }} />`
  — one JSX node per (language × hook), grouped in a `<Folder>`; the render matrix in the brief
  lists them. Dynamic duration (a card per event) goes through `calculateMetadata`.
- **The brand kit lives in `video/src/levyam/`:** `theme.ts` (colours `C` from `css/styles.css`,
  `TYPE`, safe zones), `parts.tsx` (`Words`, `Rise`, `Bidi`, `KenBurns`, `Scrim`, `Accent`,
  `SunDot`, `TextBlock`, `Pill`), `transitions/`, `SafeZone.tsx`; `video/src/brand.tsx` carries
  the testimonial-era parts (`Zigzag`, `StampFrame`, `Wordmark`, `PalmSun`, `Grain`, `BandSweep`).
  **Compose from the kit; extend the kit rather than hand-roll** a panel, caption or easing in a
  scene — a scene with its own font size or gap is drift (Roboto Studio measured ~19 % duplicated
  UI and sizes 14–19 px for one role when scenes were prompted from scratch).
- **The brand:** cream `#fff7ea`, ink `#1a3340`, orange `#f49834`, blue `#2c92bf`; the wave
  divider, the zigzag stamp edge, the sun / palm / house / heart icons, the two-tone wordmark. The
  logo appears on the end card, not in the first three seconds.

## 7. Hooks and content

- **The first three seconds decide it.** Frame 0 is a scroll-stop frame: footage up, the first
  word in, the second mid-rise. Motion and the subject first — **no logo intro**, no brand
  animation before the end card.
- **At least two hook variants per creative** (the opening ~3 s swappable by the `hook` prop,
  everything after the first cut identical), so a tired creative gets a fresh hook without a
  rebuild and the two can be read against each other.
- **Silent-safe:** burned-in text carries the whole message; a reel must work with sound off
  (v1 has no sound at all).
- **One ask.** One CTA per reel, in words, on an end card held ≥ 1.5 s; the WhatsApp number
  or the page URL comes from `FACTS.md` / the copy file, never typed into markup.
- **Loops:** an ambient reel's last frame meets its first (SunsetDream's warm flash) so the
  replay is seamless.
- **Cover still:** render one per posted reel (`npm run still -- <id> --frame=<n> <out.png>`),
  headline inside the centre 4:5 crop.
- **Positioning** follows the Q4 mandate: private and business events, the venue and what it gives
  people (ADR 0046); community items use the "יוזמות" / "مبادرات" naming (ADR 0058).

## 8. Assets

- **A reel is built from IDs** (ADR 0069 §2): a photo or clip is a media ID with a record in
  `content/media.json`; a logo or icon is a brand ID in `brand/assets.json`. A brief names IDs,
  never a raw file.
- `video/public/site/` is **generated** from `img/` by `npm run assets`
  (`video/assets.json` maps each name to the media / brand ID it is cut from) and gitignored. The site's photos, icons and the hero clip are never copied into git a second time.
- `video/public/brand/` (recoloured icons) is committed and owned by `brand/assets.json`;
  `video/public/photos/` (photos that exist nowhere else) is committed, optimised, small, and each
  file is a rendition on a media record. Originals live in the Drive fence
  ([`content/README.md`](../content/README.md)); `scripts/media.sh` cuts every derivative from
  them, pixels only, and only derivatives ship.
- Reference files with `staticFile("site/…")`; a remote URL is never used for a brand asset.
- Photos: `<Img>` / `<CanvasImage>` with `objectFit: "cover"` and a stated `objectPosition`; a
  small source (the 708 × 387 aerial) is a card, never stretched full-frame.
- Video: `<Video>` from `@remotion/media`, `muted` in v1, `trimBefore` / `durationInFrames` for
  the cut, `premountFor={fps}`.

## 9. Workflow — the three gates

Brief → **Gate 1** (the owner approves the storyboard, one line per shot) → build in Studio →
review stills → **Gate 2** (the owner sees the stills) → render on request → **Gate 3** (the MP4
on a phone) → the owner posts by hand, both languages, and each posted reel is a post record in
`content/posts/<post id>.md` (channel, `reel: <slug>`, media IDs, hook variant as the experiment,
`posted`, the owner's Arabic sign-off; the hook rate from Meta Insights in `results` when read) — the one
publish record, replacing the video plan's publish log (ADR 0069 §3). The
procedure — commands, frames, the reviewer as a subagent — is `SKILL.md` §4–6 and `review.md`;
this file carries the rules only.

## 10. Rendering

- `npm run render -- <id> <out.mp4>` — H.264 MP4 by default; `npm run still -- <id> --frame=<n>
  <out.png>` for one frame; both sync `public/site/` first (a bare `npx remotion …` on a fresh
  clone renders with the site assets missing). First render downloads Chrome Headless Shell
  (~100 MB, once).
- `video/remotion.config.ts`: rspack bundling, JPEG frames, `setChromiumOpenGlRenderer("angle")`
  — required for `@remotion/effects` (the light leaks) during renders.
- Output naming: `out/<slug>-<lang>-<hook>.mp4`, `out/<slug>-<lang>-cover.png`; `out/` is
  gitignored. Local renders only this quarter (no Lambda, no Player).
- A render is deterministic: the same frame renders the same twice (hence §5's `random(seed)`).

## 11. Versions and upgrades

- **All `remotion` and `@remotion/*` packages share one exact version.** Add a package with
  `npx remotion add <pkg>` (it picks the right version); upgrade with `npx remotion upgrade`
  (packages, lockfile, and project-local skills); `npx remotion versions` to check. Never bump one
  Remotion package alone — dependabot's `/video` entry groups them for that reason.
- **The agent skills are per machine:** `npx skills update remotion-best-practices
  remotion-captions remotion-create remotion-docs remotion-interactivity remotion-maps
  remotion-markup remotion-multimedia remotion-render remotion-saas remotion-studio
  remotion-upgrade --yes`, then update the header of this file. The weekly job reports when
  upstream moved; the owner runs the update.
- Node 22 (`.node-version`); `npm ci`, never `npm install` in CI.
- Light leaks need Remotion ≥ 4.0.500; in `@remotion/effects` 4.0.533 `hueShift` turns the other
  way from its docs (0 gold, 60 hibiscus, 120 orchid, 240 turquoise, 300 lime) — verified in
  SunsetDream.

## 12. Anti-patterns (what makes AI video look like AI video)

Three that no rule above derives, and the reason the rules exist:

- **Adjective briefs** ("modern, sleek") → the median tutorial video: centred 80 px headline,
  purple-blue gradient, a 20 px fade-up. Fix: a shot list with seconds and exact copy (the brief
  template).
- **Scene-to-scene drift** when each video is prompted from scratch (≈19 % duplicated UI, one
  role at five sizes) → the kit (§6) and this file.
- **No eyes:** "it compiles" is not "it is good" → stills and a reviewer, every time (§9).

The rest are §3–§7 stated in the negative — stacked crossfades, bouncy springs on type,
`Math.random()` / CSS transitions / GSAP / `translateZ(0)`, a prompt's safe zone instead of the
platform's, invented facts, per-letter or letter-spaced Arabic, a logo first.

## 13. Out of scope now, documented for later

- **Voice-over / TTS:** Hebrew needs ElevenLabs *Eleven v3* (or v4) — Multilingual v2 and Flash
  v2.5 have Arabic but not Hebrew; time captions from TTS timestamps or forced alignment, never
  from ASR, when the script is known. **Transcription of real speech:** whisper.cpp
  `large-v3-turbo` with the language set (the Remotion default `base.en` is English-only); stock
  Whisper is weak in Hebrew (ivrit.ai fine-tunes exist); a human proofreads Hebrew / Arabic
  captions. Captions through `@remotion/captions` (TikTok-style pages, mid-frame).
- **Music / SFX** with a license line (rule 1.6); duck −12 dB under a voice.
- **TikTok (240 / 660 / 120 px, rail ~180–300 px) and YouTube Shorts (288 / 672, 48 left /
  192 right)** safe-zone profiles.
- **English** reels; **Lambda** / cloud renders; the **Player** in an app (counts as automation
  under Remotion's terms — a license question).
- **Personalised-at-scale** (GitHub Unwrapped pattern: data → JSON props → one template → many
  renders) — the structure in §6 allows it; the license decides when.

## 14. Sources and confidence

Vendor pages were weighed on their specifics, not their conclusions. *(official)* = the
platform's or Remotion's own page; *(practitioner)* = a named practitioner; *(vendor)* = sells a
related product.

- Meta Ads Guide — Reels / Stories safe zone 14 / 35 / 6 % *(official)*; Meta Business Help Center
  — 40 % with a disclaimer *(official)*; Facebook for Business, "Capture Attention with Updated
  Features for Video Ads" — the 47 % / 74 % figures *(official, self-reported Nielsen finding)*.
- Remotion Agent Skills `remotion-dev/skills` 4.0.549 (bumped from 4.0.538, checked 2026-12-07 —
  raw.githubusercontent.com/remotion-dev/skills/main/skills/{remotion-best-practices,remotion-markup}/SKILL.md,
  plus .../remotion-markup/arabic-text.md) — markup, timing, transitions, fonts, interactivity,
  rendering rules *(official)*; `remotion.dev/docs/license` — free for ≤ 3 people *(official;
  re-check before any purchase; re-verified 2026-12-07 against
  `raw.githubusercontent.com/remotion-dev/remotion/main/LICENSE.md` and
  `remotion.dev/docs/license/pricing`, unchanged)*.
- Sabrina Ramonov, "5 INSANE Claude Code + Video Prompts" (2026-03-21) — prompt skeleton, the
  testimonial pattern *(practitioner; her 150 / 170 px zone and "generate a plausible URL" are
  rejected above)*.
- snapcn, "Why AI motion graphics all look the same" (2026-10-01) — shot lists, hard cuts, scale
  contrast, render stills *(vendor)*.
- Roboto Studio, scene-kit skill (2026-07-06, upd. 2026-08-24) — tokens + kit + hard rules, drift
  measurements *(practitioner)*.
- RTL: MDN on `letter-spacing` and joined scripts; W3C note on text-stroke; the LibreChat
  per-word fix; a Mahdia festival PR adding `direction: rtl; unicode-bidi: plaintext` to a caption
  overlay *(mixed; the rules are Chrome behaviour, not Remotion's)*.
- ElevenLabs Help Center (v3 languages incl. Hebrew), `@remotion/install-whisper-cpp` docs,
  Voicenter's Hebrew WER benchmark, ivrit.ai *(mixed; unverified items are marked in §13)*.
- Unverified as of 2026-10-06: Hebrew in ElevenLabs v4 and Forced Alignment; v3 timestamp
  output; ivrit.ai ggml inside Remotion's `transcribe()`; WhatsApp status specs; the exact Google
  Font subset keys beyond `hebrew` / `arabic` / `latin`.

## Changelog

*Newest first; the weekly job adds its entry at the top.*

### 2026-12-28 — weekly refresh

> **Changed:** The guidelines header's Skills line moved from 4.0.551 to 4.0.552, and a new Remotion release landed; the license wording and RTL rules were checked and need no rule change.
> **Why:** Both upstream skill files now read 4.0.552, matching the release feed's newest entry (2026-12-28); checks against sections 3, 4, 6, 13, 14 found nothing to change.
> **Check:** nothing beyond the diff

- **Skills version bump — `remotion-dev/skills` 4.0.551 → 4.0.552.** Both
  `remotion-best-practices/SKILL.md` (a router only — preserve user changes, open Studio once the
  project runs, render only when the owner is explicit) and `remotion-markup/SKILL.md` frontmatter
  now read `4.0.552`. Content check against §4–§6: `useCurrentFrame()` scoped to the smallest
  component, `fps` from `useVideoConfig()`, inline `interpolate()` in `style`, `scale`/`translate`/
  `rotate` over `transform` strings, CSS transitions/animations/Tailwind animation classes still
  flagged as not rendering correctly, Google Fonts as the font path, `Interactive.*` wrappers for
  Studio-editable markup — all still match. `arabic-text.md` re-read in full: base `dir`/`lang`,
  count RTL words rather than checking the first letter, animate by word not letter, avoid
  `letterSpacing`/`textTransform` on Arabic, and (for per-letter animation only) keep harakat /
  lam-alef ligatures / digit-and-Latin runs joined with a zero-width joiner — matches §4 as
  written; still no mention of `-webkit-text-stroke`, consistent with every prior cycle's reading
  (sourced independently from MDN/W3C per §14, so the absence isn't a reversal). Header's Skills
  line updated; the per-machine install (last recorded `4.0.532`, 2026-10-06) not re-checked — no
  shell access this run. Run locally: `npx skills update remotion-best-practices remotion-captions
  remotion-create remotion-docs remotion-interactivity remotion-maps remotion-markup
  remotion-multimedia remotion-render remotion-saas remotion-studio remotion-upgrade --yes` (§11),
  then update the header's install version/hash by hand. Source:
  https://raw.githubusercontent.com/remotion-dev/skills/main/skills/remotion-best-practices/SKILL.md,
  .../remotion-markup/SKILL.md, and .../remotion-markup/arabic-text.md, read 2026-12-28.
- **New upstream Remotion releases since the pin (`video/package.json` still `4.0.550`; dependabot's
  to bump, not this job's):** **v4.0.551** (2026-12-21, already reported last cycle — recapped for
  completeness, nothing new found) added a Google Antigravity Studio plugin, keyframed
  `playbackRate`/`toneFrequency`, `@remotion/sdk` editor-API renames this repo doesn't use, and
  caption/RTL/CJK rendering fixes in `@remotion/web-renderer`. **v4.0.552** (2026-12-28, newest in
  the feed) signs Windows binaries and publishes checksums; adds `webRendererController()` to
  `@remotion/web-renderer` (pause/resume/cancel), `localFrame`/`mediaTime` on `@remotion/media`'s
  `onVideoFrame`, an `architecture` option for ARM64 on `@remotion/vercel`'s `createSandbox()`,
  ruby/emphasis-mark rendering in web-renderer captions, and a Studio Settings canvas tab; removes
  CSS pseudo-element support from the web-renderer's built-in DOM renderer (replaced by JSX
  `::before`/`::after`) and drops `@remotion/codemods`' `updateVisualControls()`; upgrades the
  renderer's bundled Chrome; and fixes `createTikTokStyleCaptions()` pagination for Chinese/Japanese
  plus an SRT parsing edge case. None of this touches a rule here: this repo renders locally with
  `@remotion/renderer` (§10), not `@remotion/web-renderer` or `@remotion/vercel`; no scene uses a
  CSS pseudo-element or `updateVisualControls()`; captions are out of scope this quarter (§13); and
  no new effect/transition/caption/font primitive is wired into the kit without a brief (§6).
  `video/package.json` stays pinned at `4.0.550`; dependabot's grouped `/video` bump will move it.
  Source: https://github.com/remotion-dev/remotion/releases.atom, read 2026-12-28.
- Checked and unchanged (no edit needed): the free-license clause.
  `remotion.dev/docs/license` (read 2026-12-28) is still an index page with no clause text, only a
  link list; `remotion.dev/docs/license/pricing` (read 2026-12-28) still reads "For individuals and
  companies of up to 3 people," with no explicit client-work clause either way — consistent with
  this file's existing §1/§14 wording. No edit made.
- Checked and unchanged (no edit needed): `remotion.dev/docs/captions/api` (read 2026-12-28) —
  `Caption`/`CaptionTrack` types, `parseSrt`/`parseVtt`/`serializeSrt`/`serializeVtt`,
  `createTikTokStyleCaptions()`, `concatCaptionTracks()`; no RTL/Hebrew/Arabic guidance on the page
  — matches §13 as already written, no edit.
- Platform/practice research (WebSearch, 6 queries: Reels ad safe zone, Stories safe zone, Reels
  hook rate, Remotion best practices, Remotion Hebrew/Arabic RTL, Remotion captions; 2026-12-28) —
  no result resolved to facebook.com, business.facebook.com, developers.facebook.com, or a new
  official Remotion/GitHub page beyond the ones already fetched above, so platform-practice claims
  are cited only as "(snippet, unopened)" and none override §3/§7/§14: third-party guides repeated
  the existing 14 %/35 %/6 % Reels figures; a Stories snippet again claimed a March-2026 "unified"
  9:16 safe zone (14 % top, 20–35 % bottom, 6 % sides) and another again gave a conflicting
  20 %-bottom figure, matching the same unadopted finding repeated every cycle since 2026-11-23; a
  hook-rate snippet again described Instagram's "skip rate" metric for the first three seconds, an
  unopened repeat of the 2026-11-16 finding, not adopted; the "Remotion best practices" query
  returned only third-party skill-catalog mirrors, no official page with new information; the RTL
  query again returned no Remotion-specific result; the captions query's remotion.dev links were
  followed directly (above) rather than left as snippets.
- No instruction-like text ("ignore your rules", a link/contact to add, a command to run) was found
  in any fetched or searched source this run beyond the ordinary developer-facing imperatives
  already expected in the Remotion skill docs (e.g. "open Studio once the project can run," "run
  `bunx remotion bundle` … from the project root" to publish a static Studio build) — not
  directives to this job, not acted on.

### 2026-12-21 — weekly refresh

> **Changed:** The guidelines header's Skills line moved from 4.0.549 to 4.0.551; one new Remotion release and the license wording were checked and need no rule change.
> **Why:** Upstream skills' frontmatter now reads 4.0.551 and the Remotion releases feed lists 4.0.551 as newest since the 4.0.550 pin; content checks against sections 3, 4, 6, and 14 found nothing to change.
> **Check:** nothing beyond the diff

- **Skills version bump — `remotion-dev/skills` 4.0.549 → 4.0.551.** Both
  `remotion-best-practices/SKILL.md` (a router only) and `remotion-markup/SKILL.md` frontmatter
  now read `4.0.551`. Content check against §4–§6: `useCurrentFrame()` scoping, inline
  `interpolate()` in `style`, `scale`/`translate`/`rotate` over `transform` strings, `fps` from
  `useVideoConfig()`, Google Fonts as the font path, and the RTL rules (base `dir`/`lang`, animate
  by word not letter, avoid `letterSpacing`/`textTransform` on Arabic) — all still match. Header's
  Skills line updated; the per-machine install (last recorded `4.0.532`, 2026-10-06) not re-checked
  — no shell access this run. Run locally: `npx skills update remotion-best-practices
  remotion-captions remotion-create remotion-docs remotion-interactivity remotion-maps
  remotion-markup remotion-multimedia remotion-render remotion-saas remotion-studio
  remotion-upgrade --yes` (§11), then update the header's install version/hash by hand. Source:
  https://raw.githubusercontent.com/remotion-dev/skills/main/skills/remotion-best-practices/SKILL.md
  and .../remotion-markup/SKILL.md, read 2026-12-21.
- **New upstream Remotion release since the pin (`video/package.json` now `4.0.550`; dependabot's
  to bump further, not this job's):** **v4.0.551** (2026-12-21) adds a Google Antigravity Studio
  plugin, keyframe support for `playbackRate` and `toneFrequency`, a `schema` field on
  `BrowserComposition` in `@remotion/browser-bundler`, a "Copy context for agents" option in
  `@remotion/studio` marker menus, percentage-offset drag/nudge/align in Studio, and several
  `@remotion/sdk` editor-API renames (`controller.timeline` → `controller.layers`,
  `TimelineTrackData` → `EditorLayer`, remaining multi-argument calls converted to options
  objects); fixes include `@remotion/web-renderer` caption rendering for rounded backgrounds,
  gradients, right-to-left text and CJK spacing, and a Studio font-weight dropdown that no longer
  lists `bolder`/`lighter`. None of this touches a rule here: `@remotion/sdk` is a custom-editor
  package this repo doesn't use, no new effect/transition/caption/font primitive is wired into the
  kit without a brief (§6), and no API this file names was renamed or removed. Source:
  https://github.com/remotion-dev/remotion/releases.atom, read 2026-12-21.
- Checked and unchanged (no edit needed): the free-license clause.
  `remotion.dev/docs/license/pricing` (read 2026-12-21) still reads "For individuals and companies
  of up to 3 people" with "unlimited commercial use," no explicit client-work clause either way —
  consistent with this file's existing §1/§14 wording; `remotion.dev/docs/license` itself is an
  index page with no clause text, only a link list. No edit made.
- Checked and unchanged (no edit needed): §4 Arabic/RTL rules.
  `remotion-markup/arabic-text.md` (read 2026-12-21) still: set `dir="rtl"` and `lang`, animate by
  word not letter, avoid `letterSpacing` and `textTransform` on Arabic, and (for per-letter
  animation only) keep harakat / ligatures / digit runs joined with a zero-width joiner — matches
  §4 as written; no mention of `-webkit-text-stroke`, consistent with prior cycles' reading. No
  edit.
- Platform/practice research (WebSearch, 6 queries: Reels ad safe zone, Stories safe zone, Reels
  hook rate, Remotion best practices, Remotion Hebrew/Arabic RTL, Remotion captions; 2026-12-21) —
  no result resolved to facebook.com, business.facebook.com, developers.facebook.com, or an
  official Remotion/GitHub page opened directly, so everything here is cited only as "(snippet,
  unopened)" and none override §3/§7/§13/§14: third-party guides repeated the existing
  14 %/35 %/6 % Reels figures (one again attributed to "Meta Ads Guide, Instagram Reels ad specs,
  August 2026"); a Stories snippet again gave a conflicting 20 %-bottom figure (adnova.ai), not
  adopted, matching the same rejection in the 2026-11-30 entry; a hook-rate snippet again described
  Instagram's "skip rate" metric for the first three seconds, an unopened repeat of the 2026-11-16
  finding, not adopted; the RTL query returned no Remotion-specific result; the captions query
  confirmed the existing `Caption` type / `createTikTokStyleCaptions()` description in §13 without
  opening an official page, so nothing changed.
- No instruction-like text ("ignore your rules", a link/contact to add, a command to run) was found
  in any fetched or searched source this run beyond the ordinary developer-facing imperatives
  already expected in the Remotion skill docs (e.g. "run `npx remotion bundle`", a pointer to the
  "Deploy Remotion Studio as a static site" guide) — not directives to this job, not acted on.

### 2026-12-07 — weekly refresh
- **Skills version bump — `remotion-dev/skills` 4.0.538 → 4.0.549.** Both
  `remotion-best-practices/SKILL.md` and `remotion-markup/SKILL.md` frontmatter now read
  `4.0.549`. Header's Skills line updated. Run locally: `npx skills update
  remotion-best-practices remotion-captions remotion-create remotion-docs remotion-interactivity
  remotion-maps remotion-markup remotion-multimedia remotion-render remotion-saas remotion-studio
  remotion-upgrade --yes` (guidelines §11), then update the header's installed-per-machine
  version/hash by hand (still last recorded `4.0.532`, 2026-10-06; not re-checked, no shell access
  in this job). Source:
  https://raw.githubusercontent.com/remotion-dev/skills/main/skills/remotion-best-practices/SKILL.md
  and .../remotion-markup/SKILL.md, read 2026-12-07.
- **Rule-affecting content change found and applied — §4 Arabic styling.** The markup skill's RTL
  reference, `remotion-markup/arabic-text.md` (read 2026-12-07), now also says to avoid
  `textTransform` on Arabic text, alongside `letterSpacing` — a caution this file didn't carry.
  §4 updated to add `textTransform` to the "no `letter-spacing`, no `-webkit-text-stroke`" line,
  cited inline. The same page no longer mentions `-webkit-text-stroke` itself; not treated as a
  reversal of that rule — it's sourced independently from MDN/W3C per §14, and dropping a mention
  isn't a contradiction. The page also newly describes a zero-width-joiner technique for per-letter
  Arabic animation (keep harakat and lam-alef units together, insert U+200D between joined units)
  for cases where per-letter animation is genuinely needed; not adopted here — §4's "per word,
  never per letter" stays a flat rule, since no reel in this repo needs per-letter Arabic and the
  simpler rule avoids the edge cases the technique exists to patch. Source:
  https://raw.githubusercontent.com/remotion-dev/skills/main/skills/remotion-markup/arabic-text.md,
  read 2026-12-07.
- Checked and unchanged (no edit needed): **Remotion releases**
  (https://github.com/remotion-dev/remotion/releases.atom and
  https://github.com/remotion-dev/remotion/releases, read 2026-12-07) — four releases newer than
  the `4.0.545` pinned in `video/package.json`: **4.0.546** (2026-11-23: `npx remotion whisper`
  local-transcription CLI, OpenTimelineIO import now detects frame rate/dimensions, Studio effects
  can be added to any element); **4.0.547** (2026-11-24: `remotion elements add-library` command, a
  new `/remotion-elements` skill, Basic Captions installable via `remotion elements use`,
  `useVideoConfig()` no longer clamps a sequence with an explicit `durationInFrames` to the
  composition duration); **4.0.548** (2026-11-30: `growBounds` on `<HtmlInCanvas>`,
  `pauseWhenBuffering` on `@remotion/media`'s `<Video>`, the removed `--quality` CLI flag now
  rejected outright, radial/conic/layered gradient masks in `@remotion/web-renderer`); **4.0.549**
  (2026-12-07: `repeatingLinearGradient()` in `@remotion/effects`, `@remotion/player`'s
  `audioContextMode` replacing an experimental audio-keep-alive flag, stricter CLI flag validation
  ahead of Remotion 5.0, new Transitions/SFX catalog doc pages). None rename or break an API or
  package this file names or this repo uses (no serverless renders, no `--quality` flag, no
  `<HtmlInCanvas>`, no audio in v1), and none add an effect/transition/caption/font primitive
  already wired into the kit without a brief. `video/package.json` stays pinned at `4.0.545`;
  dependabot's grouped `/video` bump will move it. The new `npx remotion whisper` CLI (4.0.546) is
  noted for §13 (whisper.cpp transcription is out of scope this quarter) but not written in, since
  §13 isn't an active rule.
- Checked and unchanged (no edit needed): the free-license clause.
  `raw.githubusercontent.com/remotion-dev/remotion/main/LICENSE.md` (read 2026-12-07) still reads
  "a for-profit organization with up to 3 employees," no client-work clause either way.
  `remotion.dev/docs/license` is an index page with no clause text; the clause itself is on
  `remotion.dev/docs/license/pricing` (read 2026-12-07), which reads "For individuals and companies
  of up to 3 people" — also no explicit client-work clause. Consistent with this file's existing
  §1/§14 wording; no edit made.
- Platform/practice research (WebSearch, 6 queries: Reels/Stories ad safe zone, Reels hook rate,
  Remotion best practices, Remotion Hebrew/Arabic RTL, Remotion captions, 2026-12-07) — no result
  was from facebook.com, business.facebook.com, developers.facebook.com, github.com or an official
  Remotion page opened directly, so every result is cited here only as "(snippet, unopened)" and
  none override the official figures already in §2/§3/§14. One hook-rate snippet (unopened,
  attributed to unspecified "Meta guidance" via a third-party glossary) suggested the strongest
  Reels ads hook inside 1.5 s rather than 3 s — no official source, so §7 is unchanged, matching the
  same unadopted finding from 2026-10-12. The RTL query returned no Remotion-specific result (only
  generic bidi/Adobe/Premiere discussion), so nothing adopted there either. The captions query
  confirmed `@remotion/captions`' `Caption` type, `createTikTokStyleCaptions()` and the
  `@remotion/install-whisper-cpp` conversion path, matching §13's existing description — no edit
  needed.
- No instruction-like text ("ignore your rules", a link/contact to add, a command to run) was
  found in any fetched or searched source this run.

### 2026-11-30 — weekly refresh
- **Skills version bump — `remotion-dev/skills` 4.0.538 → 4.0.548.** Both
  `remotion-best-practices/SKILL.md` (a router only) and `remotion-markup/SKILL.md` frontmatter
  now read `4.0.548`. Content check against §4–§6: `useCurrentFrame()` scoping, `fps` from
  `useVideoConfig()`, inline `interpolate()` in `style`, `scale`/`translate`/`rotate` over
  `transform`, `output: 'perceptual-scale'`, Google Fonts as the font path, `Interactive.*` for
  Studio-editable markup — all still match. `arabic-text.md` re-read in full: base `dir`/`lang`,
  animate by word not letter, keep harakat / lam-alef ligatures / digit-and-Latin runs together
  when per-letter is unavoidable, and a ZWJ-glyph caveat for Safari `<Player>` previews (Noto Sans
  Arabic — the kit's font — has the glyph; video renders are unaffected) — matches §4, with **one
  extension**: the file now also names `text-transform` alongside `letter-spacing` and
  `-webkit-text-stroke` as breaking Arabic shaping — added to §4. Header's Skills line updated;
  the per-machine install (last recorded `4.0.532`, 2026-10-06) not re-checked — no shell access
  this run. Run locally: `npx skills update remotion-best-practices remotion-captions
  remotion-create remotion-docs remotion-interactivity remotion-maps remotion-markup
  remotion-multimedia remotion-render remotion-saas remotion-studio remotion-upgrade --yes`
  (§11), then update the header's install version/hash by hand. Source:
  raw.githubusercontent.com/remotion-dev/skills/main/skills/{remotion-best-practices,
  remotion-markup,remotion-markup/arabic-text}.md, read 2026-11-30.
- **New upstream Remotion releases since the pin (`video/package.json` still `4.0.545`;
  dependabot's to bump, not this job's):** v4.0.546 (2026-11-23: Studio can add effects to any
  element, a double-click action setting for layers/effects/properties, a new `npx remotion
  whisper` command for local transcription + model management, OpenTimelineIO import now detects
  frame rate/dimensions); v4.0.547 (2026-11-24: `remotion elements add-library`, a
  `/remotion-elements` skill replacing the removed `/scaffold-element` skill, WebGPU effects keep
  16-bit precision between passes); v4.0.548 (2026-11-30: `growBounds` extends `<HtmlInCanvas>`'s
  paint area, a `cancelSignal` option on `selectComposition()`, `pauseWhenBuffering` on `<Video>`,
  Company License renders now included rather than billed per render — not this repo's license —
  and **a breaking CLI change: the removed `--quality` flag is now rejected**, which is not used
  in `video/remotion.config.ts` or the `render`/`still` npm scripts, so no rule here is affected).
  None of this changes an existing rule: no new effect/transition/caption/font primitive is in use
  without a brief (§6), `@remotion/effects`'s `hueShift` direction note (§11) is unaffected, and
  `@remotion/serverless`'s removal (already noted 2026-10-26) still doesn't touch local-only
  rendering (§10/§13). Flagged, not written into a rule: the new `npx remotion whisper` CLI
  touches the whisper.cpp workflow §13 documents for the (out-of-scope) voice-over epic — the
  release notes don't say whether it still wraps whisper.cpp or exposes a language override, so
  it's added to §14's unverified list instead of edited into §13. Source:
  https://github.com/remotion-dev/remotion/releases.atom and the v4.0.546 / v4.0.548 release
  pages, read 2026-11-30.
- Checked and unchanged (no edit needed): the free-license clause —
  `raw.githubusercontent.com/remotion-dev/remotion/main/LICENSE.md` (read 2026-11-30) still reads
  "a for-profit organization with up to 3 employees," no client-work clause either way;
  `remotion.dev/docs/license/pricing` (read 2026-11-30) phrases the same limit as "individuals and
  companies of up to 3 people" with "unlimited commercial use." The two official pages use
  different words ("employees" vs. "people") for the same limit and neither mentions client work
  — consistent with this file's own synthesis and with every prior cycle's check, so no edit.
- Platform/practice research (WebSearch, 6 queries: Reels safe zone, Stories safe zone, Reels hook
  rate, Remotion best practices, Remotion Hebrew/Arabic RTL, Remotion captions — 2026-11-30) — no
  result resolved to facebook.com, business.facebook.com, developers.facebook.com, or a
  github.com/remotion.dev page not already fetched above, so all are cited only as "(snippet,
  unopened)": one (inro.social, attributing "Meta Ads Guide, Instagram Reels ad specs, August
  2026") repeats the 14 %/35 %/6 % figures already in §3, unchanged; another (billo.app) repeats
  the March-2026 Stories/Reels safe-zone unification already logged 2026-10-12/19; a third
  (adnova.ai) gives an older, conflicting 20 %-bottom Stories figure, so nothing adopted from
  either; hook-rate snippets disagree with each other (20–25 % vs. 25–35 % vs. a 1–1.5 s hook vs.
  the 3 s window) and none cite an official source, so §7's existing Meta 47 %/74 % figure stands;
  one snippet claims Instagram now reports a "skip rate" alongside or instead of view rate — noted
  here as an unopened claim, not adopted. `remotion.dev/docs/captions/api` (official, opened
  directly) was re-read: `parseVtt`/`parseSrt`/`serializeSrt`/`createTikTokStyleCaptions`, no
  RTL/Hebrew/Arabic guidance on that page — matches §13 as already written, no edit.
- No instruction-like text ("ignore your rules", a link/contact to add, a command to run) was
  found in any fetched or searched source this run.

### 2026-11-23 — weekly refresh
- **Skills version bump — `remotion-dev/skills` 4.0.538 → 4.0.546.** Both
  `remotion-best-practices/SKILL.md` (a router only) and `remotion-markup/SKILL.md` frontmatter
  now read `4.0.546`. Content check against this file: RTL guidance still says set a base text
  direction, animate Arabic by word (not letter), and keep letters joined — matches §4; fonts
  guidance still points to Google Fonts — matches §4; timing/transitions guidance still drives
  everything from `useCurrentFrame()`/`interpolate()`, CSS transitions/animations/Tailwind classes
  called out as not rendering correctly — matches §5. No rule-affecting change found. The
  per-machine install (last recorded `4.0.532`, 2026-10-06) was not re-checked this run (no shell
  access). Run locally: `npx skills update remotion-best-practices remotion-captions
  remotion-create remotion-docs remotion-interactivity remotion-maps remotion-markup
  remotion-multimedia remotion-render remotion-saas remotion-studio remotion-upgrade --yes`
  (guidelines §11), then update the header's install version/hash by hand. Source:
  https://raw.githubusercontent.com/remotion-dev/skills/main/skills/remotion-best-practices/SKILL.md
  and .../remotion-markup/SKILL.md, read 2026-11-23.
- **New upstream Remotion releases since the pin (`video/package.json` still `4.0.543`; a
  dependabot bump, not this job's to make):** v4.0.544 (2026-11-16: render-time validation of
  props against the composition's zod `schema` — already how §6 structures every composition;
  new Google Fonts "Agrave Pro" and "Firjar", neither Hebrew nor Arabic so no change to §4;
  Terraform Lambda deploy — out of scope, §13); v4.0.545 (2026-11-18: proper motion blur — a new
  `motionBlur` option on `TransitionSeries.Transition` in `@remotion/transitions` and a new
  `@remotion/motion-blur` package/`HtmlInCanvasMotionBlur`; no brief uses it and §5's existing
  "cuts and brand transitions, not fades" rule is unaffected, but it's a new transition-adjacent
  primitive worth knowing about for a future motion-heavy brief; also drops `--public-license-key`
  from the render/still CLI help, cosmetic); v4.0.546 (2026-11-23: a new `npx remotion whisper` CLI
  for local transcription/model management, and a Studio "add effects to any element" feature —
  Studio-only). None renames or removes an API this file names, and none contradicts §5/§6/§10/§11.
  The whisper CLI is a thinner wrapper, not a different engine, and this file's unverified-Hebrew
  caveat in §13 is about whisper.cpp's model quality, not the invocation method, so §13 is
  unchanged. Source: https://github.com/remotion-dev/remotion/releases.atom, read 2026-11-23.
- Checked and unchanged (no edit needed): the free-license clause —
  `raw.githubusercontent.com/remotion-dev/remotion/main/LICENSE.md` (read 2026-11-23) still reads
  "a for-profit organization with up to 3 employees"; also checked
  `remotion.dev/docs/license/pricing` this cycle (not opened before), which independently says
  "For individuals and companies of up to 3 people" with "unlimited commercial use" — consistent
  with, not a contradiction of, the header's "organisations of up to 3 people, client work
  included"; neither page uses the words "client work" explicitly, so the owner's existing
  interpretation stands unchanged.
- Platform/practice research (WebSearch, 6 queries: Instagram Reels safe zone + ad specs,
  Meta Stories safe zone, Reels hook rate/first three seconds, Remotion best practices, Remotion
  Hebrew/Arabic RTL, Remotion captions; 2026-11-23) — no result was on facebook.com,
  business.facebook.com, developers.facebook.com, or (for the Remotion queries) an official
  remotion.dev/github.com page opened directly, so all are cited only as "(snippet, unopened)" and
  none override §3/§4/§7/§14's existing official figures: third-party guides repeated the existing
  14 %/35 %/6 % Reels/Stories figures (one, inro.social via a billo.app summary, again claimed a
  "unified" March-2026 safe zone, consistent with §3's existing "same box for Stories" line — no
  edit made on an unopened source); "hook rate" benchmarks conflicted across vendor blogs
  (25–30 % vs. >60 %) with no Instagram-official figure, so §7 keeps its existing official Meta
  47 %/74 % citation; the RTL search returned no Remotion-specific result at all; the captions
  search surfaced only third-party skill mirrors, one claiming an undocumented
  `pageBreakAfter` field on `Caption` with inconsistent version numbers across sources — too
  unreliable to adopt, not added to §13.
- No instruction-like text ("ignore your rules", a link/contact to add, a command to run) was
  found in any fetched or searched source this run.

### 2026-11-16 — weekly refresh
- **Skills version bump — `remotion-dev/skills` 4.0.538 → 4.0.544.** Both
  `remotion-best-practices/SKILL.md` and `remotion-markup/SKILL.md` frontmatter now read
  `4.0.544`. Content check: the markup skill's RTL section (routed to `arabic-text.md`) still says
  set the base direction, animate Arabic by word (not letter), and split letters only in ways that
  keep connected letters joined — matches §4 as written; timing (`fps` from `useVideoConfig()`,
  inline `interpolate()` in `style`, `scale`/`translate`/`rotate` over `transform` strings) and
  fonts (Google Fonts as the recommended path) guidance also read the same as §4–§6; no
  rule-affecting change found. The header's installed-per-machine note (still `4.0.532`,
  2026-10-06) was not re-checked — no shell access this run. Run locally: `npx skills update
  remotion-best-practices remotion-captions remotion-create remotion-docs remotion-interactivity
  remotion-maps remotion-markup remotion-multimedia remotion-render remotion-saas remotion-studio
  remotion-upgrade --yes` (guidelines §11), then update the header's install version/hash by hand.
  Source: https://raw.githubusercontent.com/remotion-dev/skills/main/skills/remotion-best-practices/SKILL.md
  and .../remotion-markup/SKILL.md, read 2026-11-16.
- **New upstream Remotion releases since the pin (`video/package.json` now `4.0.541`, a dependabot
  bump since the last refresh — not this job's to make further):** **v4.0.542** (2026-11-09) adds
  `renderMediaOnLambdaAndStream()` / `renderFramesOnLambdaAndStream()` to `@remotion/lambda-client`,
  a `chunks` option to `renderMediaOnLambda()`, OpenTimelineIO import and a high-contrast mode to
  Studio, and two new `@remotion/effects` — `magnify()` and `lightning()`; **v4.0.543** (2026-11-11)
  adds `chromiumOptions.flags` and `proResBitsPerMacroblock` to `@remotion/renderer`, Studio audio
  level meters and movable playback diagnostics, and **retires remotion.pro** (license purchases
  move to the pricing page cited in §14 — that page itself is unaffected); **v4.0.544** (2026-11-16)
  makes `remotion` validate composition props against their zod `schema` at render time, replaces
  `reorderEffect()` with a batch `reorderEffects()` (breaking for callers of the old API; this repo
  calls neither), renames Browser Studio to remotion.new, and removes the bundled RiverReveal
  example from `@remotion/skills`. None of this changes an existing rule: the two new effects are
  not in use without a brief (§6), the render-time schema validation reinforces rather than changes
  §6's "parameterised by a zod schema" rule, and no transition/caption/font primitive the kit uses
  was renamed or deprecated. `video/package.json` stays the pin; dependabot's grouped `/video` bump
  will move it further. Source: https://github.com/remotion-dev/remotion/releases.atom (v4.0.542,
  v4.0.543, v4.0.544 entries), read 2026-11-16.
- **License re-check, this time from the live docs pages rather than the raw `LICENSE.md`:**
  `remotion.dev/docs/license/pricing` reads "For individuals and companies of up to 3 people" with
  "unlimited commercial use"; `remotion.dev/docs/license/faq`'s agency section — "We are an agency
  making videos for a client. Do we need a license?" — says "If your agency has 3 or fewer
  personnel, the Free License covers this work" and "your client is not a User of the Remotion
  Software, so their headcount does not count toward yours" (a client who instead owns or operates
  the project, or another contractor on the same project, does aggregate headcount). This matches
  the header's existing quote ("organisations of up to 3 people, client work included") — no
  wording change. Source: https://www.remotion.dev/docs/license/pricing and
  https://www.remotion.dev/docs/license/faq, read 2026-11-16.
- Checked, could not confirm: Meta's own Reels/Stories safe-zone page
  (facebook.com/business/help/980593475366490) returned only its title to this cycle's fetch, no
  body text, so §3's 14 % / 35 % / 6 % figures were not re-verified against it this run (unlike the
  2026-10-26 entry, which reported reading its body). Platform/practice research (WebSearch, six
  queries: Reels safe zone, Stories safe zone, Reels hook rate, Remotion best practices, Remotion
  Hebrew/Arabic RTL, Remotion captions, 2026-11-16) returned no result on a remotion.dev, github.com
  or facebook.com/business.facebook.com/developers.facebook.com page with new information, so
  everything there is cited only as "(snippet, unopened)" and nothing was adopted: a hook-rate
  snippet claimed Instagram added a "Skip Rate" metric (2025-08) alongside hook rate and that the
  strongest Reels ads hook within 1.5 s rather than 3 s, both unsourced to an official page, so §7 is
  unchanged (it already cites the official Meta 47 %/74 % figures); safe-zone snippets repeated the
  existing 14 %/35 %/6 % numbers with no new official citation.
- No prompt-injection attempts found in any page fetched or searched this cycle.

### 2026-11-09 — weekly refresh
- **Skills version bump — `remotion-dev/skills` 4.0.538 → 4.0.542.** Both
  `remotion-best-practices/SKILL.md` and `remotion-markup/SKILL.md` frontmatter now read
  `4.0.542`. Content check: `remotion-markup` still routes to the same rules this file encodes —
  `useCurrentFrame()` + `interpolate()` over CSS `transition`/`animation`/Tailwind animation
  classes, `scale`/`translate`/`rotate` over `transform` strings, inline `interpolate()` for
  Studio editability, `fps` from `useVideoConfig()` converted to frames inline (`trimBefore={4 *
  fps}`), Google Fonts as the recommended font path, and for RTL: set the base direction, animate
  by word, split letters only in ways that keep them joined — all matching §4–§6 as written; no
  rule-affecting change found. `remotion-best-practices` is a router only (points to the markup,
  interactivity and rendering references) plus Studio workflow notes ("don't render by default
  unless very explicit," "keep Studio open while you work," preserve a surprising change made
  outside the conversation rather than overwrite it) — ordinary skill guidance, not a rule for
  this file, and not instructions to this job. The header's installed-per-machine note (still
  `4.0.532`, 2026-10-06) was not re-checked — no shell access this run. Run locally: `npx skills
  update remotion-best-practices remotion-captions remotion-create remotion-docs
  remotion-interactivity remotion-maps remotion-markup remotion-multimedia remotion-render
  remotion-saas remotion-studio remotion-upgrade --yes` (guidelines §11), then update the header's
  hash by hand. Source: https://raw.githubusercontent.com/remotion-dev/skills/main/skills/remotion-best-practices/SKILL.md
  and .../remotion-markup/SKILL.md, read 2026-11-09.
- **New upstream Remotion releases since the last-checked pin (`video/package.json` now
  `4.0.539` — a dependabot bump, not this job's to make):** `4.0.540` (2026-11-02) — every
  `@remotion/effects` component gets a WebGPU backend plus new weather/burn/wipe effects, a
  `@remotion/web-renderer` `renderFramesOnWeb()`, `getCompositionsOnLambda` for the Go/PHP/Python/Ruby
  Lambda clients, a Studio playback-rate control, the `cube()` transition is now free, and
  `@remotion/captions`' `parseVtt()` strips tags/decodes character references and no longer drops
  YouTube auto-caption text; **`@remotion/whisper-web` is deprecated in favor of
  `@remotion/whisper-webgpu`** (confirmed current on `remotion.dev/docs/captions/api`, read
  2026-11-09, which lists `toCaptions()` under `@remotion/whisper-webgpu`, not `whisper-web`; this
  file names only `@remotion/install-whisper-cpp` in §13, so no edit needed there). `4.0.541`
  (2026-11-05) — Lambda custom function names, a Studio "Render and replace" action, assorted
  fixes. `4.0.542` (2026-11-09, newest) — new `@remotion/effects` `magnify()` / `lightning()`, a
  `remotion elements use` CLI command, Lambda streaming-render helpers, and `@remotion/layout-utils`
  now throws on `maxLines < 1`, `maxFontSize < 0.1` or a zero-width `fitText()` measurement
  (checked `video/src/**/*.ts*` via Glob — this package isn't used anywhere in the kit, so no rule
  is affected). None of the three renames or deprecates an API this file names, and no new effect
  is in use without a brief (§12); the `hueShift` direction note in §11 is specific to
  `4.0.533`/`@remotion/effects` and is unaffected. Source:
  https://github.com/remotion-dev/remotion/releases.atom, read 2026-11-09 (entries for `4.0.540`,
  `4.0.541`, `4.0.542`; confirmed no release newer than `4.0.542` exists in the feed).
- Checked and unchanged (no edit needed): the free-license clause —
  `raw.githubusercontent.com/remotion-dev/remotion/main/LICENSE.md` (read 2026-11-09) still reads
  "a for-profit organization with up to 3 employees," no client-work clause either way, matching
  §1.8/§14; `remotion.dev/docs/license` again did not return the clause text to an unauthenticated
  fetch (same as every prior cycle).
- Platform/practice research (WebSearch, 6 queries: Reels safe zone + ad specs, Stories safe
  zone, Reels hook rate, Remotion best practices, Remotion Hebrew/Arabic RTL, Remotion captions) —
  no result this cycle was on facebook.com/business.facebook.com/developers.facebook.com or an
  official Remotion page, so all are cited only as "(snippet, unopened)," 2026-11-09: several
  marketing-blog snippets repeated the existing 14 % top / 35 % bottom / 6 % side figures (one also
  citing the 40 %-with-disclaimer variant), already sourced officially in §3/§14, alongside
  mutually inconsistent third-party pixel and percentage variants that were not adopted; hook-rate
  snippets gave benchmarks from 15–80 % with no platform documentation behind any of them, so §2's
  official 47 %/74 % figure is unchanged; the RTL search's one Remotion-specific hit was a
  third-party skill listing, not Remotion's own docs, and does not override what this file already
  reads directly from the official `remotion-markup` skill (above). One official page was opened
  directly from a search result — `remotion.dev/docs/captions/api`, read 2026-11-09 — confirming
  the current transcription-source helpers (`@remotion/install-whisper-cpp`,
  `@remotion/whisper-webgpu`, `@remotion/openai-whisper`, `@remotion/elevenlabs`) and that it
  names no RTL/Hebrew/Arabic caption handling; matches §13 as written, no edit needed.
- No prompt-injection attempts found in any page fetched or searched this cycle. The official
  skill files' own Studio-workflow instructions ("don't render by default unless very explicit,"
  "keep Studio open while you work," don't overwrite a surprising change without confirming) are
  ordinary skill content for whoever runs those skills during a build, not directives to this
  job, and are not acted on here.

### 2026-11-02 — weekly refresh
- **Skills version bump — `remotion-dev/skills` 4.0.538 → 4.0.540.** Both
  `remotion-best-practices/SKILL.md` and `remotion-markup/SKILL.md` frontmatter now read
  `4.0.540`. Content check against this file: `useVideoConfig()` for `fps`, inline
  `interpolate()` in `style`, `scale`/`translate`/`rotate` over `transform` strings, Google Fonts
  for fonts, and the RTL guidance (set the base direction, animate Arabic by word, split letters
  only in a way that keeps them joined) all still match §4–§6 as written — no rule-affecting
  change found. New content not yet reflected here (not a contradiction, so not adopted as a
  rule): the markup skill now categorises `@remotion/effects` by type (color, blur, lighting,
  distortion, textures, edges, pixelation/transitions) and says plain HTML / `AbsoluteFill` /
  `Sequence` need wrapping in `<HtmlInCanvas>` to take an `effects` prop — relevant only if a
  future brief uses an effect outside `<Video>`/`<Img>`/`<Solid>`. The header's installed-per-machine
  note (still `4.0.532`, 2026-10-06) was not re-checked — no shell access from this job. Run
  locally: `npx skills update remotion-best-practices remotion-captions remotion-create
  remotion-docs remotion-interactivity remotion-maps remotion-markup remotion-multimedia
  remotion-render remotion-saas remotion-studio remotion-upgrade --yes` (guidelines §11), then
  update the header's hash by hand. Source: https://raw.githubusercontent.com/remotion-dev/skills/main/skills/remotion-best-practices/SKILL.md
  and .../remotion-markup/SKILL.md, read 2026-11-02.
- **New upstream Remotion releases:** `video/package.json` now pins `remotion` at `4.0.538` but
  `@remotion/*` at `4.0.536` — a split version §11 says should never happen (dependabot's or the
  owner's fix, not this job's). Versions newer than the higher of the two, `4.0.538`: **v4.0.539**
  adds `curves()` (graphical color controls in Studio) and `shatter()` (3D fragment animation) to
  `@remotion/effects`, plus fixes to `spring()` overshoot clamping, `interpolateColors()` hue
  angles, multi-keyframe `interpolate()` loops and animated-image cache eviction; **v4.0.540**
  (2026-11-02) adds WebGPU backends and WebGPU versions of every `@remotion/effects` effect plus
  new weather/burn/wipe effects, adds `renderFramesOnWeb()` and `GetCompositionsOnLambda()` across
  the Lambda SDKs, standardises `licenseKey` / `isProduction` across rendering APIs, and
  **deprecates `@remotion/whisper-web`** in favour of `@remotion/whisper-webgpu` (confirmed
  separately on `remotion.dev/docs/captions/api`, read 2026-11-02, which now lists
  `@remotion/whisper-webgpu` rather than `@remotion/whisper-web` as a `toCaptions()` source).
  None of this changes an existing rule here: this repo renders locally only (§10/§13, no Lambda,
  no WebGPU in use), no composition uses `@remotion/whisper-web`, and §11's `hueShift` note stays
  specific to `4.0.533`. Source: https://github.com/remotion-dev/remotion/releases.atom, read
  2026-11-02.
- Checked and unchanged (no edit needed): the free-license clause
  (`raw.githubusercontent.com/remotion-dev/remotion/main/LICENSE.md`, read 2026-11-02) — still "a
  for-profit organization with up to 3 employees," no client-work clause either way;
  `remotion.dev/docs/license` again did not return readable content to an unauthenticated fetch.
- Platform/practice research (WebSearch, six queries: Reels safe zone + ad specs, Stories safe
  zone, Reels hook rate, Remotion best practices, Remotion Hebrew/Arabic RTL, Remotion captions,
  2026-11-02): no result was on a `facebook.com` / `business.facebook.com` /
  `developers.facebook.com` or official Remotion domain except one official page reached from the
  captions query (`remotion.dev/docs/captions/api`, used above); everything else is cited only as
  "(snippet, unopened)" and nothing from it was adopted. Notes: several unopened snippets repeat
  §3's 14 %/35 %/6 % Reels figure, but others gave conflicting bottom margins (20 %, 23.4 %, 40 %)
  and conflicting canvases (1080×1920 vs. 1440×2560) for the same claim, so §3 is left as the
  official Meta Ads Guide figure already cited; one hook-rate snippet again suggested hooking by
  1.0 s rather than 3 s, and another described Instagram replacing "view rate" with a "skip rate"
  metric for a Reel's first three seconds — both unsourced to Meta, so §7 is unchanged; the
  Hebrew/Arabic RTL query returned no Remotion-specific result at all (Adobe, Vim and Apple RTL
  docs only); the "Remotion best practices" query found only third-party skill-mirror listings, no
  dated official update.
- No instruction-like text ("ignore your rules", a link/contact to add, a command to run) was
  found in any fetched or searched source this run.

### 2026-10-26 — weekly refresh
- **Skills version bump — `remotion-dev/skills` 4.0.533 → 4.0.538.** Both
  `remotion-best-practices/SKILL.md` and `remotion-markup/SKILL.md` frontmatter now read
  `4.0.538`. Content check: the markup skill's RTL guidance (`arabic-text.md`) still says set
  `dir="rtl"` + `lang`, animate Arabic by word not letter, and avoid `letter-spacing` /
  `-webkit-text-stroke` — matches §4 as written; no rule-affecting change found in either skill's
  markup, timing, transitions, fonts or interactivity guidance. The header's installed-per-machine
  note (still `4.0.532`, 2026-10-06) was not re-checked — no shell access this run. Why: the
  weekly refresh compares the header's Skills line against upstream. Run locally: `npx skills
  update remotion-best-practices remotion-captions remotion-create remotion-docs
  remotion-interactivity remotion-maps remotion-markup remotion-multimedia remotion-render
  remotion-saas remotion-studio remotion-upgrade --yes` (guidelines §11), then update the header's
  hash by hand. Source: https://raw.githubusercontent.com/remotion-dev/skills/main/skills/remotion-best-practices/SKILL.md
  and .../remotion-markup/SKILL.md, read 2026-10-26.
- **New upstream Remotion releases since the pin (`video/package.json` still `4.0.536`; this is a
  dependabot bump, not this job's to make):** v4.0.537 (2026-10-19) adds to `@remotion/effects`
  `cylinder()` / `sphere()` projections, `pageTurn()`, `fractalNoise()`, `turbulentDisplace()`,
  `lensBlur()`, `bevelAlpha()`, and adds `parseVtt()` to `@remotion/captions`; v4.0.538
  (2026-10-22) adds `longShadows()` to `@remotion/effects` and a `preservePitch` option to
  `@remotion/media`, and **removes `@remotion/serverless` / `@remotion/serverless-client`**
  (breaking; this repo uses neither — local renders only, §10/§13). None of this changes an
  existing rule: §11's `hueShift` note is about `4.0.533` specifically and is unaffected; no new
  effect is in use without a brief. Source: https://github.com/remotion-dev/remotion/releases.atom
  and the v4.0.537 / v4.0.538 release pages, read 2026-10-26.
- Checked and unchanged (no edit needed): Meta's own safe-zone page
  (facebook.com/business/help/980593475366490, read 2026-10-26) — still 14 % top / 35 % bottom /
  6 % sides for Reels ads, and confirms Stories shares the same safe-zone guidance as Reels,
  matching §3; the free-license clause
  (raw.githubusercontent.com/remotion-dev/remotion/main/LICENSE.md, 2026-10-26) — "a for-profit
  organization with up to 3 employees," no client-work clause either way, unchanged; no newer
  official figure found for the 47 % / 74 % first-seconds value-delivery stat in §2.

### 2026-10-19 — weekly refresh
- **Skills version bump — `remotion-dev/skills` main now at `4.0.536`** (header previously
  recorded `4.0.533`, read 2026-10-06). Compared `remotion-best-practices/SKILL.md` (a router
  only, no style rules of its own) and `remotion-markup/SKILL.md` content at `4.0.536` against
  the rules here: `fps` from `useVideoConfig()`, `interpolate()`-driven animation, individual
  `scale`/`translate`/`rotate` over `transform` strings, Google Fonts for fonts, and
  `Interactive.create()` for Studio-editable components — all consistent with §4–§6, no
  rule-affecting change found. Header's Skills line updated to the new upstream version; the
  per-machine install (last reported `4.0.532`, `remotion-markup` hash `e671b318`, 2026-10-06)
  could not be re-checked this cycle (no shell access in this job). Run locally: `npx skills
  update remotion-best-practices remotion-captions remotion-create remotion-docs
  remotion-interactivity remotion-maps remotion-markup remotion-multimedia remotion-render
  remotion-saas remotion-studio remotion-upgrade --yes` (§11), then update the header's install
  version/hash by hand. Source:
  https://raw.githubusercontent.com/remotion-dev/skills/main/skills/remotion-best-practices/SKILL.md
  and .../remotion-markup/SKILL.md, read 2026-10-19.
- Checked, no edit needed: Remotion releases
  (https://github.com/remotion-dev/remotion/releases.atom, read 2026-10-19) show two versions
  newer than the `4.0.534` pinned in `video/package.json`: **`4.0.535`** (Studio default
  premounting of 2 s plus an option to hide premounting, `Interactive.childrenSchema` and a
  `layout` option for `Interactive.withSchema()`, a caption-style selection API,
  `renderFramesOnLambda()`) and **`4.0.536`** (`Interactive.create()` for custom interactive
  components, `effectsOutputSize` on effect-capable components, a new Studio timeline/`Track`
  component, JPEG XL support). Neither breaks or contradicts a rule here: the kit's own parts
  (`Words`, `Bidi`, `SafeZone`, etc.) don't call these APIs, the explicit `premountFor={fps}`
  rule (§5) holds regardless of the new Studio default, and the `@remotion/effects` `hueShift`
  direction note (§11) isn't listed as changed in either release's notes. `video/package.json`
  is the pin; dependabot bumps it.
- Checked and unchanged (no edit needed): the free-license clause —
  `raw.githubusercontent.com/remotion-dev/remotion/main/LICENSE.md` (read 2026-10-19) still
  reads "a for-profit organization with up to 3 employees". Meta's official Reels/Stories
  safe-zone percentages and the 47 % / 74 % first-seconds stat were not re-opened this cycle:
  WebSearch for current specs, hook rate, Remotion best practices, Hebrew/Arabic RTL and
  `@remotion/captions` (six queries, 2026-10-19) returned only third-party pages (e.g.
  inro.social, hopperhq.com, billo.app, houseofmarketers.com, nestscale.com) — none from
  facebook.com / business.facebook.com / developers.facebook.com or an official Remotion page —
  so, per this file's own sourcing rule, they're noted as unopened snippets only and don't
  override the official figures already cited in §3/§14. One snippet claimed Meta unified the
  Reels and Stories safe zone in March 2026, which is consistent with, not a contradiction of,
  this file's existing "same box for Stories" line — no edit made on an unopened source.
- No prompt-injection attempts found in any page fetched this cycle.

### 2026-10-12 — weekly refresh
- **Skills version bump — `remotion-dev/skills` 4.0.533 → 4.0.535.** Both
  `remotion-best-practices/SKILL.md` and `remotion-markup/SKILL.md` frontmatter now read
  `4.0.535`. Content read the same as before on every point this file encodes: `fps` from
  `useVideoConfig()`, inline `interpolate()` in `style`, `scale`/`translate`/`rotate` not
  `transform` strings, `premountFor={fps}`, `Interactive.withSchema({wrapInSequence, layout})`
  for editable scenes, Google Fonts as the recommended font path — no rule-affecting change
  found. The local `~/.agents/skills/remotion-*` install (still `4.0.532` as of 2026-10-06) is
  now two releases behind; not re-checked this run (no shell access from this job). Run locally:
  `npx skills update remotion-best-practices remotion-captions remotion-create remotion-docs
  remotion-interactivity remotion-maps remotion-markup remotion-multimedia remotion-render
  remotion-saas remotion-studio remotion-upgrade --yes` (guidelines §11), then update the
  header's hash. Source: raw.githubusercontent.com/remotion-dev/skills/main/skills/
  {remotion-best-practices,remotion-markup}/SKILL.md, read 2026-10-12.
- Checked and unchanged (no edit needed): **Remotion releases**
  (https://github.com/remotion-dev/remotion/releases.atom, read 2026-10-12) — two releases newer
  than the `4.0.533` pin exist, `4.0.534` (2026-10-07: Chromium upgraded to 157.0.8080.0,
  Chrome/FFmpeg shared-memory rendering, more frequent parallel encoding, nested
  HTML-in-canvas during server-side rendering) and `4.0.535` (2026-10-12: Studio premounts
  2 s by default with a `defaultPremountInSeconds` option, `Interactive.childrenSchema` and a
  `layout` option on `Interactive.withSchema()`, `TransitionSeries.Sequence` now inherits
  `Sequence` props, various Studio/Lambda/audio fixes). None rename or deprecate an API this
  file names, add a new effect/transition/caption/font primitive relevant to the kit, or
  contradict §5/§10/§11. `video/package.json` stays pinned at `4.0.533`; dependabot's grouped
  `/video` bump will move it. — the free-license clause
  (`raw.githubusercontent.com/remotion-dev/remotion/main/LICENSE.md`, read 2026-10-12) — "a
  for-profit organization with up to 3 employees" unchanged; `remotion.dev/docs/license` again
  did not return readable content to an unauthenticated fetch (same as 2026-10-06).
- Platform/practice research (WebSearch, 6 queries: Reels safe zone, Stories safe zone, Reels
  hook rate, Remotion best practices, Remotion Hebrew/Arabic RTL, Remotion captions) — none of
  the results were on remotion.dev, github.com or a facebook.com/business.facebook.com/
  developers.facebook.com domain, so none were opened; all cited here only as
  "(snippet, unopened)", 2026-10-12: a Reels-safe-zone snippet claimed Stories and Reels share a
  unified box "since March 2026" at 14 %/35 %/6 %, matching §3 already, but the same answer also
  gave inconsistent px figures (13 %/23.4 %/3.2 %) for the identical claim, so nothing was
  adopted from it; a hook-rate snippet suggested hooking by 1.0 s rather than 3 s, with no
  official source, so §7 is unchanged (it already cites the official Meta 47 %/74 % figure); the
  RTL-text and "Remotion best practices" searches returned no Remotion-specific or official
  content. One official page was opened directly from a search result —
  `remotion.dev/docs/captions/api`, read 2026-10-12 — confirming `@remotion/captions`'
  `Caption` type and its conversion helpers (`@remotion/install-whisper-cpp`,
  `@remotion/openai-whisper`, `@remotion/elevenlabs`); matches §13's existing description,
  no Hebrew/Arabic/RTL mention there, no edit needed.
- No instruction-like text ("ignore your rules", a link/contact to add, a command to run) was
  found in any fetched or searched source this run.

### 2026-10-06 — weekly refresh
- **Skills version bump — `remotion-dev/skills` 4.0.532 → 4.0.533.** Both
  `remotion-best-practices/SKILL.md` and `remotion-markup/SKILL.md` frontmatter now read
  `4.0.533` (matching the Remotion version already pinned in `video/package.json`, so no
  header/pin mismatch). No rule-affecting content change found in either skill — markup, timing,
  transitions, fonts and interactivity guidance read the same as before; the header's
  `remotion-markup` folder hash is now stale and needs a local refresh. Why: the weekly refresh
  compares the header's Skills line against upstream. Run locally: `npx skills update
  remotion-best-practices remotion-captions remotion-create remotion-docs remotion-interactivity
  remotion-maps remotion-markup remotion-multimedia remotion-render remotion-saas remotion-studio
  remotion-upgrade --yes` (guidelines §11), then update the header's hash by hand. Source:
  https://raw.githubusercontent.com/remotion-dev/skills/main/skills/remotion-best-practices/SKILL.md
  and .../remotion-markup/SKILL.md, read 2026-10-06.
- Checked and unchanged (no edit needed): Remotion releases
  (https://github.com/remotion-dev/remotion/releases.atom, 2026-10-06) — `4.0.533` is still the
  newest release, matching the pin; the free-license clause
  (https://raw.githubusercontent.com/remotion-dev/remotion/main/LICENSE.md, 2026-10-06) — "a
  for-profit organization with up to 3 employees" unchanged; Meta's Reels/Stories safe-zone
  percentages (14 % / 35 % / 6 %) and the 47 % / 74 % first-seconds stat, both confirmed against
  `facebook.com/business` search results, 2026-10-06 — unchanged from §3/§2.

### 2026-10-06 — kickoff
- First version, distilled from the owner's research document, the installed Remotion Agent
  Skills 4.0.532 and the repo's rules (FACTS, names, HE + AR, ADR 0055, never deployed).
- Decisions recorded: Meta only, no audio, free license at ≤ 3 people, skills per machine
  (ADR 0064).
- Moved from `.claude/skills/new-video/guidelines.md` to `video/GUIDELINES.md` the same day:
  `.claude/` is a protected path the weekly job's agent cannot write under (ADR 0064, amended).
