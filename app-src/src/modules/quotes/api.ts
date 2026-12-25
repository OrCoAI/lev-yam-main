// Data access for the quotes module. Every call goes through PostgREST with the
// user's JWT — RLS + the triggers in 30_quotes.sql enforce all invariants
// (stamps, immutability, event confirmation); this file just moves data.
import { quotes, supabase } from '../../lib/supabase'
import type { FinancePaymentMethod } from '../../types'
import { newContent, readDefaults } from './content'
import type { QuoteDefaults } from './content'
import type { Clause, Fact, Template } from './contract'
import type {
  AmendKind,
  Amendments,
  ApprovalRow,
  AttachableExpense,
  CatalogItem,
  ChangeRequestRow,
  CommentRow,
  ContractHead,
  ContractRow,
  SettableStatus,
  LeadSource,
  LinePatch,
  LinkAction,
  NextStep,
  PaymentKind,
  QuoteMoney,
  QuoteRow,
  QuoteSettings,
  QuoteStatus,
  QuoteVersionRow,
  ShareLinkRow,
  SignatureRow,
  ThreadRow,
  Vertical,
} from './types'
import { whatChanged, type VersionChanges } from './what-changed'

export interface AllData {
  quotes: QuoteRow[]
  contracts: ContractHead[]
  /** by quote id */
  board: Record<string, NextStep>
}

// PostgREST answers 204 with error === null when RLS filters out every target
// row, so a denied UPDATE/DELETE looks exactly like a success. Appending
// .select() makes the affected rows observable; zero rows means the write was
// silently dropped and must surface as an error (it reaches alert() directly,
// hence the bilingual text).
const WRITE_DENIED = 'השמירה נדחתה — אין הרשאה מתאימה / تم رفض الحفظ — لا توجد صلاحية مناسبة'
function assertWritten<T>(data: T[] | null): asserts data is T[] {
  if (!data || data.length === 0) throw new Error(WRITE_DENIED)
}

/** Lazy sweep (parity with serve.py): sent → expired after 7 days. Run once
 *  per dashboard mount — not on every reload. Failures are ignored: a load
 *  must not break if the sweep is unavailable. */
export async function autoExpire(): Promise<void> {
  try {
    await quotes().rpc('auto_expire')
  } catch {
    /* ignore */
  }
}

/** `known`: the board, when it was just read. */
export async function loadAll(known?: AllData['board']): Promise<AllData> {
  const [q, c, board] = await Promise.all([
    quotes()
      .from('quotes')
      .select('*')
      .order('issue_date', { ascending: false })
      .order('quote_number', { ascending: false }),
    quotes().from('contracts').select('quote_id, status, contract_number'),
    known ?? getBoard(),
  ])
  if (q.error) throw new Error(q.error.message)
  if (c.error) throw new Error(c.error.message)
  // a quote made between the two reads has no step yet; it shows on the next load
  return { quotes: ((q.data as QuoteRow[]) ?? []).filter((r) => board[r.id]), contracts: (c.data as ContractHead[]) ?? [], board }
}

/** The stage and next step of every quote, or of one, by id (72_quotes_board.sql). */
export async function getBoard(quoteId?: string): Promise<Record<string, NextStep>> {
  const { data, error } = await quotes().rpc('board', quoteId ? { p_quote: quoteId } : {})
  if (error) throw new Error(error.message)
  return Object.fromEntries((data as NextStep[]).map((n) => [n.id, n]))
}

/** The quote's private link while it is on, for a holder of quotes.manage; null for anyone else. */
export async function getOpenToken(quoteId: string): Promise<string | null> {
  const { data, error } = await quotes().from('share_links').select('token').eq('quote_id', quoteId).eq('enabled', true).maybeSingle()
  if (error) throw new Error(error.message)
  return (data as Pick<ShareLinkRow, 'token'> | null)?.token ?? null
}

export async function getQuote(id: string): Promise<QuoteRow> {
  const { data, error } = await quotes().from('quotes').select('*').eq('id', id).single()
  if (error) throw new Error(error.message)
  return data as QuoteRow
}

