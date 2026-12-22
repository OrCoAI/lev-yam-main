// Line icons, the brand wave, and the brand's own PNG icons: the small copies in
// public/brand/sm (128px on the long side), which is plenty for the 24–36px they are shown at.
import type { ReactNode } from 'react'
import { useT, type DictKey } from './i18n'

function Svg({ children, w = 2 }: { children: ReactNode; w?: number }) {
  return (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={w} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      {children}
    </svg>
  )
}

export const ChatIcon = () => <Svg><path d="M21 12a8 8 0 0 1-8 8H7l-4 3v-6.5A8 8 0 1 1 21 12Z" /></Svg>
export const MailIcon = () => <Svg><rect x="3" y="5" width="18" height="14" rx="2" /><path d="m4 7 8 6 8-6" /></Svg>
export const TickIcon = () => <Svg w={2.8}><path d="m5 12.5 4.5 4.5L19 7.5" /></Svg>
export const PenIcon = () => <Svg><path d="M4 20h4L19 9l-4-4L4 16v4Z" /><path d="m13.5 6.5 4 4" /></Svg>
/** points onward in an RTL page (to the left) */
export const FwdIcon = () => <Svg w={2.4}><path d="m14 6-6 6 6 6" /></Svg>
export const BackIcon = () => <Svg w={2.4}><path d="m10 6 6 6-6 6" /></Svg>
export const ChevIcon = () => <Svg w={2.4}><path d="m6 9 6 6 6-6" /></Svg>
export const EyeIcon = () => (
  <Svg>
    <path d="M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12Z" />
    <circle cx="12" cy="12" r="3" />
  </Svg>
)
export const DownIcon = () => <Svg><path d="M12 4v11M7 11l5 5 5-5M5 20h14" /></Svg>

export function Wave() {
  return (
    <svg className="wave" viewBox="0 0 64 12" fill="none" stroke="currentColor" strokeWidth="2.6" strokeLinecap="round" aria-hidden="true">
      <path d="M2 6q5-6 10 0t10 0 10 0 10 0 10 0 10 0" />
    </svg>
  )
}

const brand = (file: string): string => `${import.meta.env.BASE_URL}brand/sm/${file}`

export const LOGO = brand('logo-mark.png')
/** the full logo, wordmark included, for the PDF's letterhead: sharp on paper, light enough for a page that only ever prints it */
export const LOGO_PAPER = `${import.meta.env.BASE_URL}brand/logo-paper.png`

export const IMG = {
  venue: brand('house-blue.png'),
  food: brand('sun-orange.png'),
  content: brand('heart-quad-green.png'),
  details: brand('palm-blue.png'),
  keyFacts: brand('palm-blue.png'),
  summary: brand('halfcircle-blue.png'),
  clauses: brand('halfcircle-blue.png'),
  agreedQuote: brand('house-blue.png'),
  sign: brand('heart.png'),
  signedTitle: brand('heart.png'),
  talk: brand('palm-orange.png'),
} as const

/** A sheet's title with its brand icon. */
export function SectionTitle({ k }: { k: keyof typeof IMG & DictKey }) {
  const { t } = useT()
  return (
    <h2 className="t">
      <img src={IMG[k]} alt="" />
      {t(k)}
    </h2>
  )
}
