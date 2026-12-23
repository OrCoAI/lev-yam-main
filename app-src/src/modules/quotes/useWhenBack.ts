import { useEffect } from 'react'

/** Runs again when the network or the tab comes back, for as long as the last read failed: a phone
 *  that wakes asks before it is online. */
export function useWhenBack(failed: boolean, again: () => void): void {
  useEffect(() => {
    if (!failed) return
    const back = () => {
      if (document.visibilityState === 'visible') again()
    }
    window.addEventListener('online', back)
    document.addEventListener('visibilitychange', back)
    return () => {
      window.removeEventListener('online', back)
      document.removeEventListener('visibilitychange', back)
    }
  }, [failed, again])
}
