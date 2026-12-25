// Row shapes as PostgREST returns them from the `quotes` schema (30_quotes.sql).
import type { FinancePaymentMethod } from '../../types'
import type { LineDisc } from './link/totals'
import type { FactKey as RequestField, Stroke, VerticalKey } from './link/types'

export type QuoteStatus = 'draft' | 'sent' | 'approved' | 'declined' | 'expired' | 'paid'
export const STATUSES: QuoteStatus[] = ['draft', 'sent', 'approved', 'declined', 'expired', 'paid']
export type ContractStatus = 'draft' | 'sent' | 'signed'
/** what Lev Yam sets by hand: 'signed' comes only with a signing (68_quotes_signing.sql) */
export type SettableStatus = Exclude<ContractStatus, 'signed'>

export interface QuoteItem {
  id: string
  desc: string
  qty: string | number
  price: string | number
  /** written by an approved update (69_quotes_amendments.sql) */
  disc?: LineDisc
}

export interface AgendaItem {
  time: string
  activity: string
}

export interface QuoteTweaks {
  showVat: boolean
  showDiscount: boolean
  leftSection: 'off' | 'included' | 'agenda'
  showTerms: boolean
}

/** The document body stored in quotes.quotes.content (jsonb) — same shape as
 *  the master template's DEFAULT_DATA, minus the client fields (columns). */
export interface QuoteContent {
  greeting: string
  items: QuoteItem[]
  included: string[]
  agenda: AgendaItem[]
  vatRate: number
  discountPct: string
  depositPct: string
  cancellation: string
  terms: string
  tweaks: QuoteTweaks
}

export interface QuoteRow {
  id: string
  quote_number: string
  customer_name: string
  contact_person: string
  phone: string
  email: string
  event_type: string
  event_date: string | null // YYYY-MM-DD
  guests: string
  hours: string
  issue_date: string // YYYY-MM-DD
  status: QuoteStatus
  sent_date: string | null
  paid_date: string | null
  archived: boolean
  /** Lev Yam closed it: everything was done (set_closed) */
  closed_at: string | null
  event_confirmed: boolean
  notes: string
  subtotal: number | null
  discount_pct: number | null
  final_price: number | null
  vat_rate: number | null
  deposit_pct: number | null
  content: Record<string, unknown>
  /** quotes.lead_sources.id, picked at creation (62_quotes_catalog.sql) */
  lead_source_id: string | null
  /** the last day the quote holds, set at its first publish (65_quotes_share.sql) */
  valid_until: string | null
  /** an old quote marked paid by hand and updated since: what it had been paid for (69_quotes_amendments.sql) */
  paid_before: number | null
  /** what a request to change it sends back: the quote as the screen last read it */
  updated_at: string
}

/** What a request asks (quotes.amendments, 69): the final participants and price, or no deposit. */
export type AmendKind = 'final' | 'waive_deposit'
/** What the quote says, or is to say. */
export interface AmendView {
  guests: string
  total: number
  deposit: number
  lines: { name: string; qty: number; price: number; disc: LineDisc | null }[]
}
export interface Amendment {
  id: string
  kind: AmendKind
  state: 'pending' | 'approved' | 'declined' | 'withdrawn'
  reason: string
  /** how the customer agreed, as Lev Yam wrote it */
  customerOk: string
  afterSigning: boolean
  /** asked by whoever is looking */
  mine: boolean
  /** who asked, for the one who approves; null for anybody else */
  by: string | null
  before: AmendView
  after: AmendView
  at: string
  decidedAt: string | null
  note: string
}
export interface Amendments {
  /** why each cannot be asked now, in both languages; null when it can */
  final: string | null
  waive: string | null
  /** the newest first */
  list: Amendment[]
}
/** What an update changes in one line; `disc: null` takes its discount off. */
export interface LinePatch {
  qty?: number
  price?: number
  disc?: LineDisc | null
}

/** A published version (quotes.quote_versions, 65): what the customer's link shows. Never changes. */
export interface QuoteVersionRow {
  id: string
  quote_id: string
  version: number
  change_note: string
  published_at: string
}

