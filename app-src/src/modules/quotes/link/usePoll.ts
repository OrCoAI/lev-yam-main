import { useEffect, useRef } from 'react'

/** Asks again every `ms` while the page is in view, and at once when it comes back into view or online:
 *  what the other side did shows by itself. One ask at a time; a failed one waits for the next. */
export function usePoll(on: boolean, ms: number, ask: () => Promise<unknown>): void {
  // the ask the screen rendered last, so it reads the screen as it is now
  const latest = useRef(ask)
  useEffect(() => {
    latest.current = ask
  })
  useEffect(() => {
    if (!on) return
    let busy = false
    const tick = () => {
      if (busy || document.visibilityState !== 'visible') return
      busy = true
      void latest
        .current()
        .catch(() => undefined)
        .finally(() => {
          busy = false
        })
    }
    const timer = setInterval(tick, ms)
    document.addEventListener('visibilitychange', tick)
    window.addEventListener('online', tick)
    return () => {
      clearInterval(timer)
      document.removeEventListener('visibilitychange', tick)
      window.removeEventListener('online', tick)
    }
  }, [on, ms])
}
