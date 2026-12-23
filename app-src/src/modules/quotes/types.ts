// Row shapes as PostgREST returns them from the `quotes` schema (30_quotes.sql).
import type { FinancePaymentMethod } from '../../types'
import { todayDbDate } from './format'
import type { FactKey as RequestField, Stroke, VerticalKey } from './link/types'

export type QuoteStatus = 'draft' | 'sent' | 'approved' | 'declined' | 'expired' | 'paid'
export const STATUSES: QuoteStatus[] = ['draft', 'sent', 'approved', 'declined', 'expired', 'paid']
export type ContractStatus = 'draft' | 'sent' | 'signed'
/** what Lev Yam sets by hand: 'signed' comes only with a signing (68_quotes_signing.sql) */
export type SettableStatus = Exclude<ContractStatus, 'signed'>

export interface ChecklistItem {
  text: string
  done: boolean
}

export interface QuoteItem {
  id: string
  desc: string
  qty: string
  price: string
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
  event_confirmed: boolean
  notes: string
  subtotal: number | null
  discount_pct: number | null
  final_price: number | null
  vat_rate: number | null
  deposit_pct: number | null
  content: Record<string, unknown>
  prep_checklist: ChecklistItem[]
  /** quotes.lead_sources.id, picked at creation (62_quotes_catalog.sql) */
  lead_source_id: string | null
  /** the last day the quote holds, set at its first publish (65_quotes_share.sql) */
  valid_until: string | null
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
  /** the signed file in quotes-docs, for a contract signed on paper (or imported) */
  document_path: string | null
  content: Record<string, unknown>
  /** what a paper signing sends back: the contract as the screen last read it */
  updated_at: string
}

/** The record of a signing (quotes.contract_signatures): read with quotes.contracts and quotes.view. */
export interface SignatureRow {
  contract_id: string
  method: 'link' | 'paper'
  version: number | null
  signer_name: string
  /** nine digits; on the link only */
  id_number: string | null
  /** the signature drawn on the link, as the database rebuilt it */
  strokes: Stroke[] | null
  /** Lev Yam's signature added when the customer signed: a PNG data URL */
  owner_signature: string | null
  ip: string | null
  user_agent: string | null
  document_path: string | null
  content_hash: string
  signed_at: string
}

export type PaymentKind = 'deposit' | 'balance'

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
  /** the recorded ones, the deposit first */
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
  default_prep_checklist: string[]
  quote_defaults: Record<string, unknown>
  contract_template: Record<string, unknown>
  /** every link at once: off, and a link answers like an unknown one (65_quotes_share.sql) */
  sharing_enabled: boolean
  /** how long a quote holds from its first publish */
  validity_days: number
}

/** Confirmed event: approved/paid, explicitly confirmed on the quote, or its contract is
 *  signed. `event_confirmed` only gets set by the in-app contract-sign trigger — staff
 *  routinely approve quotes without ever generating/signing a contract in the app, so
 *  `status` is the real-world signal and must be checked directly (2026-07-13: verified
 *  0 of 2 production 'approved' quotes had event_confirmed set). Declined/expired always
 *  lose confirmed status even if a stale event_confirmed/signed-contract flag lingers
 *  from before the quote was declined. */
export function isConfirmed(quote: QuoteRow, contract?: ContractRow): boolean {
  if (['declined', 'expired'].includes(quote.status)) return false
  return ['approved', 'paid'].includes(quote.status) || quote.event_confirmed || contract?.status === 'signed'
}

/** Confirmed event whose date has already passed but payment hasn't landed yet.
 *  Excludes dead-end statuses too — event_confirmed isn't cleared when a quote is
 *  later declined/expired, so a once-confirmed-then-declined quote must not still
 *  read as "waiting for payment". */
export function isWaitingPayment(quote: QuoteRow, contract?: ContractRow): boolean {
  if (['paid', 'declined', 'expired'].includes(quote.status)) return false
  if (!quote.event_date || !isConfirmed(quote, contract)) return false
  return quote.event_date < todayDbDate()
}