/** One side's approval of one published version (quotes.approvals, 67). Read with quotes.view. */
export interface ApprovalRow {
  version: number
  side: 'owner' | 'customer'
  /** 'link': the customer on the page, with the name they typed; 'owner_manual': Lev Yam recorded it, saying how */
  method: 'link' | 'owner' | 'owner_manual'
  name: string | null
  note: string | null
  created_at: string
}

/** The quote's private link (quotes.share_links, 65). Read with quotes.manage + quotes.view. */
export interface ShareLinkRow {
  quote_id: string
  token: string
  enabled: boolean
  created_at: string
  replaced_at: string | null
  /** the last version the customer's page reported as shown, and when */
  seen_version: number | null
  seen_at: string | null
}

export type LinkAction = 'create' | 'enable' | 'disable' | 'replace'

/** A message on a shared quote (quotes.comments, 66): the customer's through the link, or Lev Yam's.
 *  `anchor` is 'general', 'line:<id>' or 'clause:<id>'. Never edited or deleted. */
export interface CommentRow {
  id: number
  quote_id: string
  anchor: string
  side: 'customer' | 'owner'
  /** the name the customer gave; null on Lev Yam's messages */
  author_name: string | null
  body: string
  version: number
  created_at: string
}

/** Per quote and anchor (quotes.comment_threads, 66): handled or not, and when Lev Yam last answered or handled it. */
export interface ThreadRow {
  quote_id: string
  anchor: string
  resolved: boolean
  handled_at: string | null
}

/** The six event details a customer can ask to change: the customer page's own. */
export type { RequestField }

/** A customer's request to change one event detail (quotes.change_requests, 66); only pending ones are read. */
export interface ChangeRequestRow {
  id: number
  quote_id: string
  field: RequestField
  /** the value asked for; for hours the start, with the end in value_b */
  value_a: string
  value_b: string
  created_at: string
}

// the vertical keys are the customer page's, shared (owner code may import from link/, not back)
export { VERTICALS } from './link/types'
export type Vertical = VerticalKey

/** quotes.catalog_items — the saved list of one vertical. Removing archives (active = false). */
export interface CatalogItem {
  id: string
  vertical: Vertical
  name: string
  description: string
  price: number | null
  sort: number
  active: boolean
}

/** quotes.lead_sources — where a customer came from. Removing archives. */
export interface LeadSource {
  id: string
  label: string
  sort: number
  active: boolean
}

/** Snapshot stored in contracts.content at generation time. */
export interface ContractContent {
  data: Record<string, string>
  clauses: { title: string; text: string }[]
  fields: { key: string; label: string; notes: string; suffix?: string }[]
  ownerSignature: string
}

export interface ContractRow {
  id: string
  quote_id: string
  contract_number: string
  status: ContractStatus
  generated_date: string
  sent_date: string | null
  signed_date: string | null
  signed_name: string | null
  /** how it was signed, readable without the signing record; null before, and for one signed before the record existed */
  signed_method: SignatureRow['method'] | null
  /** the signed file in quotes-docs, for a contract signed on paper (or imported) */
  document_path: string | null
  content: Record<string, unknown>
  /** what a paper signing sends back: the contract as the screen last read it */
  updated_at: string
}

/** The record of a signing (quotes.contract_signatures): read with quotes.contracts and quotes.view. */
export interface SignatureRow {
  contract_id: string
  /** 'owner': closed by Lev Yam's signature alone, the customer did not sign */
  method: 'link' | 'paper' | 'owner'
  version: number | null
  signer_name: string
  /** nine digits; on the link only */
  id_number: string | null
  /** the signature drawn on the link, as the database rebuilt it */
  strokes: Stroke[] | null
  /** Lev Yam's signature at that moment (never on paper): a PNG data URL */
  owner_signature: string | null
  ip: string | null
  user_agent: string | null
  document_path: string | null
  content_hash: string
  signed_at: string
}

