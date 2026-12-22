import { describe, expect, it } from 'vitest'
import type { OwnerTalk } from './api'
import { threadsOf, waitingCount } from './talk'
import type { CommentRow } from './types'

const msg = (id: number, anchor: string, side: CommentRow['side'], at: string): CommentRow => ({
  id,
  quote_id: 'q',
  anchor,
  side,
  author_name: side === 'customer' ? 'דנה' : null,
  body: `m${id}`,
  version: 1,
  created_at: at,
})

const talk = (): OwnerTalk => ({
  comments: [
    msg(4, 'general', 'customer', '2027-01-02T10:00:00Z'),
    msg(1, 'line:v1', 'customer', '2027-01-01T10:00:00Z'),
    msg(2, 'line:v1', 'owner', '2027-01-01T11:00:00Z'),
    msg(3, 'line:v1', 'customer', '2027-01-01T12:00:00Z'),
  ],
  threads: [
    { quote_id: 'q', anchor: 'line:v1', resolved: false, handled_at: '2027-01-01T11:00:00Z' },
    { quote_id: 'q', anchor: 'general', resolved: false, handled_at: null },
  ],
  requests: [{ id: 9, quote_id: 'q', field: 'guests', value_a: '45', value_b: '', created_at: '2027-01-02T09:00:00Z' }],
})

describe('threadsOf', () => {
  it('orders threads by their first message and messages by when they were written', () => {
    const ts = threadsOf(talk())
    expect(ts.map((t) => t.anchor)).toEqual(['line:v1', 'general'])
    expect(ts[0].msgs.map((m) => m.id)).toEqual([1, 2, 3])
    expect(ts[0].lineId).toBe('v1')
    expect(ts[1].lineId).toBeNull()
  })

  it('a customer message is new after the last answer or handling, never before, never Lev Yam\'s', () => {
    const [line, general] = threadsOf(talk())
    expect(line.msgs.map((m) => m.isNew)).toEqual([false, false, true])
    expect(general.msgs.map((m) => m.isNew)).toEqual([true])
  })

  it('a customer message stamped in the same millisecond as the handling still counts as new', () => {
    const t = talk()
    t.threads = [{ quote_id: 'q', anchor: 'general', resolved: true, handled_at: '2027-01-02T10:00:00.000400Z' }]
    t.comments = [msg(4, 'general', 'customer', '2027-01-02T10:00:00.000100Z')]
    expect(threadsOf(t)[0].msgs[0].isNew).toBe(true)
  })

  it('a thread with no state row counts every customer message as new and is open', () => {
    const t = talk()
    t.threads = []
    const ts = threadsOf(t)
    expect(ts.map((x) => [x.newCount, x.resolved])).toEqual([[2, false], [1, false]])
  })
})

describe('waitingCount', () => {
  it('adds the new messages and the requests waiting', () => {
    expect(waitingCount(talk())).toBe(3)
    const t = talk()
    t.requests = []
    t.threads = t.threads.map((x) => ({ ...x, handled_at: '2027-02-01T00:00:00Z' }))
    expect(waitingCount(t)).toBe(0)
  })
})