export async function createQuote(fields: {
  customer_name: string
  contact_person: string
  phone: string
  email: string
  event_type: string
  event_date: string // '' allowed
  guests: string
  hours: string
  lead_source_id: string // '' = none picked
}): Promise<QuoteRow> {
  // a new quote is a vertical one, starting from the settings' defaults (deposit, VAT, the two texts)
  const content = newContent(readDefaults((await getSettings()).quote_defaults))
  const { data, error } = await quotes()
    .from('quotes')
    .insert({ ...fields, event_date: fields.event_date || null, lead_source_id: fields.lead_source_id || null, content })
    .select()
    .single()
  if (error) throw new Error(error.message)
  return data as QuoteRow
}

/** Writes the patch and returns the row as the database now holds it — its totals and the dates a
 *  status change stamps are the database's, not the caller's. */
export async function updateQuote(id: string, patch: Partial<QuoteRow>): Promise<QuoteRow> {
  const { data, error } = await quotes().from('quotes').update(patch).eq('id', id).select()
  if (error) throw new Error(error.message)
  assertWritten(data)
  return data[0] as QuoteRow
}

export const setQuoteStatus = (id: string, status: QuoteStatus) => updateQuote(id, { status })
export const setQuoteNotes = (id: string, notes: string) => updateQuote(id, { notes })
export const setQuoteArchived = (id: string, archived: boolean) => updateQuote(id, { archived })

export async function deleteQuote(id: string): Promise<void> {
  // A signed contract blocks this at the DB level (legal record) — the trigger's
  // Hebrew message surfaces to the caller.
  const { data, error } = await quotes().from('quotes').delete().eq('id', id).select('id')
  if (error) throw new Error(error.message)
  assertWritten(data)
}

// ── contracts (64_quotes_contract_template.sql) ─────────────────────────────
// A contract is built in the database, from the template in the settings and the quote: the
// browser sends ids, never the contract's text. Both functions need quotes.contracts and quotes.view.

/** create: the quote's first contract (refused if it has one). rebuild: the template's text again.
 *  refresh: keep the contract's clauses and the lines the template set, and refresh only what the
 *  quote fills. A rebuilt or refreshed contract that was sent is a draft again. */
export type BuildMode = 'create' | 'rebuild' | 'refresh'
export async function generateContract(quoteId: string, mode: BuildMode = 'create'): Promise<ContractRow> {
  const { data, error } = await quotes().rpc('generate_contract', { p_quote: quoteId, p_mode: mode })
  if (error) throw new Error(error.message)
  return data as ContractRow
}

/** The owner's edit of one contract: its clauses, and the value and note of the lines the template set. */
export async function saveContractText(
  id: string,
  clauses: Clause[],
  facts: Pick<Fact, 'key' | 'value' | 'note'>[],
): Promise<ContractRow> {
  const { data, error } = await quotes().rpc('save_contract_text', { p_contract: id, p_clauses: clauses, p_facts: facts })
  if (error) throw new Error(error.message)
  return data as ContractRow
}

export async function getContractByQuote(quoteId: string): Promise<ContractRow | null> {
  const { data, error } = await quotes().from('contracts').select('*').eq('quote_id', quoteId).maybeSingle()
  if (error) throw new Error(error.message)
  return data as ContractRow | null
}

/** The contract as it now stands: a draft or sent. Signing is the customer's on the link, or
 *  Lev Yam's record of a paper signature (markSignedPaper) — never a status picked here. */
export async function setContractStatus(id: string, status: SettableStatus): Promise<ContractRow> {
  const { data, error } = await quotes().rpc('set_contract_status', { p_contract: id, p_status: status })
  if (error) throw new Error(error.message)
  return data as ContractRow
}

export async function getSettings(): Promise<QuoteSettings> {
  const { data, error } = await quotes().from('settings').select('*').single()
  if (error) throw new Error(error.message)
  return data as QuoteSettings
}

async function updateSettings(patch: Partial<QuoteSettings>): Promise<void> {
  const { data, error } = await quotes().from('settings').update(patch).eq('id', true).select('id')
  if (error) throw new Error(error.message)
  assertWritten(data)
}

