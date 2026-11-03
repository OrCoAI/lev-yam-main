import type { WeekendReelProps } from "../levyam/schema";
import type { MomentsProps } from "../levyam/moments/schema";
import { placeholderQuotes } from "../levyam/team-day/quotes";
import type { GroupVisitProps } from "../levyam/group-visit/schema";
import type { StrategyDayProps } from "../levyam/strategy-day/schema";
import type { TeamDayProps } from "../levyam/team-day/schema";

// Source: levyam.com/happening/weekend/ (read 2026-10-05) and the site repo's FACTS.md.
// Hours: FACTS.md "שעות סופי השבוע" (seasonal, dated 2026-10-06). The live page showed
// 10:00–17:00 / 10:00–16:00 on 2026-10-05 — the owner updates the /app/events item.
export const he: WeekendReelProps = {
  lang: "he",
  hook: "title",
  title: "בית פתוח בלב\u00A0ים",
  days: "כל שישי ושבת",
  hours: [
    { day: "שישי", time: "10:00–15:00" },
    { day: "שבת", time: "10:00 עד השקיעה" },
  ],
  highlightsHeading: "מה מחכה לכם",
  highlights: ["ארוחות בוקר", "אוכל מקומי של המשפחה", "דגים טריים מהים"],
  audience: "כולם מוזמנים",
  cost: "חינם · ללא הרשמה מראש",
  location: { place: "בכפר הדייגים", area: "ג'סר א-זרקא · חוף הכרמל" },
  cta: {
    headline: "נתראה בסופ״ש",
    line: "כל הפרטים באתר",
    url: "levyam.com/happening/weekend",
  },
};

// moments-by-the-sea — video/briefs/moments-by-the-sea.md (Gate 1 2026-10-06). FACTS.md § זהות
// (name), § מיקום והגעה (village), § המתחם (internet, pergola facing the sea), § מטבח (sea-to-table).
// The hook is set per composition in Root.tsx, not here.
export const moments: Omit<MomentsProps, "hook"> = {
  lang: "he",
  name: "לב\u00A0ים",
  village: "כפר הדייגים",
  area: "ג'סר א-זרקא",
  work: "לעבוד מול הים",
  food: "אוכל מקומי, מהים לשולחן",
  sunset: "ובערב, שקיעה מול הים",
};

// team-day-guests — video/briefs/team-day-guests.md (Gate 1 2026-10-07). FACTS.md § שירותים (team
// days), § זהות (on the waterline; WhatsApp 972506669138, shown in local form), § מיקום והגעה. The
// quotes are placeholders here: the real ones come from the gitignored private file (quotes.ts).
export const teamDay: Omit<TeamDayProps, "hook"> = {
  lang: "he",
  footage: "יום צוות על קו המים",
  question: "מחפשים מקום ליום צוות?",
  heading: "מה אומרים האורחים",
  village: "כפר הדייגים",
  area: "ג'סר א-זרקא",
  cta: { headline: "רוצים יום כזה לצוות?", line: "כתבו לנו בוואטסאפ", phone: "050-666-9138" },
  quotes: placeholderQuotes("he"),
};

// strategy-day-by-the-sea — video/briefs/strategy-day-by-the-sea.md (Gate 1 2026-11-02). FACTS.md
// § שירותים (strategy days; booking by WhatsApp), § המתחם (pergola facing the sea), § זהות
// (WhatsApp 972506669138, in local form); small-group work and the circle from the live
// /stories/strategy-offsite-by-the-sea/ page, read 2026-11-02.
export const strategyDay: Omit<StrategyDayProps, "hook"> = {
  lang: "he",
  question: "עוד יום אסטרטגיה בחדר ישיבות?",
  footage: "יום אסטרטגיה, מול הים",
  groups: "עבודה בקבוצות קטנות, מול הים",
  table: "הדיון: סביב שולחן אחד",
  circle: "והשיחה החשובה: במעגל על החול",
  cta: { headline: "מתכננים יום אסטרטגיה?", line: "כתבו לנו בוואטסאפ", phone: "050-666-9138" },
};

// FACTS.md (read 2026-11-03): § שירותים "ביקור קבוצתי" (the four options, combined at will, and
// the stories' topics; no number of people — § המתחם קיבולת), § מיקום והגעה (כפר הדייגים,
// ג'סר א-זרקא), § זהות (WhatsApp 972506669138, in local form). No one is named on screen; the
// lines are the owner's, chosen beat by beat at Gate 2 (2026-11-03).
export const groupVisit: Omit<GroupVisitProps, "hook"> = {
  lang: "he",
  name: "לב ים",
  place: "כפר הדייגים של ג'סר א-זרקא",
  // No-break spaces keep each phrase on one line (guidelines §4).
  story: "לכפר הזה יש\u00A0סיפור. הוא\u00A0מתחיל\u00A0בשם.",
  storyTag: "לב ים · כפר הדייגים",
  group: { headline: "מגיעים כקבוצה?", line: "הנה מה מחכה לכם:" },
  tour: "סיור בכפר\u00A0הדייגים",
  coffee: "קפה מול הים",
  stories: { headline: "סיפורים על הכפר", line: "הדייגים, ההיסטוריה, האתגרים\u00A0וההזדמנויות" },
  fisherman: "סיפור חיים של\u00A0דייגים",
  together: "הביקור שלכם, בהרכבה שלכם",
  signoff: "לב ים · כפר הדייגים, ג'סר א-זרקא",
  cta: { headline: "בואו נתכנן את הביקור\u00A0שלכם", line: "כתבו לנו בוואטסאפ", phone: "050-666-9138" },
};
