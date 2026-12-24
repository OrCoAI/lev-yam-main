// The one place a link becomes a quote on the page. A real link's fragment is its token: the page
// asks the quote-link function for the published version (net.ts) and reads the answer strictly
// (read.ts). The made-up quote of `#demo*` exists in the dev server only — a built page has no
// demo at all (`DEMO` is false there, and the demo's code is left out of the bundle).
import { demoState, viewFromHash } from './demo'
import type { Totals } from './totals'
import type { LinkState } from './types'

export const DEMO = import.meta.env.DEV

export interface Loaded {
  state: LinkState
  /** the quote is the made-up one: the page shows the demo's controls and stand-ins */
  isDemo: boolean
  /** the totals the database computed for the published version; the demo's are computed on the page */
  totals: Totals | null
}

/** The demo behind `#demo*`, in the dev server only. */
export function loadDemo(fragment: string): Loaded | null {
  if (!DEMO) return null
  const view = viewFromHash(fragment)
  return view ? { state: demoState(view), isDemo: true, totals: null } : null
}

const TOKEN = /^#([A-Za-z0-9_-]{22})$/

/** A real link's token, or null. Read once, when the page opens; the page never rewrites the fragment. */
export const tokenOf = (fragment: string): string | null => TOKEN.exec(fragment)?.[1] ?? null
