// The one place a link becomes a quote on the page. The made-up quote of `#demo*` is the only
// source there is; any other fragment opens nothing, and the page shows the closed card.
import { demoState, viewFromHash } from './demo'
import type { LinkState } from './types'

export interface Loaded {
  state: LinkState
  /** the quote is the made-up one: the page shows the demo's controls and stand-ins */
  isDemo: boolean
}

export function loadQuote(fragment: string): Loaded | null {
  const view = viewFromHash(fragment)
  return view ? { state: demoState(view), isDemo: true } : null
}
