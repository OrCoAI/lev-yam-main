// The quote screen's writes, one at a time. A change made while a write is on its way waits and
// goes out with the next one, merged: a later value of a column replaces an earlier one. When a
// run of writes is over the screen holds the row the database holds — the one the last write
// returned, or, if a write failed, a fresh read, which takes the failed change back off the
// screen. If that read fails too (no connection), what was typed stays on the screen, is reported
// as kept, and goes out again with the next change, or with an empty one ("try again").
// A failure is counted per column: a column a later write of the same run stored is saved, whatever
// an earlier write of it did. No React here: save-queue.test.ts walks the failure paths.

export interface SaveIO<Row> {
  write: (patch: Partial<Row>) => Promise<Row>
  read: () => Promise<Row>
  /** Put this row on the screen — under `typed`, the changes made since, which are not sent yet. */
  show: (row: Row, typed: Partial<Row> | null) => void
  /** A run of writes begins. */
  start: () => void
  /** A run is over. null: everything is stored. Otherwise what the failed write said, and
   *  whether its changes are still on the screen, unsaved (`kept`), or were taken back off it. */
  end: (failure: { why: string; kept: boolean } | null) => void
}

/** A column a write of this run failed to store: the value it carried, what the write said, and
 *  whether a fresh read has since taken it back off the screen. */
interface Failed {
  value: unknown
  why: string
  back: boolean
}

const some = <T extends object>(patch: T | null): T | null => (patch && Object.keys(patch).length ? patch : null)

export function saveQueue<Row extends object>(io: SaveIO<Row>): (patch: Partial<Row>) => void {
  // the changes not yet sent
  let waiting: Partial<Row> | null = null
  // changes a run could neither write nor take back off the screen
  let unsaved: Partial<Row> | null = null
  let writing = false

  function take(): Partial<Row> | null {
    const next = some(waiting)
    waiting = null
    return next
  }

  async function run() {
    let stored: Row | null = null
    const failed = new Map<string, Failed>()
    const onScreen = () => [...failed].filter(([, f]) => !f.back)
    for (let next = take(); next; next = take()) {
      try {
        stored = await io.write(next)
        for (const k of Object.keys(next)) failed.delete(k)
      } catch (e) {
        const why = e instanceof Error ? e.message : ''
        for (const [k, value] of Object.entries(next)) failed.set(k, { value, why, back: false })
      }
      if (onScreen().length && !some(waiting)) {
        try {
          const fresh = await io.read()
          stored = fresh
          for (const f of failed.values()) f.back = true
          // shown now: a later failure in this run must not leave the refused change on the screen
          io.show(fresh, waiting)
        } catch {
          /* the failed columns stay on the screen: it could not be put back */
        }
      }
    }
    const kept = onScreen()
    if (kept.length) unsaved = Object.fromEntries(kept.map(([k, f]) => [k, f.value])) as Partial<Row>
    else if (stored) io.show(stored, null)
    writing = false
    // by what happened, not by the message: a failure can come with an empty one. The reason
    // shown is one of a column that still counts — a kept one first.
    const [first] = kept.length ? kept : [...failed]
    io.end(first ? { why: first[1].why, kept: kept.length > 0 } : null)
  }

  return (patch) => {
    waiting = { ...waiting, ...patch }
    if (writing) return
    waiting = some({ ...unsaved, ...waiting })
    // nothing to send: an empty change with nothing kept
    if (!waiting) return
    writing = true
    unsaved = null
    io.start()
    void run()
  }
}
