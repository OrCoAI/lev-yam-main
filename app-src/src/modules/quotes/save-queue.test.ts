import { describe, expect, it } from 'vitest'
import { saveQueue } from './save-queue'

interface Row {
  status: string
  notes: string
  content: string
}
type Patch = Partial<Row>
type Failure = { why: string; kept: boolean } | null

/** A database of one row and a screen, with the writes and reads held until the test lets each
 *  one through ('ok') or fails it (an Error, or anything else thrown). */
function bench() {
  let db: Row = { status: 'draft', notes: '', content: '' }
  let screen: Row = { ...db }
  const sent: Patch[] = []
  const ends: Failure[] = []
  const held: { kind: 'write' | 'read'; go: (how: 'ok' | Error) => void }[] = []
  const hold = <T>(kind: 'write' | 'read', ok: () => T) =>
    new Promise<T>((resolve, reject) => {
      held.push({ kind, go: (how) => (how === 'ok' ? resolve(ok()) : reject(how)) })
    })
  const queue = saveQueue<Row>({
    write: (patch) => {
      sent.push(patch)
      return hold('write', () => (db = { ...db, ...patch }))
    },
    read: () => hold('read', () => ({ ...db })),
    show: (row, typed) => {
      screen = { ...row, ...typed }
    },
    start: () => {},
    end: (failure) => ends.push(failure),
  })
  return {
    /** what the screen does on a change: show it, then queue it */
    save(patch: Patch) {
      screen = { ...screen, ...patch }
      queue(patch)
    },
    /** let the oldest held call through, or fail it */
    async next(kind: 'write' | 'read', how: 'ok' | Error = 'ok') {
      const call = held.shift()
      expect(call?.kind).toBe(kind)
      call?.go(how)
      await new Promise((r) => setTimeout(r))
    },
    get db() {
      return db
    },
    get screen() {
      return screen
    },
    get idle() {
      return held.length === 0
    },
    sent,
    ends,
  }
}

const refused = new Error('refused')
const last = <T>(list: T[]): T | undefined => list[list.length - 1]