/** 'extra': what an update added after all was paid; 'refund': money given back, its amount negative */
export type PaymentKind = 'deposit' | 'balance' | 'extra' | 'refund'

/** The money of a quote, as quotes.quote_money answers it (71_quotes_money.sql). */
export interface QuoteMoney {
  /** both sides agreed: expenses can be written */
  open: boolean
  total: number
  got: number
  left: number
  /** the deposit as planned; 0 = the quote has none */
  deposit: number
  depositDue: string | null
  /** an old quote marked paid by hand before its first update: what counts as received; null for any other */
  before: number | null
  /** updated after signing: the planned deposit is no longer what the recorded one is measured by */
  updated: boolean
  /** the recorded ones: the deposit, the balance, then the rest in the order they were recorded */
  payments: { id: string; kind: PaymentKind; amount: number; date: string; method: FinancePaymentMethod; reference: string }[]
  /** a row per vertical: what it brings in before VAT and after the discount, and what was spent */
  profit: { vertical: Vertical; income: number; expense: number }[]
  expenses: {
    id: string
    vertical: Vertical
    what: string
    supplier: string
    /** typed in finance and attached here */
    attached: boolean
    voided: boolean
    amount: number
    date: string
    method: FinancePaymentMethod | null
  }[]
}

/** An expense typed in finance that no quote holds: its note, and its category's name. */
export interface AttachableExpense {
  id: string
  amount: number
  date: string
  note: string
  he: string | null
  ar: string | null
}

export interface QuoteSettings {
  quote_defaults: Record<string, unknown>
  contract_template: Record<string, unknown>
  /** every link at once: off, and a link answers like an unknown one (65_quotes_share.sql) */
  sharing_enabled: boolean
  /** how long a quote holds from its first publish */
  validity_days: number
}

/** what the home shows of a contract */
export type ContractHead = Pick<ContractRow, 'quote_id' | 'status' | 'contract_number'>

/** Where a quote stands, as the board answers it (72_quotes_board.sql): 'signed' and 'deposit' are
 *  read from the contract and the payments; the rest are the stored statuses, 'approved' as 'agreed'. */
export type Stage = 'draft' | 'sent' | 'agreed' | 'signed' | 'deposit' | 'paid' | 'declined' | 'expired'
export const STAGES: Stage[] = ['draft', 'sent', 'agreed', 'signed', 'deposit', 'paid', 'declined', 'expired']
/** whose turn it is; 'later': nobody's now, it comes back by itself on a day */
export type Turn = 'us' | 'customer' | 'later' | 'done' | 'none'
export type StepKey =
  | 'build' | 'publish' | 'publish_update' | 'link' | 'send' | 'approve' | 'approve_last' | 'approve_customer'
  | 'answer' | 'date_change' | 'extend' | 'date_passed' | 'contract' | 'contract_fix' | 'sign' | 'sign_now'
  | 'deposit' | 'collect_later' | 'balance' | 'expenses' | 'expenses_later' | 'close' | 'close_later' | 'done' | 'declined' | 'archived'
  | 'extra' | 'refund' | 'approve_change' | 'change_waits'
  | 'old_draft' | 'old_sent' | 'collect_old' | 'expired_old'

/** changed since it was published, or published anew and not opened yet */
export type Gap = 'changed' | 'unseen'

/** One quote's place and next step (quotes.board). No screen works these out for itself. */
export interface NextStep {
  id: string
  stage: Stage
  who: Turn
  step: StepKey
  late: boolean
  /** what the customer wrote or asked for that is not dealt with */
  unseen: number
  /** the day the step speaks of: a due date, the event, the end of the validity */
  day: string | null
  /** what to collect; null without finance.view */
  amount: number | null
  version: number | null
  /** both sides approved the latest version */
  agreed: boolean
  /** the customer has another version than Lev Yam sees; null: the same one */
  gap: Gap | null
  /** the latest version the customer opened on the link */
  seen: number | null
  /** moves with anything the quote's screens show */
  rev: string
}
