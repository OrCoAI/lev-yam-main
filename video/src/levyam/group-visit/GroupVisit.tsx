import { TransitionSeries } from "@remotion/transitions";
import { AbsoluteFill, useVideoConfig } from "remotion";
import { Accent, Clip, KenBurns, MediaBeat, PhotoCard, Pill, Rise, Scrim, SignOff, Words, ZoneBlock } from "../parts";
import { SafeZone } from "../SafeZone";
import { C, TYPE, body, headline, type Type } from "../theme";
import { heartZoom } from "../transitions/heartZoom";
import { clock } from "../transitions/timing";
import type { GroupVisitProps } from "./schema";

// video/briefs/group-visit.md: 100 + 90 + 120 + 90 + 100 + 110 + 80 + 75 + 150 − 15 (heartZoom)
// = 900 frames = 30s @ 30fps. Hard cuts between the beats; the sharp sources fill the frame, the
// small ones (the WhatsApp drone copies, the group's photos) land as postcards on cream — except
// hook 1B's stream still, a WhatsApp copy kept full-frame with a short push-in. Only shot 1 differs
// between hooks.
const HOOK = 100;
const GROUP = 90;
const TOUR = 120;
const COFFEE = 90;
const STORIES = 100;
const FISHERMAN = 110;
const TOGETHER = 80;
const PLACE = 75;
const END = 150;
const CUT = 15;
export const GROUP_VISIT_FRAMES = HOOK + GROUP + TOUR + COFFEE + STORIES + FISHERMAN + TOGETHER + PLACE + END - CUT;

// The fisherman clip (2026-10-beach-07, 2160×3840 → 1080×1920): the hook and shot 6 play two
// different stretches of it, so the two never look alike.
const FISHERMAN_CLIP = "private/group-visit/fisherman.mp4";
const HOOK_FROM = 60; // s 2.0
const FISHERMAN_FROM = 270; // s 9.0
const HARBOUR_FROM = 360; // s 12.0, the boats in the harbour

// The drone copies are cut at 848×476 (reel-card-clip, ≈16:9), the group photos at 600×800
// (reel-card). Every card is centred on y 520, as in strategy-day, so a caption at the bottom of
// ZONE clears it.
const CLIP_ASPECT = 16 / 9;
const CARD_Y = 520;

type Beat = { readonly copy: GroupVisitProps; readonly t: Type };

// Shot 1's text: the first word has landed on frame 0, the second is rising (guidelines §7). The
// name is on screen by frame 30 in both hooks; never the logo here.
const HookText: React.FC<Beat> = ({ copy, t }) => {
  const [line, tag] = copy.hook === "place" ? [copy.place, copy.name] : [copy.story, copy.storyTag];
  return (
    <>
      <div style={{ marginBottom: 20 }}>
        <Pill start={14}>
          <span style={body(t, C.ink, false)}>{tag}</span>
        </Pill>
      </div>
      <Words text={line} start={-18} stagger={10} style={headline(t, C.cream)} />
    </>
  );
};

const HookMedia: React.FC<{ readonly hook: GroupVisitProps["hook"] }> = ({ hook }) =>
  hook === "place" ? (
    <Clip name="Fisherman · hook" src={FISHERMAN_CLIP} aspect={9 / 16} x={50} from={HOOK_FROM} />
  ) : (
    // A WhatsApp copy 1500 tall → ≈1.28× up: the push-in stays short (≤ 1.05). The bright dunes
    // sit behind the first line, so a second, taller scrim (on top of MediaBeat's own) carries it.
    <>
      <KenBurns src="photos/stream-mouth.jpg" duration={HOOK} crop="50% 50%" to={1.05} />
      <Scrim side="bottom" reach={100} />
    </>
  );

// A beat's text: a headline, and an optional second line that rises after it. Over footage it is
// cream with a shadow and starts at once; on the cream deck it is ink and waits for the card.
const TONE = {
  photo: { color: C.cream, lineColor: C.cream, shadow: true, start: 0, stagger: 8, lineAt: 35 },
  deck: { color: C.ink, lineColor: C.inkSoft, shadow: false, start: 10, stagger: 6, lineAt: 40 },
} as const;

const Caption: React.FC<{ readonly t: Type; readonly text: string; readonly line?: string; readonly tone: keyof typeof TONE }> = ({
  t,
  text,
  line,
  tone,
}) => {
  const k = TONE[tone];
  return (
    <>
      <Words text={text} start={k.start} stagger={k.stagger} style={headline(t, k.color, k.shadow)} />
      {line && (
        <div style={{ marginTop: 12 }}>
          <Rise start={k.lineAt}>
            <span style={body(t, k.lineColor, k.shadow)}>{line}</span>
          </Rise>
        </div>
      )}
    </>
  );
};

// A cream deck: the cards are children; the caption sits below them, bottom-anchored in ZONE.
const Deck: React.FC<{ readonly caption: React.ReactNode; readonly children: React.ReactNode }> = ({ caption, children }) => (
  <AbsoluteFill style={{ backgroundColor: C.cream }}>
    {children}
    <ZoneBlock anchor="bottom">{caption}</ZoneBlock>
  </AbsoluteFill>
);

