// Demo only: the URL fragment and the state on screen follow each other, so every demo state
// has an address (`#demo`, `#demo-contract`, …) and the strip above the page can switch between
// them. The fragment of a real link names the quote, never its state, and the page never rewrites it.
import { useCallback, useEffect, type Dispatch, type SetStateAction } from 'react'
import { enterDemo, hashForView, viewFromHash } from './demo'
import { loadQuote, type Loaded } from './load'
import type { View } from './types'

/** Returns the demo strip's "show this state". With `enabled` off the fragment is never read. */
export function useDemoHash(
  loaded: Loaded | null,
  setLoaded: Dispatch<SetStateAction<Loaded | null>>,
  enabled: boolean,
): (view: View) => void {
  const view = loaded?.isDemo ? loaded.state.view : null

  const show = useCallback(
    (v: View) => setLoaded((prev) => (prev?.isDemo ? { ...prev, state: enterDemo(prev.state, v) } : prev)),
    [setLoaded],
  )

  // the address → the page: a demo fragment typed or followed while the page is open keeps what
  // was done in this session; leaving the demo's fragments closes the demo
  useEffect(() => {
    if (!enabled) return
    const onHash = () => {
      const hash = window.location.hash
      const v = viewFromHash(hash)
      setLoaded((prev) => {
        if (!v) return prev?.isDemo ? null : prev
        return prev?.isDemo ? { ...prev, state: enterDemo(prev.state, v) } : loadQuote(hash)
      })
    }
    window.addEventListener('hashchange', onHash)
    return () => window.removeEventListener('hashchange', onHash)
  }, [enabled, setLoaded])

  // the page → the address: approving or signing moves the demo on, and its address with it
  useEffect(() => {
    if (!view || viewFromHash(window.location.hash) === view) return
    try {
      window.history.replaceState(null, '', hashForView(view))
    } catch {
      window.location.hash = hashForView(view)
    }
  }, [view])

  return show
}
