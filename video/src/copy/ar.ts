import type { WeekendReelProps } from "../levyam/schema";
import type { MomentsProps } from "../levyam/moments/schema";
import { placeholderQuotes } from "../levyam/team-day/quotes";
import type { GroupVisitProps } from "../levyam/group-visit/schema";
import type { StrategyDayProps } from "../levyam/strategy-day/schema";
import type { TeamDayProps } from "../levyam/team-day/schema";

// Source: levyam.com/happening/ar/weekend/ (read 2026-10-05); hours: FACTS.md "שעות סופי השבוע"
// (seasonal, dated 2026-10-06). Lines marked [ar-draft] are not verbatim from the site and need a
// native Levantine reader before the final render.
// The live page's cost field says "حر" (free as in liberty) — "ببلاش" here is the fix.
export const ar: WeekendReelProps = {
  lang: "ar",
  hook: "title",
  title: "يوم مفتوح في ليف\u00A0يام",
  days: "كل جمعة وسبت", // [ar-draft] site: "كل الجمعة والسبت"
  hours: [
    { day: "الجمعة", time: "10:00–15:00" },
    { day: "السبت", time: "10:00 حتى غروب\u00A0الشمس" },
  ],
  highlightsHeading: "شو بيستنّاكم", // [ar-draft]
  highlights: ["فطور", "أكل بلدي من مطبخ العيلة", "سمك طازة من البحر"], // [ar-draft]
  audience: "الكل معزوم", // [ar-draft]
  cost: "ببلاش · بدون تسجيل مسبق", // [ar-draft] "ببلاش"
  location: { place: "بقرية الصيادين", area: "جسر الزرقاء · شاطئ الكرمل" },
  cta: {
    headline: "بنستنّاكم بالويكند", // [ar-draft]
    line: "كل التفاصيل عالموقع", // [ar-draft]
    url: "levyam.com/happening/ar/weekend",
  },
};

// moments-by-the-sea — video/briefs/moments-by-the-sea.md. Every line [ar-draft] until a native
// Levantine reader signs it off; name and place as in FACTS.md and the weekend copy above.
// The hook is set per composition in Root.tsx, not here.
export const moments: Omit<MomentsProps, "hook"> = {
  lang: "ar",
  name: "ليف\u00A0يام",
  village: "قرية الصيادين",
  area: "جسر الزرقاء",
  work: "نشتغل قبال البحر", // [ar-draft]
  food: "أكل محلي، من\u00A0البحر للسفرة", // [ar-draft] "من البحر" kept on one line
  sunset: "وبالمسا، غروب قبال البحر", // [ar-draft]
};

// team-day-guests — video/briefs/team-day-guests.md. Every line [ar-draft] until a native Levantine
// reader signs it off; village and area as in moments above. The quotes (translated from the Hebrew
// reviews, hence `translated`) come from the gitignored private file (quotes.ts).
export const teamDay: Omit<TeamDayProps, "hook"> = {
  lang: "ar",
  footage: "يوم للفريق على شط البحر", // [ar-draft]
  question: "بتدوروا على مكان ليوم الفريق؟", // [ar-draft]
  heading: "شو بيحكوا ضيوفنا", // [ar-draft]
  translated: "مترجم من العبرية", // [ar-draft]
  village: "قرية الصيادين",
  area: "جسر الزرقاء",
  cta: { headline: "بدكم يوم متل هاد لفريقكم؟", line: "اكتبوا لنا على واتساب", phone: "050-666-9138" }, // [ar-draft]
  quotes: placeholderQuotes("ar"),
};

// strategy-day-by-the-sea — video/briefs/strategy-day-by-the-sea.md. Every line [ar-draft] until the
// owner signs the Arabic off.
export const strategyDay: Omit<StrategyDayProps, "hook"> = {
  lang: "ar",
  question: "كمان يوم استراتيجية بغرفة اجتماعات؟", // [ar-draft]
  footage: "يوم استراتيجية، قبال البحر", // [ar-draft]
  groups: "شغل بمجموعات صغيرة، قبال البحر", // [ar-draft]
  table: "النقاش: حوالين طاولة وحدة", // [ar-draft]
  circle: "والحديث المهم: بدايرة على الرمل", // [ar-draft]
  cta: { headline: "عم تخططوا ليوم استراتيجية؟", line: "اكتبوا لنا على واتساب", phone: "050-666-9138" }, // [ar-draft]
};

// group-visit — video/briefs/group-visit.md (the Hebrew lines chosen by the owner at Gate 2,
// 2026-11-03, written natively in Levantine, not translated word for word). Signed off by the
// owner, the Arabic reader, 2026-11-03. No-break spaces keep a name or a phrase on one line (§4).
export const groupVisit: Omit<GroupVisitProps, "hook"> = {
  lang: "ar",
  name: "ليف\u00A0يام",
  place: "قرية الصيادين بجسر\u00A0الزرقاء",
  story: "هالقرية إلها\u00A0حكاية. بتبلّش\u00A0من\u00A0اسمها.",
  storyTag: "ليف\u00A0يام · قرية الصيادين",
  group: { headline: "جايين كمجموعة؟", line: "هاد اللي بيستنّاكم:" },
  tour: "جولة بقرية\u00A0الصيادين",
  coffee: "قهوة قبال البحر",
  stories: { headline: "حكايات عن القرية", line: "الصيادين، التاريخ، التحديات\u00A0والفرص" },
  fisherman: "حكاية حياة صيادين",
  together: "زيارتكم، على\u00A0ذوقكم",
  signoff: "ليف\u00A0يام · قرية الصيادين، جسر\u00A0الزرقاء",
  cta: { headline: "خلّينا نخطّط لزيارتكم", line: "اكتبوا لنا على واتساب", phone: "050-666-9138" },
};
