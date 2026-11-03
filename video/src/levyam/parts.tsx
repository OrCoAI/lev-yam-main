import { Video } from "@remotion/media";
import { Fragment } from "react";
import {
  AbsoluteFill,
  Easing,
  Img,
  interpolate,
  spring,
  staticFile,
  useCurrentFrame,
  useVideoConfig,
} from "remotion";
import { StampFrame } from "../brand";
import { C, ENTER, KEN_BURNS_MAX, TEXT, ZONE, ZONE_INSET, clamp, headline, type Type } from "./theme";
import { SWEEP } from "./transitions/timing";

// Entry progress for something that starts at local frame `start`; lands on exactly 1 at
// start + ENTER — spring() itself keeps creeping toward 1, which would stir the held last frames.
export const useEnter = (start: number) => {
  const frame = useCurrentFrame() - start;
  const { fps } = useVideoConfig();
  return frame >= ENTER ? 1 : spring({ frame, fps, config: { damping: 200 }, durationInFrames: ENTER });
};

// Digit runs (times, ranges) render LTR in an isolate, so the RTL line never reorders them.
const DIGITS = /(\d[\d:.,–-]*\d|\d)/;

export const Bidi: React.FC<{ readonly text: string }> = ({ text }) => (
  <>
    {text.split(DIGITS).map((part, i) =>
      i % 2 === 1 ? (
        <bdi key={i} dir="ltr">
          {part}
        </bdi>
      ) : (
        <Fragment key={i}>{part}</Fragment>
      ),
    )}
  </>
);

export const Rise: React.FC<{ readonly start: number; readonly children: React.ReactNode }> = ({
  start,
  children,
}) => {
  const p = useEnter(start);
  return (
    <span
      style={{
        display: "inline-block",
        opacity: p,
        translate: `0 ${interpolate(p, [0, 1], [0.35, 0], clamp)}em`,
      }}
    >
      {children}
    </span>
  );
};

type WordsProps = {
  readonly text: string;
  readonly start: number;
  readonly stagger?: number;
  readonly style?: React.CSSProperties;
};

// Per-word reveal. Splits on spaces only, so a Hebrew or Arabic word is never broken apart;
// the flex row inherits dir="rtl", so words lay out right to left.
export const Words: React.FC<WordsProps> = ({ text, start, stagger = 10, style }) => (
  <div style={{ display: "flex", flexWrap: "wrap", columnGap: "0.26em", ...style }}>
    {text.split(" ").map((word, i) => (
      <Rise key={i} start={start + i * stagger}>
        <Bidi text={word} />
      </Rise>
    ))}
  </div>
);

type KenBurnsProps = {
  readonly src: string;
  readonly duration: number;
  // object-position of the cover crop, and the transform-origin the zoom closes in on.
  readonly crop: string;
  readonly focus?: string; // defaults to crop
  // End scale, capped at KEN_BURNS_MAX. A soft or upscaled photo takes less.
  readonly to?: number;
  // A pan: object-position moves from `crop` to `cropTo` (both "x% y%") over `duration`.
  readonly cropTo?: string;
};

const percents = (pos: string) => pos.split(" ").map((p) => parseFloat(p));

// Slow push-in toward the subject (or a slow pan across it).
export const KenBurns: React.FC<KenBurnsProps> = ({ src, duration, crop, focus = crop, to = 1.08, cropTo }) => {
  const frame = useCurrentFrame();
  const position = cropTo
    ? percents(crop)
        .map((from, i) => `${interpolate(frame, [0, duration], [from, percents(cropTo)[i]], { ...clamp, easing: SWEEP })}%`)
        .join(" ")
    : crop;
  return (
    <AbsoluteFill style={{ overflow: "hidden" }}>
      <Img
        src={staticFile(src)}
        style={{
          width: "100%",
          height: "100%",
          objectFit: "cover",
          objectPosition: position,
          transformOrigin: focus,
          scale: interpolate(frame, [0, duration], [1, Math.min(to, KEN_BURNS_MAX)], {
            ...clamp,
            easing: Easing.bezier(0.33, 0, 0.67, 1),
          }),
        }}
      />
    </AbsoluteFill>
  );
};

type ClipProps = {
  readonly name: string;
  readonly src: string;
  // The clip's own aspect (width / height), e.g. 4 / 3 for a landscape phone clip.
  readonly aspect: number;
  // Horizontal crop, 0 (left edge) – 100 (right edge): the cover box is as tall as the frame and
  // wider than it, shifted by this much. <Video> draws to a canvas, so object-position does nothing.
  readonly x: number;
  readonly playbackRate?: number;
  // Start this many frames into the file (two beats can play two stretches of one clip).
  readonly from?: number;
};

