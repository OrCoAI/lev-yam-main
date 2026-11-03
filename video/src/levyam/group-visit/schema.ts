import { z } from "zod";

// group-visit (video/briefs/group-visit.md): a visit for organised groups, built from four options
// they combine — the tour, the coffee, the village's stories, a fisherman's own story — then the
// ask. Every word on screen comes from src/copy/<lang>.ts.
export const groupVisitSchema = z.object({
  lang: z.enum(["he", "ar"]),
  // The opening 3.3s (shot 1): the place leads, or a story teaser; both carry the name.
  hook: z.enum(["place", "story"]),
  name: z.string(),
  place: z.string(),
  story: z.string(),
  storyTag: z.string(),
  group: z.object({ headline: z.string(), line: z.string() }),
  tour: z.string(),
  coffee: z.string(),
  stories: z.object({ headline: z.string(), line: z.string() }),
  fisherman: z.string(),
  together: z.string(),
  signoff: z.string(),
  cta: z.object({ headline: z.string(), line: z.string(), phone: z.string() }),
});

export type GroupVisitProps = z.infer<typeof groupVisitSchema>;
