// The conversation of one quote as Lev Yam's screen shows it (66_quotes_comments.sql): threads in
// the order they began, each with its messages and which of them are new — a customer's message
// Lev Yam has not answered or marked handled since — and the count the tab shows. No React here,
// so the rules are tested on their own (talk.test.ts).
import type { OwnerTalk } from './api'
import type { CommentRow } from './types'

export interface TalkMessage extends CommentRow {
  isNew: boolean
}

export interface TalkThread {
  anchor: string
  /** the line it hangs on, for a 'line:<id>' anchor */
  lineId: string | null
  /** the contract's clause it hangs on, for a 'clause:<id>' anchor */
  clauseId: string | null
  resolved: boolean
  msgs: TalkMessage[]
  newCount: number
}

const time = (iso: string | null): number => (iso ? Date.parse(iso) : Number.NEGATIVE_INFINITY)

export function threadsOf(talk: OwnerTalk): TalkThread[] {
  const state = new Map(talk.threads.map((t) => [t.anchor, t]))
  const by = new Map<string, CommentRow[]>()
  for (const c of [...talk.comments].sort((a, b) => a.id - b.id)) {
    const list = by.get(c.anchor)
    if (list) list.push(c)
    else by.set(c.anchor, [c])
  }
  return [...by].map(([anchor, list]) => {
    const t = state.get(anchor)
    const seen = time(t?.handled_at ?? null)
    // a tie counts as new: the stamps reach the browser to the millisecond, and a message missed is worse than one shown twice
    const msgs = list.map((c) => ({ ...c, isNew: c.side === 'customer' && time(c.created_at) >= seen }))
    return {
      anchor,
      lineId: anchor.startsWith('line:') ? anchor.slice(5) : null,
      clauseId: anchor.startsWith('clause:') ? anchor.slice(7) : null,
      resolved: t?.resolved ?? false,
      msgs,
      newCount: msgs.filter((m) => m.isNew).length,
    }
  })
}

/** What waits for Lev Yam: new messages and the requests not yet decided. */
export const waitingCount = (talk: OwnerTalk, threads: TalkThread[] = threadsOf(talk)): number =>
  threads.reduce((n, t) => n + t.newCount, 0) + talk.requests.length

/** where the change requests stand on the tab, beside the threads' anchors */
export const REQUESTS = 'requests'

/** Where "answer the customer" leads: the first thread with a new message, else the requests to decide. */
export const firstWaiting = (talk: OwnerTalk, threads: TalkThread[]): string | null =>
  threads.find((t) => t.newCount > 0)?.anchor ?? (talk.requests.length > 0 ? REQUESTS : null)