/** The contract template; the database refuses one that is not its shape (needs quotes.settings). */
export const saveContractTemplate = (template: Template) =>
  updateSettings({ contract_template: template as unknown as Record<string, unknown> })

/** Writes the defaults a new quote starts with, and with them (in the same write) any other
 *  settings column given — the sharing switch and the validity a first publish sets. The other
 *  keys of quote_defaults (the deposit's due days, read by the money plan) are kept: the row is
 *  read, merged and written back. */
export async function saveQuoteDefaults(
  d: QuoteDefaults,
  more: Pick<Partial<QuoteSettings>, 'sharing_enabled' | 'validity_days'> = {},
): Promise<void> {
  const current = (await getSettings()).quote_defaults
  await updateSettings({ ...more, quote_defaults: { ...current, ...d } })
}

// ── sharing (65_quotes_share.sql) ────────────────────────────────────────────
// Versions are read with quotes.view; the link (its token opens the customer's page) with
// quotes.manage + quotes.view. Every write goes through one of the three functions, which check
// both permissions themselves.

export interface Sharing {
  /** the version the customer sees, or none yet */
  latest: QuoteVersionRow | null
  link: ShareLinkRow | null
  /** the "what changed" note of the next version, written from the changes; '' when there are none */
  autoNote: string
  /** a new version would hold something new (quotes.publish_due); the database refuses one that would not */
  due: boolean
  /** the approvals of that version (67_quotes_agreement.sql): an older version's no longer count */
  approvals: ApprovalRow[]
  /** why that version cannot be approved now, in the database's words (quotes.approve_blocker); null when it can */
  blocker: string | null
  /** what a contract made now would lack (quotes.contract_gaps): said before approving, stops nothing */
  gaps: { fees: string[]; signature: boolean }
}

export async function getSharing(quoteId: string): Promise<Sharing> {
  const [v, l, a, u, g, d, p] = await Promise.all([
    quotes()
      .from('quote_versions')
      .select('id, quote_id, version, change_note, published_at')
      .eq('quote_id', quoteId)
      .order('version', { ascending: false })
      .limit(1),
    quotes().from('share_links').select('*').eq('quote_id', quoteId).maybeSingle(),
    quotes().from('approvals').select('version, side, method, name, note, created_at').eq('quote_id', quoteId),
    quotes().rpc('approve_blocker', { p_quote: quoteId }),
    quotes().rpc('contract_gaps'),
    quotes().rpc('version_changes', { p_quote: quoteId }),
    quotes().rpc('publish_due', { p_quote: quoteId }),
  ])
  for (const res of [v, l, a, u, p]) if (res.error) throw new Error(res.error.message)
  const latest = (v.data?.[0] as QuoteVersionRow | undefined) ?? null
  return {
    latest,
    link: (l.data as ShareLinkRow | null) ?? null,
    approvals: ((a.data ?? []) as ApprovalRow[]).filter((r) => r.version === latest?.version),
    blocker: typeof u.data === 'string' ? u.data : null,
    due: p.data === true,
    // advice only, both: without them the tab still works
    autoNote: d.data ? whatChanged(d.data as VersionChanges) : '',
    gaps: (g.data as Sharing['gaps'] | null) ?? { fees: [], signature: false },
  }
}

/** No note: Lev Yam approves the version. A note: the customer approved it outside the link and
 *  Lev Yam records how. When both sides have, the database makes the quote 'approved' and builds
 *  its contract in the same call. Returns the quote as stored. */
export async function approveVersion(quoteId: string, version: number, note: string | null): Promise<QuoteRow> {
  const { data, error } = await quotes().rpc('approve_version', { p_quote: quoteId, p_version: version, p_note: note })
  if (error) throw new Error(error.message)
  return data as QuoteRow
}

/** The quote as it is stored now becomes the next version. `expect` is the version this screen
 *  shows (0 for none): if another one was published meanwhile, the database refuses. */
