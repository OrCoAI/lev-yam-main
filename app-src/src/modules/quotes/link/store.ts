// What every part of the page reads and can do. QuoteLinkApp owns the state, in memory only — a
// real link's writes go through the function and the page shows what it answers — and hands it
// down through this context.
import { createContext, useContext } from 'react'
import { dmy, hoursOf } from './format'
import type { Totals } from './totals'
import type { Agreement, FactKey, FoldKey, LinkState, Quote, SignDraft, Stroke, Sub, View } from './types'

/** How a write ended: null = it landed (the page now shows the answer); otherwise what to say —
 *  a dictionary key, or the database's own reason (Hebrew / Arabic, see `whyIn`). */
export type WriteResult = null | 'sendFailed' | 'sendBusy' | 'sendStale' | 'sendClosed' | { why: string }

/** The half of the database's "עברית / عربي" reason in the page's language. */
export function whyIn(lang: 'he' | 'ar', why: string): string {
  const [he, ar] = why.split(' / ')
  return (lang === 'ar' ? ar : he) || he || why
}

export interface LinkActions {
  toggleFact: (k: FactKey) => void
  cancelFact: () => void
  withdrawFact: (k: FactKey) => Promise<WriteResult>
  submitFact: (k: FactKey, a: string, b: string) => Promise<WriteResult>
  toggleThread: (id: string) => void
  gotoThread: (id: string) => void
  sendMessage: (id: string, text: string, name: string) => Promise<WriteResult>
  openApprove: () => void
  closeApprove: () => void
  approve: (name: string) => Promise<WriteResult>
  toSign: () => void
  toggleClause: (id: string) => void
  toggleSection: (k: FoldKey) => void
  /** unfold every clause, or fold them all */
  showClauses: (all: boolean) => void
  setSub: (sub: Sub) => void
  setSignDraft: (patch: Partial<SignDraft>) => void
  setSignature: (strokes: Stroke[]) => void
  sign: () => Promise<WriteResult>
}

export interface DemoActions {
  /** play Lev Yam's part: accept the pending change requests */
  acceptRequests: () => void
}

export interface LinkContextValue {
  s: LinkState
  q: Quote
  tot: Totals
  /** the quote on screen is the made-up one: the page shows its demo controls and stand-ins */
  isDemo: boolean
  /** what only the demo can do; null for any other quote */
  demoAct: DemoActions | null
  /** the customer can still write: comments on lines and clauses */
  canWrite: boolean
  /** the customer can still ask to change an event detail: an open quote only */
  canEdit: boolean
  /** the customer approves on the page now (the function says so); otherwise approving is a WhatsApp message */
  canApprove: boolean
  /** the contract was signed (deposit due, or deposit received) */
  isSigned: boolean
  /** an approval or a signature was not taken because the quote had changed, and the page loaded what it is now */
  updated: boolean
  /** the document on screen is the contract, not the quote / its appendix */
  isContractDoc: boolean
  /** the name of the line or clause a thread hangs on, by its anchor */
  label: (anchor: string) => string
  act: LinkActions
}

export const LinkContext = createContext<LinkContextValue | null>(null)

export function useLink(): LinkContextValue {
  const v = useContext(LinkContext)
  if (!v) throw new Error('useLink outside an open quote')
  return v
}

/** Before anyone approved, and nothing to approve yet. */
export const NOBODY: Agreement = { us: false, you: false, canApprove: false }

/** A quote as a page first opens it: nothing open, nothing asked, nobody named yet. */
export function blankState(quote: Quote, view: View): LinkState {
  return {
    view,
    sub: 'contract',
    open: null,
    approving: false,
    custName: '',
    editing: null,
    shown: [],
    unfolded: [],
    changed: false,
    canRequest: true,
    requests: {},
    signed: null,
    sigStrokes: [],
    sg: { name: '', id: '', read: false },
    threads: {},
    agreement: NOBODY,
    payment: null,
    quote,
  }
}

/** A thread's anchor: what the database and the page call it (66_quotes_comments.sql). */
export const lineAnchor = (id: string): string => `line:${id}`
export const clauseAnchor = (id: string): string => `clause:${id}`
/** a clause's id, for a 'clause:<id>' anchor; null for any other */
export const clauseOf = (anchor: string): string | null => (anchor.startsWith('clause:') ? anchor.slice(7) : null)

/**
 * Entering a view: back to the contract side, nothing open, the clauses folded, the sign form
 * knowing the customer's name and its pad empty (a signature drawn and not sent is not kept).
 */
export function enter(s: LinkState, view: View): LinkState {
  return {
    ...s,
    sigStrokes: [],
    view,
    sub: 'contract',
    open: null,
    approving: false,
    editing: null,
    shown: [],
    unfolded: [],
    sg: s.sg.name ? s.sg : { ...s.sg, name: s.custName },
  }
}

/** The six event details, in the order shown, each with the input its change request uses. */
export const FACT_INPUT: Record<FactKey, 'text' | 'date' | 'time' | 'number'> = {
  customer: 'text',
  contact: 'text',
  type: 'text',
  date: 'date',
  hours: 'time',
  guests: 'number',
}

/** The stored value of an event detail, as the change-request form edits it. */
export function factRaw(q: Quote, k: FactKey): string {
  if (k === 'hours') return q.hoursFrom
  return q[k]
}

/** A change request's hours make sense: it ends after it starts (both `hh:mm`, so they compare as text). */
export const hoursInOrder = (from: string, to: string): boolean => to > from

/** An event detail as it reads on the page; `b` is the second value, used by `hours` only. */
export function factDisp(k: FactKey, a: string, b: string): string {
  if (k === 'date') return dmy(a)
  if (k === 'hours') return hoursOf({ hoursFrom: a, hoursTo: b })
  return a
}

/** The most numbers a signature's strokes may hold, and the most strokes (68_quotes_signing.sql). */
/** the limits of a drawn signature, as quotes.sig_strokes keeps them: numbers (two a point) and strokes */
export const INK_MIN = 6
export const INK_MAX = 4000
export const STROKES_MAX = 80

/** a signature with ink enough to be one: a tap or a dot is not */
export const inkEnough = (strokes: readonly Stroke[]): boolean => strokes.reduce((n, s) => n + s.pts.length, 0) >= INK_MIN

/**
 * A drawn signature as it is sent: every point to three decimals (the database keeps three), and a
 * signature drawn with more points than it takes thinned evenly — every stroke keeps its first and
 * last point — rather than refused.
 */
export function packStrokes(drawn: readonly Stroke[]): Stroke[] {
  // past the limit, the strokes drawn last are left out
  const strokes = drawn.slice(0, STROKES_MAX)
  const total = strokes.reduce((n, s) => n + s.pts.length, 0)
  // a stroke keeps at most one point (two numbers) past every step-th, and may round one more up
  const step = Math.ceil(total / (INK_MAX - 4 * strokes.length))
  const r = (v: number) => Math.round(v * 1000) / 1000
  return strokes.map((s) => {
    const n = s.pts.length / 2
    const keep = step <= 1 || n <= 2 ? [...Array(n).keys()] : [...Array(n).keys()].filter((i) => i % step === 0 || i === n - 1)
    return { aspect: r(s.aspect), pts: keep.flatMap((i) => [r(s.pts[2 * i]), r(s.pts[2 * i + 1])]) }
  })
}
