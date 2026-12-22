// A screen's writes through the save queue (save-queue.ts holds the rules and their tests): the
// change shows at once, the writes go out one at a time, and leaving the page while one is on its
// way, or with a change that could not be saved, asks first. Used by the quote screen and the
// contract screen; each is built per row, so the queue is made once per screen. It calls the
// write and the read the screen rendered last, so they may close over the screen's state.
import { useCallback, useEffect, useRef, useState } from 'react'
import type { Dispatch, SetStateAction } from 'react'
import { saveQueue } from './save-queue'

export interface SaveState<Row> {
  save: (patch: Partial<Row>) => void
  /** a write is on its way */
  pending: boolean
  /** the last run of writes all landed */
  saved: boolean
  /** what a failed write said, and whether its changes are still on the screen, unsaved */
  saveError: { why: string; kept: boolean } | null
}

export function useSaveQueue<Row extends object>(
  write: (patch: Partial<Row>) => Promise<Row>,
  read: () => Promise<Row>,
  setRow: Dispatch<SetStateAction<Row | null>>,
): SaveState<Row> {
  const [pending, setPending] = useState(false)
  const [saved, setSaved] = useState(false)
  const [saveError, setSaveError] = useState<SaveState<Row>['saveError']>(null)
  // the write and the read the screen rendered last, read when the queue calls them
  const calls = useRef({ write, read })
  useEffect(() => {
    calls.current = { write, read }
  })
  // it holds what waits to be sent, so it lives as long as the screen; made at the first change
  const queue = useRef<((patch: Partial<Row>) => void) | null>(null)
  const save = useCallback(
    (patch: Partial<Row>) => {
      setRow((r) => r && { ...r, ...patch })
      queue.current ??= saveQueue<Row>({
        write: (p) => calls.current.write(p),
        read: () => calls.current.read(),
        show: (fresh, typed) => setRow({ ...fresh, ...typed }),
        start: () => {
          setPending(true)
          setSaveError(null)
        },
        end: (failure) => {
          setSaveError(failure)
          setSaved(!failure)
          setPending(false)
        },
      })
      queue.current(patch)
    },
    [setRow],
  )

  // leaving while a write is on its way, or with changes that were not saved, would lose them
  useLeaveGuard(pending || saveError?.kept === true)

  return { save, pending, saved, saveError }
}

/** While `atRisk`, closing or reloading the page asks first. */
export function useLeaveGuard(atRisk: boolean): void {
  useEffect(() => {
    if (!atRisk) return
    const warn = (e: BeforeUnloadEvent) => e.preventDefault()
    window.addEventListener('beforeunload', warn)
    return () => window.removeEventListener('beforeunload', warn)
  }, [atRisk])
}
