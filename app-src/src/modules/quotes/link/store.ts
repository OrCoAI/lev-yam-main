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
  setSignature: (strokes: Stroke[], pngDataUrl: string) => void
  sign: () => void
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
  /** the page takes a signature: the demo only, until signing on the link is built (the plan's
   *  stage 6) — a real link's contract is signed through WhatsApp until then */
  canSign: boolean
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
    sigData: '',
    sigStrokes: [],
    sg: { name: '', id: '', read: false },
    threads: {},
    agreement: NOBODY,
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
 * knowing the customer's name. A drawn signature lives only in the signed views: stepping back
 * to before the signing leaves an empty pad.
 */
export function enter(s: LinkState, view: View): LinkState {
  const keepsSignature = view === 'signed' || view === 'deposit'
  return {
    ...s,
    ...(keepsSignature ? null : { sigData: '', sigStrokes: [] }),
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
