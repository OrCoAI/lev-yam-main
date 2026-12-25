// Shapes of the customer's page of a shared quote (plan: docs/plans/quotes-shared-document.md).
// Whatever loads a quote fills these shapes; the made-up one in demo.ts is one such source.

import type { LineDisc } from './totals'

export type Lang = 'he' | 'ar'

/** The page's six states. Signed, the payment decides: `signed` = the deposit is due, `deposit` = it was
 *  received (or the quote has none) and the balance is left, `paid` = nothing is left (ADR 0091). */
export type View = 'quote' | 'contract' | 'signed' | 'deposit' | 'paid' | 'expired'

/** Inside a contract view the customer can flip between the contract and its appendix (the quote). */
export type Sub = 'contract' | 'quote'

/** The three verticals a quote is built from, in their display order (the CHECK in 62_quotes_catalog.sql). */
export const VERTICALS = ['venue', 'food', 'content'] as const
export type VerticalKey = (typeof VERTICALS)[number]

/** The verticals' names, as the saved lists name them (62_quotes_catalog.sql). */
export const VERTICAL_NAMES: Record<VerticalKey, { he: string; ar: string }> = {
  venue: { he: 'מקום', ar: 'المكان' },
  food: { he: 'אוכל', ar: 'الطعام' },
  content: { he: 'תוכן', ar: 'المحتوى' },
}

export interface QuoteLine {
  id: string
  name: string
  desc: string
  qty: number
  price: number
  /** the line's own discount, when it has one */
  disc?: LineDisc
}

export interface QuoteVertical {
  key: VerticalKey
  he: string
  ar: string
  lines: QuoteLine[]
}

interface Clause {
  id: string
  t: string
  p: string
}

/** A line of the contract's "עיקרי ההסכם", as the contract holds it (in Hebrew, like the whole contract). */
export interface KeyFact {
  label: string
  value: string
  note: string
}

export interface Quote {
  number: string
  version: number
  issued: string
  updated: string
  validUntil: string
  customer: string
  contact: string
  type: string
  /** ISO date, yyyy-mm-dd */
  date: string
  hoursFrom: string
  /** '' when the stored hours are not two times: hoursFrom then holds them as written */
  hoursTo: string
  /** as the quote stores it: a number, or a range ('20–30') */
  guests: string
  /** what changed in this version, in the document's language; shown on the open quote */
  changeNote?: string
  /** VAT rate as a fraction (0.18); 0 = no VAT */
  vat: number
  discountPct: number
  depositPct: number
  verticals: QuoteVertical[]
  terms: string
  cancel: string
  /** the contract's terms: once both sides agreed (on a real link, the function sends them) — the
   *  parties as the contract names them, its clauses and key facts, and the customer's declaration */
  parties: Parties
  clauses: Clause[]
  keyFacts: KeyFact[]
  declaration: string
  /** the hash of those terms as the database holds them: signing sends it back ('' before, and in the demo) */
  contractHash: string
}

/** The parties of a contract: Lev Yam's company and who signs for it, and the customer, as written in the contract. */
export interface Parties {
  company: string
  customer: string
  signer: string
}

/** The six event details a customer can ask to change. */
export type FactKey = 'customer' | 'contact' | 'type' | 'date' | 'hours' | 'guests'

export interface ChangeRequest {
  a: string
  /** second value, used by `hours` only */
  b: string
}

/** Who approved the version on screen, and whether the customer may approve it now. */
export interface Agreement {
  us: boolean
  you: boolean
  canApprove: boolean
}

export interface Message {
  /** the order messages were written in, across all threads */
  seq: number
  who: 'you' | 'us'
  name?: string
  text: string
  isNew?: boolean
}

/** The contract's signing, as the function answers it (never the ID number, the address or the device). */
export interface SignedInfo {
  name: string
  /** dd.mm.yyyy and HH:MM in Israel; the time is '' for a signing that recorded none */
  d: string
  t: string
  /** on this page, on paper (recorded by Lev Yam), or by Lev Yam alone: the customer did not sign */
  method: 'link' | 'paper' | 'owner'
  /** the signature drawn on the link; none on paper */
  strokes: Stroke[] | null
  /** Lev Yam's signature, added at the signing: a PNG data URL, or none saved then */
  us: string | null
}

/** One line of a drawn signature, kept so it can be redrawn at any size. */
export interface Stroke {
  /** width ÷ height of the pad when the stroke was drawn */
  aspect: number
  /** x, y, x, y… as fractions (0–1) of that pad's width and height */
  pts: number[]
}

/** Where the payment of a signed quote stands (71_quotes_money.sql, quotes.link_payment). */
export interface Payment {
  /** the deposit: as received, or as planned until then; 0 = the quote has none */
  deposit: number
  /** dd.mm.yyyy; '' when none was set */
  depositDue: string
  got: number
  left: number
  /** the total as it stands now; the quote's own total is the one that was signed. Null: not said */
  total: number | null
  /** the last update agreed after the signing: its day (dd.mm.yyyy) and the participants since */
  update: { d: string; guests: string } | null
  /** what is left was added by an update after all was received */
  extra: boolean
}

export interface SignDraft {
  name: string
  id: string
  read: boolean
}

/** The sections that fold once the contract is signed (Fold.tsx). */
export type FoldKey = 'signed' | 'keyFacts' | 'clauses' | 'appendix' | 'talk'

export interface LinkState {
  view: View
  sub: Sub
  /** the open thread, by its anchor: 'line:<id>', 'clause:<id>' or 'general' */
  open: string | null
  approving: boolean
  custName: string
  editing: FactKey | null
  /** ids of the contract clauses the reader unfolded */
  shown: string[]
  /** the sections the reader opened in a signed view; every other one is folded there */
  unfolded: FoldKey[]
  /** a change Lev Yam accepted waits for the next version (on a real link: the function says so) */
  changed: boolean
  /** the customer may still ask to change an event detail (a quote still waiting for an answer) */
  canRequest: boolean
  requests: Partial<Record<FactKey, ChangeRequest>>
  signed: SignedInfo | null
  /** the signature being drawn, as strokes, in memory only until it is sent */
  sigStrokes: Stroke[]
  sg: SignDraft
  /** the threads by their anchor ('line:<id>', 'clause:<id>', 'general') */
  threads: Record<string, Message[]>
  agreement: Agreement
  /** null until the contract is signed */
  payment: Payment | null
  quote: Quote
}