// Shot 9. The ask; everything has landed by local frame 45 (the Arabic line's 4th word: 14 + 3 × 5
// + 16), global 795, so 795–899 hold still. A copy of strategy-day's end card (its numbers keep the
// Arabic title inside ZONE) — the shared WhatsApp end-card part is that brief's follow-up (a).
const EndBeat: React.FC<Beat> = ({ copy, t }) => (
  <SignOff t={t} title={copy.cta.headline} lift={220} logoSize={300} fitZone stagger={6}>
    <Words text={copy.cta.line} start={14} stagger={5} style={{ ...body(t, C.inkSoft, false), marginTop: 12 }} />
    <div style={{ marginTop: 32 }}>
      <Pill start={28}>
        <Rise start={28}>
          <bdi dir="ltr" style={{ fontFamily: t.body, fontSize: t.text, fontWeight: 600, color: C.ink }}>
            {copy.cta.phone}
          </bdi>
        </Rise>
      </Pill>
    </div>
  </SignOff>
);

export const GroupVisit: React.FC<GroupVisitProps> = (copy) => {
  const { fps } = useVideoConfig();
  const t = TYPE[copy.lang];
  return (
    <AbsoluteFill dir="rtl" lang={copy.lang} style={{ backgroundColor: C.ink, textAlign: "start", fontFamily: t.body }}>
      <TransitionSeries>
        <TransitionSeries.Sequence name="1 · Hook" durationInFrames={HOOK} premountFor={fps}>
          <MediaBeat media={<HookMedia hook={copy.hook} />}>
            <HookText copy={copy} t={t} />
          </MediaBeat>
        </TransitionSeries.Sequence>

        <TransitionSeries.Sequence name="2 · Group" durationInFrames={GROUP} premountFor={fps}>
          <MediaBeat media={<KenBurns src="photos/group-pergola.jpg" duration={GROUP} crop="50% 50%" to={1.06} />}>
            <Caption t={t} text={copy.group.headline} line={copy.group.line} tone="photo" />
          </MediaBeat>
        </TransitionSeries.Sequence>

        <TransitionSeries.Sequence name="3 · Tour" durationInFrames={TOUR} premountFor={fps}>
          <Deck caption={<Caption t={t} text={copy.tour} tone="deck" />}>
            <PhotoCard src="private/group-visit/harbour.mp4" clip from={HARBOUR_FROM} aspect={CLIP_ASPECT} width={950} centerY={CARD_Y} tilt={1.5} start={0} />
          </Deck>
        </TransitionSeries.Sequence>

        <TransitionSeries.Sequence name="4 · Coffee" durationInFrames={COFFEE} premountFor={fps}>
          {/* The cup sits low in the frame: the line goes to the top of ZONE, under a top scrim. */}
          <MediaBeat anchor="top" scrim={60} media={<KenBurns src="photos/coffee-sea.jpg" duration={COFFEE} crop="50% 50%" to={1.06} />}>
            <Caption t={t} text={copy.coffee} tone="photo" />
          </MediaBeat>
        </TransitionSeries.Sequence>

        <TransitionSeries.Sequence name="5 · Stories" durationInFrames={STORIES} premountFor={fps}>
          <Deck caption={<Caption t={t} text={copy.stories.headline} line={copy.stories.line} tone="deck" />}>
            <PhotoCard src="photos/group-talk.jpg" aspect={3 / 4} width={560} centerY={CARD_Y} tilt={1} start={0} />
          </Deck>
        </TransitionSeries.Sequence>

        <TransitionSeries.Sequence name="6 · Fisherman" durationInFrames={FISHERMAN} premountFor={fps}>
          <MediaBeat media={<Clip name="Fisherman · story" src={FISHERMAN_CLIP} aspect={9 / 16} x={50} from={FISHERMAN_FROM} />}>
            <Caption t={t} text={copy.fisherman} tone="photo" />
          </MediaBeat>
        </TransitionSeries.Sequence>

        <TransitionSeries.Sequence name="7 · Together" durationInFrames={TOGETHER} premountFor={fps}>
          <Deck
            caption={
              <>
                <Caption t={t} text={copy.together} tone="deck" />
                <Accent start={30} />
              </>
            }
          >
            <PhotoCard src="photos/group-sand.jpg" aspect={3 / 4} width={620} centerY={CARD_Y} tilt={-1.5} start={0} />
          </Deck>
        </TransitionSeries.Sequence>

        <TransitionSeries.Sequence name="8 · Place" durationInFrames={PLACE} premountFor={fps}>
          <Deck
            caption={
              <Rise start={10}>
                <span style={body(t, C.ink, false)}>{copy.signoff}</span>
              </Rise>
            }
          >
            <PhotoCard src="private/group-visit/sign.mp4" clip aspect={CLIP_ASPECT} width={950} centerY={CARD_Y} tilt={1} start={0} />
          </Deck>
        </TransitionSeries.Sequence>

        <TransitionSeries.Transition presentation={heartZoom()} timing={clock(CUT)} />
        <TransitionSeries.Sequence name="9 · End" durationInFrames={END} premountFor={fps}>
          <EndBeat copy={copy} t={t} />
        </TransitionSeries.Sequence>
      </TransitionSeries>
      <SafeZone />
    </AbsoluteFill>
  );
};