export async function publishVersion(quoteId: string, expect: number, note: string): Promise<QuoteVersionRow> {
  const { data, error } = await quotes().rpc('publish_version', { p_quote: quoteId, p_expect: expect, p_note: note })
  if (error) throw new Error(error.message)
  return data as QuoteVersionRow
}

export async function setShareLink(quoteId: string, action: LinkAction): Promise<ShareLinkRow> {
  const { data, error } = await quotes().rpc('set_share_link', { p_quote: quoteId, p_action: action })
  if (error) throw new Error(error.message)
  return data as ShareLinkRow
}

/** A new last day for the quote; an expired quote opens again. Returns the quote as stored. */
export async function extendValidity(quoteId: string, until: string): Promise<QuoteRow> {
  const { data, error } = await quotes().rpc('extend_validity', { p_quote: quoteId, p_until: until })
  if (error) throw new Error(error.message)
  return data as QuoteRow
}

// ── the conversation (66_quotes_comments.sql): read at quotes.view; every write is a function
//    that checks quotes.manage + quotes.view itself ──

export interface OwnerTalk {
  comments: CommentRow[]
  threads: ThreadRow[]
  /** the requests still waiting for a decision */
  requests: ChangeRequestRow[]
}

export async function getTalk(quoteId: string): Promise<OwnerTalk> {
  const [c, t, r] = await Promise.all([
    quotes().from('comments').select('id, quote_id, anchor, side, author_name, body, version, created_at').eq('quote_id', quoteId).order('id'),
    quotes().from('comment_threads').select('quote_id, anchor, resolved, handled_at').eq('quote_id', quoteId),
    quotes()
      .from('change_requests')
      .select('id, quote_id, field, value_a, value_b, created_at')
      .eq('quote_id', quoteId)
      .eq('status', 'pending')
      .order('id'),
  ])
  for (const res of [c, t, r]) if (res.error) throw new Error(res.error.message)
  return {
    comments: (c.data ?? []) as CommentRow[],
    threads: (t.data ?? []) as ThreadRow[],
    requests: (r.data ?? []) as ChangeRequestRow[],
  }
}

/** Lev Yam's answer in a thread; it also marks what the customer wrote there as seen. */
export async function postReply(quoteId: string, anchor: string, body: string): Promise<void> {
  const { error } = await quotes().rpc('post_reply', { p_quote: quoteId, p_anchor: anchor, p_body: body })
  if (error) throw new Error(error.message)
}

export async function setThreadResolved(quoteId: string, anchor: string, resolved: boolean): Promise<void> {
  const { error } = await quotes().rpc('set_thread_resolved', { p_quote: quoteId, p_anchor: anchor, p_resolved: resolved })
  if (error) throw new Error(error.message)
}

/** Accepting writes the detail into the quote in the same statement; returns the quote as stored. */
export async function decideRequest(id: number, accept: boolean): Promise<QuoteRow> {
  const { data, error } = await quotes().rpc('decide_request', { p_request: id, p_accept: accept })
  if (error) throw new Error(error.message)
  return data as QuoteRow
}

export async function getOwnerSignature(): Promise<string> {
  // Gated by the 'quotes.settings' permission — RLS returns zero rows without it.
  const { data, error } = await quotes().from('owner_secrets').select('owner_signature').maybeSingle()
  if (error) throw new Error(error.message)
  return (data as { owner_signature: string } | null)?.owner_signature ?? ''
}

export async function saveOwnerSignature(dataUrl: string): Promise<void> {
  const { data, error } = await quotes()
    .from('owner_secrets')
    .update({ owner_signature: dataUrl })
    .eq('id', true)
    .select('id')
  if (error) throw new Error(error.message)
  assertWritten(data)
}

// ── saved lists + lead sources (62_quotes_catalog.sql) ──────────────────────
// Read with quotes.view, written with quotes.settings. Nothing is deleted: removing an entry
// archives it, so a quote that names it keeps meaning something.

type ListTable = 'catalog_items' | 'lead_sources'

/** the rows in their order: the live ones, or with the archived ones too */
async function listRows<T>(table: ListTable, withArchived = false): Promise<T[]> {
  const all = quotes().from(table).select('*')
  const { data, error } = await (withArchived ? all : all.eq('active', true)).order('sort')
  if (error) throw new Error(error.message)
  return (data as T[]) ?? []
}

