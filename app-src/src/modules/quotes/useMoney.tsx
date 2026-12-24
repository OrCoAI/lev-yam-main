// The money of one quote, as the database answers it (quotes.quote_money). The quote screen holds it
// once for its two tabs: read each time one of them opens; every write answers with the money as it
// then stands.
import { useEffect, useRef, useState } from 'react'
import { getMoney } from './api'
import type { QuoteMoney } from './types'

export type Money = ReturnType<typeof useMoney>

/** `at` is the tab that shows the money, null while none does. */
export function useMoney(quoteId: string, at: string | null) {
  const [money, setMoney] = useState<QuoteMoney | null>(null)
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)

  // the writes started, and whether one is in flight: a read that overlaps one would bring the old
  // figures, so the write's own answer is the one shown
  const writes = useRef({ n: 0, on: false })

  useEffect(() => {
    if (at === null || writes.current.on) return
    let alive = true
    const n = writes.current.n
    getMoney(quoteId).then(
      (m) => {
        if (!alive || writes.current.n !== n) return
        // the same figures keep their object: nothing that follows them runs again
        setMoney((was) => (JSON.stringify(was) === JSON.stringify(m) ? was : m))
        setError('')
      },
      (e: Error) => alive && writes.current.n === n && setError(e.message),
    )
    return () => {
      alive = false
    }
  }, [quoteId, at])

  /** One write at a time; true once the database took it. After a refusal the money is read again:
   *  it may have changed on another screen, or the write landed and its answer did not. */
  const run = async (fn: () => Promise<QuoteMoney>): Promise<boolean> => {
    writes.current = { n: writes.current.n + 1, on: true }
    setBusy(true)
    setError('')
    try {
      setMoney(await fn())
      return true
    } catch (e) {
      setError((e as Error).message)
      await getMoney(quoteId).then(setMoney, () => undefined)
      return false
    } finally {
      writes.current.on = false
      setBusy(false)
    }
  }

  return { money, error, busy, run }
}