describe('saveQueue', () => {
  it('writes a change and shows the stored row', async () => {
    const b = bench()
    b.save({ notes: 'a' })
    await b.next('write')
    expect(b.db.notes).toBe('a')
    expect(b.screen).toEqual(b.db)
    expect(b.ends).toEqual([null])
  })

  it('sends the changes made during a write together, the later value of a column winning', async () => {
    const b = bench()
    b.save({ notes: 'a' })
    b.save({ notes: 'ab' })
    b.save({ status: 'sent' })
    b.save({ notes: 'abc' })
    await b.next('write')
    await b.next('write')
    expect(b.sent).toEqual([{ notes: 'a' }, { notes: 'abc', status: 'sent' }])
    expect(b.screen).toEqual(b.db)
    expect(b.ends).toEqual([null])
  })

  it('takes a refused change back off the screen', async () => {
    const b = bench()
    b.save({ status: 'paid' })
    await b.next('write', refused)
    await b.next('read')
    expect(b.screen.status).toBe('draft')
    expect(b.ends).toEqual([{ why: 'refused', kept: false }])
  })

  it('reports a failure that comes with no message', async () => {
    const b = bench()
    b.save({ status: 'paid' })
    await b.next('write', new Error(''))
    await b.next('read')
    expect(b.ends).toEqual([{ why: '', kept: false }])
  })

  it('keeps what was typed when the row cannot be read back, and sends it with the next change', async () => {
    const b = bench()
    b.save({ content: 'A' })
    await b.next('write', new Error('offline'))
    await b.next('read', new Error('offline'))
    expect(b.screen.content).toBe('A')
    expect(b.ends).toEqual([{ why: 'offline', kept: true }])

    b.save({ notes: 'n' })
    await b.next('write')
    expect(last(b.sent)).toEqual({ content: 'A', notes: 'n' })
    expect(b.screen).toEqual(b.db)
    expect(last(b.ends)).toBeNull()
  })

  it('"try again" is an empty change: it sends what was kept', async () => {
    const b = bench()
    b.save({ content: 'A' })
    await b.next('write', new Error('offline'))
    await b.next('read', new Error('offline'))
    b.save({})
    await b.next('write')
    expect(last(b.sent)).toEqual({ content: 'A' })
    expect(b.db.content).toBe('A')
    expect(last(b.ends)).toBeNull()
  })

  it('a newer value typed after a kept one replaces it', async () => {
    const b = bench()
    b.save({ content: 'A' })
    await b.next('write', new Error('offline'))
    await b.next('read', new Error('offline'))
    b.save({ content: 'B' })
    await b.next('write')
    expect(last(b.sent)).toEqual({ content: 'B' })
  })

  it('a column a later write stored is saved, whatever an earlier write of it did', async () => {
    const b = bench()
    b.save({ content: 'A' })
    b.save({ content: 'AB' })
    await b.next('write', new Error('offline'))
    await b.next('write')
    // nothing is left unsaved: no read, no error, and nothing stale goes out later
    expect(b.idle).toBe(true)
    expect(b.ends).toEqual([null])
    expect(b.screen).toEqual(b.db)
    b.save({ notes: 'n' })
    await b.next('write')
    expect(last(b.sent)).toEqual({ notes: 'n' })
    expect(b.db.content).toBe('AB')
  })

  it('still reports the columns a later write did not store', async () => {
    const b = bench()
    b.save({ status: 'paid' })
    b.save({ notes: 'n' })
    await b.next('write', refused)
    await b.next('write')
    await b.next('read')
    expect(b.db).toMatchObject({ status: 'draft', notes: 'n' })
    expect(b.screen).toEqual(b.db)
    expect(b.ends).toEqual([{ why: 'refused', kept: false }])
  })

  it('a refused change leaves the screen even when the run then ends without a connection', async () => {
    const b = bench()
    b.save({ status: 'paid' })
    await b.next('write', refused)
    // a note is typed while the row is read back
    b.save({ notes: 'n' })
    await b.next('read')
    expect(b.screen).toMatchObject({ status: 'draft', notes: 'n' })
    await b.next('write', new Error('offline'))
    await b.next('read', new Error('offline'))
    // on the screen: the stored status and the kept note — exactly what goes out next
    expect(b.screen).toMatchObject({ status: 'draft', notes: 'n' })
    expect(b.ends).toEqual([{ why: 'offline', kept: true }])
    b.save({})
    await b.next('write')
    expect(last(b.sent)).toEqual({ notes: 'n' })
    expect(b.db).toMatchObject({ status: 'draft', notes: 'n' })
  })

  it('a change taken back and then typed again and stored is not a failure', async () => {
    const b = bench()
    b.save({ content: 'A' })
    await b.next('write', new Error('blip'))
    // typed again while the row is read back
    b.save({ content: 'AB' })
    await b.next('read')
    expect(b.screen.content).toBe('AB')
    await b.next('write')
    expect(b.db.content).toBe('AB')
    expect(b.screen).toEqual(b.db)
    expect(b.ends).toEqual([null])
  })

  it('gives the reason of the change that is still not stored, not of one a later write stored', async () => {
    const b = bench()
    b.save({ status: 'paid' })
    await b.next('write', refused)
    b.save({ content: 'A' })
    await b.next('read')
    b.save({ content: 'AB' })
    await b.next('write', new Error('blip'))
    await b.next('write')
    expect(b.idle).toBe(true)
    expect(b.db).toMatchObject({ status: 'draft', content: 'AB' })
    expect(b.screen).toEqual(b.db)
    expect(b.ends).toEqual([{ why: 'refused', kept: false }])
  })

  it('a row that could not be read back is read again after the next write of the run', async () => {
    const b = bench()
    b.save({ status: 'paid' })
    await b.next('write', refused)
    b.save({ notes: 'n' })
    await b.next('read', new Error('offline'))
    await b.next('write')
    await b.next('read')
    expect(b.db).toMatchObject({ status: 'draft', notes: 'n' })
    expect(b.screen).toEqual(b.db)
    expect(b.ends).toEqual([{ why: 'refused', kept: false }])
  })

  it('sends nothing for an empty change when nothing is kept', async () => {
    const b = bench()
    b.save({})
    expect(b.idle).toBe(true)
    expect(b.sent).toEqual([])
    expect(b.ends).toEqual([])
    // ...nor when it arrives during a write
    b.save({ notes: 'a' })
    b.save({})
    await b.next('write')
    expect(b.idle).toBe(true)
    expect(b.sent).toEqual([{ notes: 'a' }])
    expect(b.ends).toEqual([null])
  })
})