async function insertRow<T>(table: ListTable, row: Record<string, unknown>): Promise<T> {
  const { data, error } = await quotes().from(table).insert(row).select().single()
  if (error) throw new Error(error.message)
  return data as T
}

async function archiveRow(table: ListTable, id: string): Promise<void> {
  const { data, error } = await quotes().from(table).update({ active: false }).eq('id', id).select('id')
  if (error) throw new Error(error.message)
  assertWritten(data)
}

export const listCatalog = () => listRows<CatalogItem>('catalog_items')
export const addCatalogItem = (item: Pick<CatalogItem, 'vertical' | 'name' | 'description' | 'price' | 'sort'>) =>
  insertRow<CatalogItem>('catalog_items', item)
export const archiveCatalogItem = (id: string) => archiveRow('catalog_items', id)

export const listLeadSources = () => listRows<LeadSource>('lead_sources')
/** archived sources too: a quote keeps naming the source it was given */
export const listAllLeadSources = () => listRows<LeadSource>('lead_sources', true)
export const addLeadSource = (label: string, sort: number) => insertRow<LeadSource>('lead_sources', { label, sort })
export const archiveLeadSource = (id: string) => archiveRow('lead_sources', id)

async function door<T>(name: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await quotes().rpc(name, args)
  if (error) throw new Error(error.message)
  return data as T
}

// ── what the owner approves (69_quotes_amendments.sql): every answer is the quote's requests as they then stand ──

export const getAmendments = (quoteId: string) => door<Amendments>('quote_amendments', { p_quote: quoteId })
/** Asked by a manager it waits for the owner; asked by the owner it is done. */
export const requestAmendment = (
  q: Pick<QuoteRow, 'id' | 'updated_at'>,
  kind: AmendKind,
  reason: string,
  more: { customerOk?: string; guests?: string | null; lines?: LinePatch[] } = {},
) =>
  door<Amendments>('request_amendment', {
    p_quote: q.id,
    p_kind: kind,
    p_seen: q.updated_at,
    p_reason: reason,
    p_customer_ok: more.customerOk ?? '',
    p_guests: more.guests ?? null,
    p_lines: more.lines ?? null,
  })
export const decideAmendment = (id: string, approve: boolean, note = '') => door<Amendments>('decide_amendment', { p_id: id, p_approve: approve, p_note: note })
export const withdrawAmendment = (id: string) => door<Amendments>('withdraw_amendment', { p_id: id })

// ── the money (71_quotes_money.sql): every door checks the quotes and finance permissions itself, and
//    a write answers with the money as it then stands ──

export const getMoney = (quoteId: string) => door<QuoteMoney>('quote_money', { p_quote: quoteId })
export const recordPayment = (quoteId: string, kind: PaymentKind, amount: number, day: string, method: FinancePaymentMethod, reference: string) =>
  door<QuoteMoney>('record_payment', { p_quote: quoteId, p_kind: kind, p_amount: amount, p_day: day, p_method: method, p_reference: reference })
/** what was recorded by mistake, taken back and recorded again as given */
export const correctPayment = (id: string, amount: number, day: string, method: FinancePaymentMethod, reference: string) =>
  door<QuoteMoney>('correct_payment', { p_payment: id, p_amount: amount, p_day: day, p_method: method, p_reference: reference })
/** Lev Yam says everything is done, or opens the quote again */
export const setClosed = (quoteId: string, closed: boolean) => door<QuoteRow>('set_closed', { p_quote: quoteId, p_closed: closed })
export const voidPayment = (id: string) => door<QuoteMoney>('void_payment', { p_payment: id })
/** `id` is the form's own: a second send of the same form posts nothing */
export const addExpense = (quoteId: string, id: string, vertical: Vertical, what: string, amount: number, day: string, method: FinancePaymentMethod, supplier: string) =>
  door<QuoteMoney>('add_expense', { p_quote: quoteId, p_id: id, p_vertical: vertical, p_what: what, p_amount: amount, p_day: day, p_method: method, p_supplier: supplier })
