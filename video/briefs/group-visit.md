# Brief — A group visit: tour, coffee and stories (`group-visit`)

*Written 2026-11-03 with the `new-video` skill · type: venue offer for organised groups, real
footage (drone + a group visit's photos) · status: draft → approved (Gate 1 2026-11-03) → built → reviewed
(Gate 2) → rendered → shared*

> This file is the complete prompt. A build session reads **`video/GUIDELINES.md`
> first**, then follows this brief shot by shot. Nothing on screen that is not written here.

> **Depends on a FACTS line.** The offer is not in `FACTS.md` yet. The build PR adds the line
> under "Facts used" (owner's answers, 2026-11-03) in the same PR, before any copy cites it.

## Spec

- **Composition ids:** `group-visit-he-place`, `group-visit-he-story` now; `group-visit-ar-place`, `group-visit-ar-story` in the Arabic pass (one `<Folder name="GroupVisit">`)
- **Size / fps / length:** 1080 × 1920 · 30 fps · 30 s = 900 frames · 9:16 only (the `wa` channel's `ig-reel` preset; WhatsApp status and chats). No 4:5 re-layout
- **Languages:** Hebrew first, Arabic later **in this brief** (owner, 2026-11-03): a staging order, never a release. Nothing is shared before the Arabic exists and the owner (the Arabic reader) has signed it off
- **Audio:** none (guidelines §1.6). WhatsApp viewers often play with sound on; the reel is silent-safe anyway
- **Rules:** guidelines §3 (safe zone: `ZONE`, `<SafeZone />` on in Studio), §4 (type, RTL), §5 (motion), §6 (compose from the kit), §8 (a small source is a card) — as read on 2026-11-03 from `main` at `d68a8ea`; the guidelines win where this brief and they diverge
- **Facts:** only the lines cited below. Nothing invented, no prices, **no group-size number** (owner, 2026-11-03: FACTS bans a capacity number; the targeting is who the owner sends it to). No names: not Nimer (owner, 2026-11-03: "a third-generation fisherman"), not the visiting group, not the speaker in the talk photo

## Goal

Show organisers of group outings (retiree and community clubs, associations, tour organisers) that
a visit to Lev Yam is built from four options they combine: a tour of the fishermen's village,
coffee facing the sea, the village's stories, and a third-generation fisherman telling his own
story. **The one ask:** "כתבו לנו בוואטסאפ" / "اكتبوا لنا على واتساب" → WhatsApp `972506669138`,
shown as 050-666-9138 so the ask survives forwarding.

## Facts used (source · line)

**The new FACTS line** (to `FACTS.md` § שירותים, in the build PR — owner's answers 2026-11-03):

> - **ביקור קבוצתי** — אפשרויות שמשלבים לפי בחירה, אחת או כולן יחד: סיור בכפר הדייגים · קפה
>   בלב ים · סיפורים על הכפר — הדייגים, ההיסטוריה, האתגרים וההזדמנויות · סיפור חיים של דייגים
>   מהכפר (נימר ג'רבאן, דייג דור שלישי, מספר את שלו). מתאים לקבוצות — בלי מספר משתתפים (ראו
>   "קיבולת"). הזמנה בוואטסאפ. (הבעלים, 2026-11-03)

| On screen | Source |
|---|---|
| "לב ים" | `FACTS.md` § זהות: השם |
| "כפר הדייגים של ג'סר א-זרקא" | `FACTS.md` § מיקום והגעה: "כפר הדייגים, ג'סר א-זרקא" |
| "מגיעים כקבוצה?" · "הנה מה מחכה לכם:" | `FACTS.md` § המתחם (capacity): "מתאים לקבוצות בגדלים שונים"; the new line |
| "לכפר הזה יש סיפור. הוא מתחיל בשם." (hook 1B) | the new line ("סיפורים על הכפר"); the name's meaning is § הכפר › השם והגשר — told on the visit, not on screen |
| "סיור בכפר הדייגים" | `FACTS.md` § שירותים: "סיורים בכפר הדייגים"; the new line |
| "קפה מול הים" | the new line ("קפה בלב ים"); § המתחם: "פרגולה מול הים" |
| "סיפורים על הכפר" · "הדייגים, ההיסטוריה, האתגרים וההזדמנויות" | the new line, verbatim (owner, Gate 2, 2026-11-03) |
| "סיפור חיים של דייגים" | the new line: "סיפור חיים של דייגים מהכפר" (no one named on screen) |
| "הביקור שלכם, בהרכבה שלכם" | the new line: "אפשרויות שמשלבים לפי בחירה, אחת או כולן יחד" |
| "כתבו לנו בוואטסאפ" · 050-666-9138 | `FACTS.md` § זהות: וואטסאפ `972506669138`; § שירותים: "הזמנה: הודעת וואטסאפ" |

Missing: none, once the new line is in. No seasonal fact (no hours, days or dates).

## Assets (by media ID)

The new Inbox files got their IDs **at the sort** (`media-intake`, `scripts/media-inbox.py`) in the
build session, never from a filename. Each gets a record in `content/media.json` and a register
row in the fence. Cuts go through `scripts/media.sh` (EXIF stripped; WhatsApp copies get its
clean-up pass) into `video/public/photos/`, each a rendition on its record.

| Shot | Media ID | Source | People / consent | Why this one · crop / framing |
|---|---|---|---|---|
| 1A, 6 | `2026-10-beach-07` (picked) | 4K vertical clip, 16.9 s | not-recognisable / none | a fisherman paddling out at golden hour. Full-frame and sharp; the reel's one native-vertical live shot. 1A uses s 2.0–5.3, shot 6 a later stretch (s 9.0–12.7) so the two never look alike |
| 1B | `2026-11-aerial-11` (the stream-mouth still) | 2000 × 1500, WhatsApp copy | none | the stream mouth, the little bridge, the dunes. Full-frame cut ≈1.28× up, `KenBurns` ≤ 1.05 (flag softness at Gate 2; fallback: a card) |
| 2 | `2026-10-team-day-06` (picked) | 4032 × 3024 | adults / **social** | a big group under the pergola. Full-frame (a downscale) |
| 3 (card 1) | `2026-11-aerial-05` (drone clip) | 848 × 478 clip, WhatsApp copy | none | the harbour with the boats, s 12–16 · **clip card** 950 wide (≈1.1×) |
| 4 | `2026-10-kitchen-04` (picked) | 2730 × 1536 | none / none | a cup of coffee on the table, sea and reeds behind. Full-frame (≈1.25×), `objectPosition` on the cup |
| 5 | `2026-11-group-visit-02` (the talk indoors) | 665 × 1182 | adults / **social** | a speaker and the group in the decorated room · photo card 560 wide (a downscale) |
| 7 | `2026-11-group-visit-03` (group on the sand) | 768 × 1024 | adults / **social** | the group together on the beach · photo card 620 wide |
| 8 | `2026-11-aerial-06` (drone clip, the sign) | 848 × 478 clip, WhatsApp copy | none | starts at the Lev Yam sign on the house and pulls back over the village, s 0–2.5 · clip card 950 wide |
| 9 | `brand-logo-mono` (`site/logo.png`, mapped) | | | the end card |

- **Why cards:** the drone clips and the group photos are small (the 848 × 478 WhatsApp copies;
  665–768 px exports). Full-frame they would upscale 1.9–4× (guidelines §8). As cards they are
  ~1:1 or downscaled, so they stay sharp. The postcard deck on cream is the owner's choice
  (2026-11-03). Full-frame beats use only the sharp sources.
- **Where the cuts go (build, 2026-11-03):** the stills are small JPEGs, committed to
  `video/public/photos/` as renditions on their records — `stream-mouth.jpg`, `group-pergola.jpg`,
  `coffee-sea.jpg` (preset `story`, 1080 × 1920) and `group-talk.jpg`,
  `group-sand.jpg` (new preset `reel-card`, 600 × 800). The three clips are cut into the
  **gitignored** `video/public/private/group-visit/` — `fisherman.mp4` (`ig-reel`), `harbour.mp4`
  and `sign.mp4` (new preset `reel-card-clip`, 848 × 476) — because media.sh cuts a clip at its full
  length (17–67 s) and the repo is public and size-bound, as `team-day-guests` did. A fresh clone
  re-cuts them from the fence with the commands in the Log. The two new presets are in
  `content/channels.json`, the one home of sizes.
- **Swap later:** if the drone's originals reach the Inbox, shots 3 and 8 may go full-frame by a
  copy change; the brief needs no re-approval for that swap alone.

## Kit addition

`PhotoCard` (in `parts.tsx`, from `strategy-day-by-the-sea`) shows an `<Img>`. Add a **clip
source** to the same part (a `clip` prop, or a sibling `ClipCard` sharing its frame): `<Video>`
from `@remotion/media`, `muted`, `trimBefore` from a `from` prop (the beat's sequence ends the cut), `premountFor={fps}`,
`objectFit: "cover"` inside the same stamp border. Card geometry as in `strategy-day`: 16:9 cards
950 wide, portrait cards 560–620, centred on **y 520**. Captions are bottom-anchored in `ZONE`
(≤ y 1248), never over a card, and never in the right rail.

## Shots

Frame counts at 30 fps; transitions are 15 frames and shorten the timeline; overlays do not.
Total: 100 + 90 + 120 + 90 + 100 + 110 + 80 + 75 + 150 − 15 (`heartZoom`) = **900**.

| # | Seconds (frames, absolute) | Beat | HE copy (exact) | AR copy (exact) | Asset | Kit motion / transition in |
|---|---|---|---|---|---|---|
| 1A | 0–3.3 (0–99) | HOOK **place** | `Pill` "לב ים" · headline "כפר הדייגים של ג'סר א-זרקא" | [AR pass] | `beach-07` full-frame | the clip moves at frame 0; hero `Words` from frame 0 (word 1 in at 0, word 2 mid-rise); `Pill` from 14 (landed by 30); `Scrim` bottom |
| 1B | 0–3.3 (0–99) | HOOK **story** | headline "לכפר הזה יש סיפור. הוא מתחיל בשם." · `Pill` "לב ים · כפר הדייגים" | [AR pass] | stream-mouth still full-frame | `KenBurns` 1.00 → 1.05 from frame 0; `Words` from 0; `Pill` from 14 (landed by 30) |
| 2 | 3.3–6.3 (100–189) | THE GROUP | headline "מגיעים כקבוצה?" · body "הנה מה מחכה לכם:" | [AR pass] | `team-day-06` full-frame | hard cut; `KenBurns` ≤ 1.06; headline `Words` from local 0, body `Rise` from 35 |
| 3 | 6.3–10.3 (190–309) | OPTION · TOUR | "סיור בכפר הדייגים" | [AR pass] | harbour drone clip → clip card (+1.5°), alone for the whole beat | hard cut to the cream deck; clip card lands local 0–16 and plays; caption `Words` from 10 |
| 4 | 10.3–13.3 (310–399) | OPTION · COFFEE | "קפה מול הים" | [AR pass] | `kitchen-04` full-frame | hard cut; `KenBurns` 1.00 → 1.06; the line at the **top** of `ZONE` under a top `Scrim`, so the cup stays clear (owner, Gate 2); `Words` from local 0 |
| 5 | 13.3–16.7 (400–499) | OPTION · STORIES | headline "סיפורים על הכפר" · body "הדייגים, ההיסטוריה, האתגרים וההזדמנויות" | [AR pass] | talk-indoors photo → card 560 (+1°) | hard cut to cream; card lands 0–16; headline `Words` from 10, body `Rise` from 40 |
| 6 | 16.7–20.3 (500–609) | OPTION · FISHERMAN | "סיפור חיים של דייגים" | [AR pass] | `beach-07` full-frame (s 9.0–12.7) | hard cut; `Words` from local 0; `Scrim` bottom |
| 7 | 20.3–23.0 (610–689) | ALL TOGETHER | "הביקור שלכם, בהרכבה שלכם" | [AR pass] | group-on-sand photo → card 620 (−1.5°) | hard cut to cream; card lands 0–16; `Words` from 10; `Accent` under |
| 8 | 23.0–25.5 (690–764) | THE PLACE | "לב ים · כפר הדייגים, ג'סר א-זרקא" | [AR pass] | sign drone clip → clip card (+1°) | hard cut; card lands 0–16, the clip pulls back from the sign; `ZoneBlock` body line from 10 |
| 9 | 25.0–30.0 (750–899) | END CARD | title "בואו נתכנן את הביקור שלכם" · line "כתבו לנו בוואטסאפ" · "050-666-9138" in `<bdi dir="ltr">` | [AR pass] | `site/logo.png` on cream | `heartZoom` in (15 f); `SignOff` with `fitZone`; everything has landed by local frame 45 (global 795); **frames 795–899 hold still** (≥ 1.5 s) |

Everything after shot 1 is shared by both hooks. The Lev Yam sign in shot 8 is footage, not a
logo intro (it comes at 23 s). Type uses the kit's `TYPE` tokens only; no scene-local size.

## Copy entries

`video/src/copy/he.ts` (now) and `ar.ts` (Arabic pass) each get a `groupVisit` entry: a new
`GroupVisitProps` zod schema in `video/src/levyam/group-visit/schema.ts`, `hook: "place" | "story"`.
Every line above is verbatim; the Arabic lines carry `// [ar-draft]` until the owner signs them off.

## Acceptance (this reel's additions to `review.md`'s standard checks)

- [ ] Every fact on screen matches the Facts table, and the new FACTS line is in the same PR
- [ ] No number of people anywhere (screen, copy file, brief)
- [ ] No name on screen: not Nimer, not the group, not the speaker
- [ ] Both hooks have their first word in on frame 0 over a moving image (1A clip, 1B Ken Burns), and "לב ים" is on screen by frame 30
- [ ] No logo before the end card (the sign in shot 8 is in the footage, at 23 s)
- [ ] The drone clips and the group photos appear **whole, as cards**, sharp at 1080 wide; only `beach-07`, `team-day-06`, `kitchen-04` and the stream still are full-frame. Flag the still's softness at Gate 2
- [ ] Shots 1A and 6 use visibly different stretches of `beach-07`
- [ ] Every group photo's record reads consent `social` before the render
- [ ] Captions inside `ZONE`, below the cards; none in the right rail; never two captions on screen at once
- [ ] The end card holds still for its last 45 frames and says the ask in words, with the number
- [x] Arabic built and signed off by the owner before anything is shared (2026-11-03)

## Render matrix

| Composition | File |
|---|---|
| `group-visit-he-place` | `out/group-visit-he-place.mp4` + `out/group-visit-he-cover.png` |
| `group-visit-he-story` | `out/group-visit-he-story.mp4` |
| `group-visit-ar-place` (Arabic pass) | `out/group-visit-ar-place.mp4` + `out/group-visit-ar-cover.png` |
| `group-visit-ar-story` (Arabic pass) | `out/group-visit-ar-story.mp4` |

Cover still: shot 7 with its card landed (≈ frame 660), headline inside the centre 4:5 crop
(y 285–1635).

## Out of scope for this reel

- A group-size number — FACTS bans it; the owner targets by recipient
- Any price, hours, dates, a menu or food beyond the coffee
- Nimer's name or face, the visiting group's name, the speaker's name
- Sound, voice-over, music; English; a 4:5 feed version
- A second ask (site URL, Instagram, "reply to this message")
- The horse-on-the-beach and breakwater drone clips (kept for another reel)

## Log

- 2026-11-03 — brief written with the owner. Offer = four options combined at will; no
  group-size number; consent `social` for the group-visit photos; audience group organisers; ask =
  WhatsApp + number; postcard deck for the small drone copies; HE first, AR later; hooks place +
  fact, both carrying "לב ים"; Nimer unnamed; coffee = `kitchen-04` from `10 Picked`. Gate 1:
  approved as written by the owner; shot 6 keeps the later stretch of `beach-07`
  (`2026-10-harbour-04` considered and left out).
- 2026-11-03 — built in the same session. Intake: the 21 new Inbox files sorted (IDs
  `2026-11-group-visit-01…09`, `2026-11-aerial-01…11`, `2026-11-venue-01`; register rows in the
  fence; the 184-file migration backlog left for `content-week`). Records added for the nine media
  the reel uses. Cuts: `media.sh` → `video/public/photos/` (stills) and the gitignored
  `video/public/private/group-visit/` (clips) — re-cut on a fresh clone with
  `scripts/media.sh 2026-11-aerial-05 "<fence>/Media/10 Picked/2026-11-aerial-05.mp4" video/public/private/group-visit reel-card-clip=harbour`,
  the same for `2026-11-aerial-06` (`=sign`) and `2026-10-beach-07` (`.mov`, `ig-reel=fisherman`).
  The WhatsApp drone copies decode at 848 × 478, so `reel-card-clip` is **848 × 476** (H.264 4:2:0
  needs even sides). Kit: `PhotoCard` takes a clip (`clipFrom` at first — renamed `clip` + `from` at /simplify), `Clip` takes `from`. The hook-1A
  text is the headline size, not hero (five words at 170 px would fill the zone). The quoted names
  in hook 1B are joined with no-break spaces (§4).
- 2026-11-03 — Gate 2, first pass: shot 2 (`team-day-06`, adults / social) and the talk photo
  (consent covers that day and the speaker) confirmed by the owner. Text reworked beat by beat
  with the owner: hook 1B became a teaser ("לכפר הזה יש סיפור. הוא מתחיל בשם.", hook renamed
  `fact` → `story`), beats 2, 5, 6, 7 and the end title rewritten; 1A, 3, 4, 8 kept. The FACTS line
  widened to the owner's words for the stories and the fishermen. Re-review follows.
- 2026-11-03 — Gate 2: **Hebrew approved by the owner**, with three polish changes the reviewer had
  flagged and the owner chose: hook 1B a second, taller bottom scrim (line 1 contrast 3.3 → 7.6:1);
  shot 4's line at the top of `ZONE` (an exception to "captions mid-frame, y ≈ 1000–1250", owner's
  choice for this beat, not a new pattern); shot 3 the harbour clip card alone (the path photo
  `2026-11-group-visit-07` dropped, its cut and record removed — the original stays in `10 Picked`).
  Reviewer re-check: both Hebrew compositions PASS.
- 2026-11-03 — Arabic pass: `ar.ts` `groupVisit`, written natively in Levantine from the approved
  Hebrew, every line `[ar-draft]`; compositions `group-visit-ar-place` / `-ar-story` added. The
  end card shows the logo's Hebrew wordmark, as in `team-day-guests` (owner's call there).
- 2026-11-03 — Arabic reviewed (both PASS: joined, word-by-word, RTL, ≥ 84 / 44 px, line-height
  ≥ 1.4) and **signed off by the owner**. Changed at sign-off: "هاد اللي بيستنّاكم:" (unambiguous,
  as in the weekend reel), "حكاية حياة صيادين" (closer to the Hebrew), "خلّينا نخطّط لزيارتكم";
  the `[ar-draft]` marks removed. Not rendered yet — Gate 3 is the MP4 on the owner's phone.
- 2026-11-03 — gate step 1 (`/simplify`): applied — `MediaBeat` takes `anchor` + `scrim` (defaults
  unchanged; shot 4 uses it), `PhotoCard` takes `clip` + `from` (the name `Clip` uses), one
  `Caption` with two tones instead of two near-copies, named `HARBOUR_FROM`, stale comments fixed;
  stills byte-identical before and after. **Deferred (follow-ups):** (a) this reel is the third
  copy of the WhatsApp end card — add it to `strategy-day-by-the-sea`'s follow-up (a), with one
  shared `cta` schema + phone constant; (b) the 520 card centre as a theme token (with that brief's
  (c)); (c) Tier A: a "fit inside, never upscale" preset shape and even-side rounding in
  `scripts/media.sh` (and an odd-size check for video presets in `check-content.mjs`), replacing
  the source-sized `reel-card` / `reel-card-clip`; (d) Tier A: `media.sh --from/--length` so clips
  are cut to the seconds used; (e) a `noWidow` option on `Words` so no-break spaces go back to
  names only (changes approved frames — pixel-diff every reel); (f) hook 1B keeps its stacked
  scrim (a single taller one lowers the contrast the owner approved).