// A muted clip filling the frame, cropped sideways (guidelines §8: muted in v1, premounted).
export const Clip: React.FC<ClipProps> = ({ name, src, aspect, x, playbackRate = 1, from }) => {
  const { width, height, fps } = useVideoConfig();
  const w = Math.max(width, height * aspect);
  return (
    <AbsoluteFill style={{ overflow: "hidden" }}>
      <Video
        name={name}
        src={staticFile(src)}
        muted
        objectFit="cover"
        trimBefore={from}
        playbackRate={playbackRate}
        premountFor={fps}
        style={{ position: "absolute", top: 0, height, width: w, left: -(w - width) * (x / 100) }}
      />
    </AbsoluteFill>
  );
};

// Ink gradient behind text on photos; `reach` is how far up (or down) it fades out, in %.
export const Scrim: React.FC<{ readonly side: "top" | "bottom"; readonly reach: number }> = ({
  side,
  reach,
}) => (
  <AbsoluteFill
    style={{
      background: `linear-gradient(to ${side === "bottom" ? "top" : "bottom"}, rgba(26, 51, 64, 0.9) 0%, rgba(26, 51, 64, 0.72) ${reach * 0.45}%, rgba(26, 51, 64, 0) ${reach}%)`,
    }}
  />
);

// The site's wave divider (css/styles.css .wave-divider: the 80×16 tile "M0 8 L20 2 L60 14 L80 8"),
// two tiles long, drawn in from the inline start (the right edge in both RTL cuts).
export const Accent: React.FC<{ readonly start: number }> = ({ start }) => {
  const p = useEnter(start);
  return (
    <svg
      width={240}
      height={30}
      viewBox="0 -2 160 20"
      style={{ overflow: "visible", clipPath: `inset(-10% 0 -10% ${(1 - p) * 100}%)` }}
    >
      <path
        d="M0 8 L20 2 L60 14 L80 8 L100 2 L140 14 L160 8"
        fill="none"
        stroke={C.orange}
        strokeWidth={3.6}
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
};

// The site's sun icon as a bullet; pops in at `start`.
export const SunDot: React.FC<{ readonly start: number }> = ({ start }) => {
  const p = useEnter(start);
  return (
    <Img
      src={staticFile("site/icons/sun-orange.png")}
      style={{ width: 30, height: 30, flexShrink: 0, scale: interpolate(p, [0, 1], [0, 1], clamp) }}
    />
  );
};

type TextBlockProps = {
  readonly anchor: "top" | "bottom";
  readonly gap?: number;
  readonly children: React.ReactNode;
};

type Padding = Pick<React.CSSProperties, "paddingTop" | "paddingBottom" | "paddingLeft" | "paddingRight" | "paddingInlineStart" | "paddingInlineEnd">;

// Start-aligned text column (right in RTL), pinned to the top or bottom of its padded box.
const Column: React.FC<TextBlockProps & { readonly padding: Padding }> = ({ anchor, gap = 22, padding, children }) => (
  <AbsoluteFill
    style={{
      justifyContent: anchor === "bottom" ? "flex-end" : "flex-start",
      alignItems: "flex-start",
      ...padding,
      gap,
    }}
  >
    {children}
  </AbsoluteFill>
);

// Text column inside the 2026-10-05 safe zone (TEXT) — the two shipped reels.
export const TextBlock: React.FC<TextBlockProps> = (props) => (
  <Column
    {...props}
    padding={{
      paddingTop: TEXT.top,
      paddingBottom: TEXT.bottom,
      paddingInlineStart: TEXT.start,
      paddingInlineEnd: TEXT.end,
    }}
  />
);

// Text column inside Meta's text zone (ZONE, guidelines §3 — x 120–853, y 288–1248 on 1080×1920),
// ZONE_INSET in from its edges. Physical left/right padding: the zone is asymmetric (the rail is
// on the right) whatever the text direction. New work uses this, not TextBlock.
export const ZoneBlock: React.FC<TextBlockProps> = (props) => {
  const { width, height } = useVideoConfig();
  return (
    <Column
      {...props}
      padding={{
        paddingTop: height * ZONE.y0 + ZONE_INSET,
        paddingBottom: height * (1 - ZONE.y1) + ZONE_INSET,
        paddingLeft: width * ZONE.x0 + ZONE_INSET,
        paddingRight: width * (1 - ZONE.x1) + ZONE_INSET,
      }}
    />
  );
};

// Footage (a photo or a clip) under a scrim, the beat's text at the bottom of the text zone — or
// at its top (`anchor`), with the scrim following it. The default bottom scrim reaches well past
// ZONE's bottom edge (y 1248 ≈ 65% down).
export const MediaBeat: React.FC<{
  readonly media: React.ReactNode;
  readonly anchor?: "top" | "bottom";
  readonly scrim?: number;
  readonly children: React.ReactNode;
}> = ({ media, anchor = "bottom", scrim = 85, children }) => (
  <AbsoluteFill>
    {media}
    <Scrim side={anchor} reach={scrim} />
    <ZoneBlock anchor={anchor}>{children}</ZoneBlock>
  </AbsoluteFill>
);

type PhotoCardProps = {
  readonly src: string;
  // The photo's own aspect (width / height): it is shown whole, never cropped to the frame.
  readonly aspect: number;
  readonly width: number;
  // The card's centre, in frame pixels.
  readonly centerY: number;
  // A fixed tilt in degrees (a photo is never mirrored, only turned).
  readonly tilt: number;
  // Local frame the card starts landing; it has landed ENTER frames later.
  readonly start: number;
  // `src` is a clip: it plays muted (guidelines §8) from the card's first frame — so the footage is
  // already moving as the card lands — starting `from` frames into the file, as `Clip` does.
  readonly clip?: boolean;
  readonly from?: number;
};

const CARD_BORDER = 26;

// A small or landscape photo — or clip — as a printed card (guidelines §8: a small source is a
// card, never stretched full-frame): the picture whole inside the brand's zigzag stamp edge, rising
// 60 px into place. Cards placed later stack on top of earlier ones.
export const PhotoCard: React.FC<PhotoCardProps> = ({ src, aspect, width, centerY, tilt, start, clip = false, from }) => {
  const p = useEnter(start);
  const { width: frameWidth, fps } = useVideoConfig();
  const photoHeight = (width - 2 * CARD_BORDER) / aspect;
  const height = photoHeight + 2 * CARD_BORDER;
  const picture: React.CSSProperties = {
    position: "absolute",
    left: CARD_BORDER,
    top: CARD_BORDER,
    width: width - 2 * CARD_BORDER,
    height: photoHeight,
  };
  return (
    <div
      style={{
        position: "absolute",
        left: (frameWidth - width) / 2,
        top: centerY - height / 2,
        width,
        height,
        opacity: interpolate(p, [0, 0.4], [0, 1], clamp),
        translate: `0 ${interpolate(p, [0, 1], [60, 0], clamp)}px`,
        scale: interpolate(p, [0, 1], [0.96, 1], { ...clamp, output: "perceptual-scale" }),
        rotate: `${tilt}deg`,
      }}
    >
      <StampFrame width={width} height={height} color={C.orange} tooth={30} amp={12} />
      {clip ? (
        <Video
          name={src}
          src={staticFile(src)}
          muted
          trimBefore={from}
          objectFit="cover"
          premountFor={fps}
          style={picture}
        />
      ) : (
        <Img src={staticFile(src)} style={{ ...picture, objectFit: "cover" }} />
      )}
    </div>
  );
};

type SignOffProps = {
  readonly t: Type;
  readonly title: string;
  // Raises the centred group by this many px (to keep its last line inside ZONE).
  readonly lift?: number;
  // Wraps a long title so every line stays inside ZONE, lines centred. Opt-in: the shipped reels'
  // end cards render as they were.
  readonly fitZone?: boolean;
  // Frames between the title's words (a longer title takes less, to settle in time).
  readonly stagger?: number;
  // The logo's side in px. A tall group (a title that wraps to three lines, plus an ask) takes a
  // smaller logo to fit ZONE; the default keeps the shipped reels' end cards as they were.
  readonly logoSize?: number;
  readonly children?: React.ReactNode;
};

// The widest line centred on the frame that stays inside ZONE (the zone is off-centre: the rail).
const zoneFit = (width: number) => 2 * Math.min(width / 2 - width * ZONE.x0, width * ZONE.x1 - width / 2) - 2 * ZONE_INSET;

// The end card's shared top: cream (the heart the heartZoom cut dives into — the logo is blue +
// orange), the logo, the title; the reel's own lines follow as children. The logo settles by local
// frame 20, a one-word title by 24 (each further word + `stagger`, default 10).

export const SignOff: React.FC<SignOffProps> = ({ t, title, lift = 0, fitZone = false, stagger = 10, logoSize = 420, children }) => {
  const logo = useEnter(4);
  const { width } = useVideoConfig();
  return (
    <AbsoluteFill
      style={{ backgroundColor: C.cream, justifyContent: "center", alignItems: "center", paddingBottom: lift * 2 }}
    >
      <Img
        src={staticFile("site/logo.png")}
        style={{ width: logoSize, height: logoSize, opacity: logo, scale: interpolate(logo, [0, 1], [0.92, 1], clamp) }}
      />
      <Words
        text={title}
        start={8}
        stagger={stagger}
        style={{
          ...headline(t, C.ink, false),
          marginTop: 36,
          ...(fitZone && { maxWidth: zoneFit(width), justifyContent: "center" }),
        }}
      />
      {children}
    </AbsoluteFill>
  );
};

// Orange chip with ink text (contrast 5.9:1); pops in at `start`.
export const Pill: React.FC<{ readonly start: number; readonly children: React.ReactNode }> = ({
  start,
  children,
}) => {
  const p = useEnter(start);
  return (
    <div
      style={{
        backgroundColor: C.orange,
        borderRadius: 999,
        padding: "12px 36px",
        opacity: p,
        scale: interpolate(p, [0, 1], [0.92, 1], clamp),
      }}
    >
      {children}
    </div>
  );
};