export const voidExpense = (id: string) => door<QuoteMoney>('void_expense', { p_expense: id })
export const attachExpense = (quoteId: string, vertical: Vertical, entryId: string) =>
  door<QuoteMoney>('attach_expense', { p_quote: quoteId, p_vertical: vertical, p_entry: entryId })
/** the newest 60 expenses in finance that no quote holds and no other event claims */
export const listAttachable = (quoteId: string) => door<AttachableExpense[]>('attachable_expenses', { p_quote: quoteId })

// ---------------------------------------------------------------------
//  Signing (68_quotes_signing.sql, the quotes-docs policies of 50_storage.sql)
// ---------------------------------------------------------------------
/** The record of the contract's signing; null when it has none — not signed, signed before the
 *  record existed, or the user lacks quotes.contracts (RLS returns no row). */
export async function getSignature(contractId: string): Promise<SignatureRow | null> {
  const { data, error } = await quotes().from('contract_signatures').select('*').eq('contract_id', contractId).maybeSingle()
  if (error) throw new Error(error.message)
  return data as SignatureRow | null
}

const DOCS = 'quotes-docs'
/** what the bucket takes (50_storage.sql): a PDF, JPEG or PNG of up to 10 MB */
export const SIGNED_FILE_TYPES: Record<string, string> = { 'application/pdf': 'pdf', 'image/jpeg': 'jpg', 'image/png': 'png' }
const SIGNED_FILE_MAX = 10 * 1024 * 1024
export const signedFileOk = (file: File | null): file is File => !!file && file.type in SIGNED_FILE_TYPES && file.size <= SIGNED_FILE_MAX

/** The signed file (signedFileOk), uploaded as a new file under the quote's folder; its path. Never
 *  overwrites; the bucket refuses any other type or size itself. */
export async function uploadSignedFile(quoteId: string, file: File): Promise<string> {
  const path = `${quoteId}/signed-${Date.now()}.${SIGNED_FILE_TYPES[file.type]}`
  const { error } = await supabase.storage.from(DOCS).upload(path, file, { contentType: file.type, upsert: false })
  if (error) throw new Error(error.message)
  return path
}

/** Why the customer cannot sign this contract now (changes not published, an appendix that is not
 *  the agreed version), or null — also when it is signed or not yet agreed. */
export async function getSignBlocker(contractId: string): Promise<string | null> {
  const { data, error } = await quotes().rpc('contract_sign_blocker', { p_contract: contractId })
  if (error) throw new Error(error.message)
  return typeof data === 'string' ? data : null
}

/** Refreshing this contract from its quote would change it. */
export async function getContractStale(contractId: string): Promise<boolean> {
  const { data, error } = await quotes().rpc('contract_stale', { p_contract: contractId })
  if (error) throw new Error(error.message)
  return data === true
}

/** Lev Yam records the paper signature, with the file just uploaded; the contract as it now stands. */
export async function markSignedPaper(contract: ContractRow, path: string, name: string): Promise<ContractRow> {
  const { data, error } = await quotes().rpc('mark_signed_paper', {
    p_contract: contract.id,
    p_seen: contract.updated_at,
    p_path: path,
    p_name: name,
  })
  if (error) throw new Error(error.message)
  return data as ContractRow
}

/** Lev Yam's signature alone closes a contract the customer will not sign; the contract as it now stands. */
export async function signWithoutCustomer(contract: ContractRow): Promise<ContractRow> {
  const { data, error } = await quotes().rpc('sign_without_customer', { p_contract: contract.id, p_seen: contract.updated_at })
  if (error) throw new Error(error.message)
  return data as ContractRow
}

/** A short-lived address to open the signed file with (a minute); it is opened, never shown in an <img>. */
export async function signedFileUrl(path: string): Promise<string> {
  const { data, error } = await supabase.storage.from(DOCS).createSignedUrl(path, 60)
  if (error || !data) throw new Error(error?.message ?? 'no_url')
  return data.signedUrl
}
