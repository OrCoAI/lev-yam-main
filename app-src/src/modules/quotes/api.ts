// Data access for the quotes module. Every call goes through PostgREST with the
// user's JWT — RLS + the triggers in 30_quotes.sql enforce all invariants
// (stamps, immutability, event confirmation); this file just moves data.
import { quotes } from '../../lib/supabase'
import { newContent, readDefaults } from './content'
import type { QuoteDefaults } from './content'
import { showsVat } from './totals'
import { formatDate } from './format'
import type {
  CatalogItem,
  ChecklistItem,
  ContractRow,
  ContractStatus,
  LeadSource,
  QuoteRow,
  QuoteSettings,
  QuoteStatus,
} from './types'

export interface AllData {
  quotes: QuoteRow[]
  contracts: ContractRow[]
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

export async function loadAll(): Promise<AllData> {
  const [q, c] = await Promise.all([
    quotes()
      .from('quotes')
      .select('*')
      .order('issue_date', { ascending: false })
      .order('quote_number', { ascending: false }),
    quotes().from('contracts').select('*'),
  ])
  if (q.error) throw new Error(q.error.message)
  if (c.error) throw new Error(c.error.message)
  return { quotes: (q.data as QuoteRow[]) ?? [], contracts: (c.data as ContractRow[]) ?? [] }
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
export const setChecklist = (id: string, prep_checklist: ChecklistItem[]) =>
  updateQuote(id, { prep_checklist })

export async function deleteQuote(id: string): Promise<void> {
  // A signed contract blocks this at the DB level (legal record) — the trigger's
  // Hebrew message surfaces to the caller.
  const { data, error } = await quotes().from('quotes').delete().eq('id', id).select('id')
  if (error) throw new Error(error.message)
  assertWritten(data)
}

/** The contract fields that come straight from the quote (document-formatted).
 *  Used at generation AND by the contract page's "import from quote" action,
 *  so both paths always agree. Empty quote fields are skipped on re-import to
 *  never wipe values typed on the contract. */
export function contractDataFromQuote(quote: QuoteRow): Record<string, string> {
  const withVat = showsVat(quote.content) // the switch as the totals rule reads it; on by default
  const amount = quote.final_price ?? quote.subtotal
  const out: Record<string, string> = {
    customerName: quote.customer_name,
    phone: quote.phone,
    email: quote.email,
    eventDate: formatDate(quote.event_date),
    hours: quote.hours,
    eventType: quote.event_type,
    guests: quote.guests,
  }
  // as the quote states them: a vertical quote's total is to the agora, its deposit percent to the hundredth
  const exact = (n: number) => n.toLocaleString('en-US', { maximumFractionDigits: 2, minimumFractionDigits: Number.isInteger(n) ? 0 : 2 })
  if (amount != null && amount > 0)
    out.price = `${exact(amount)} ₪ ${withVat ? '(כולל מע״מ)' : '(לא כולל מע״מ)'}`
  if (quote.deposit_pct != null && quote.deposit_pct > 0)
    out.paymentTerms = `מקדמה ${Number(quote.deposit_pct)}% בהזמנה, היתרה ביום האירוע`
  for (const k of Object.keys(out)) if (!out[k]) delete out[k]
  return out
}

export async function generateContract(quoteId: string): Promise<ContractRow> {
  // Snapshot the template + quote data into contracts.content NOW — later edits
  // to the master defaults must never change an existing contract.
  const { DEFAULT_CLAUSES, DEFAULT_DETAILS_FIELDS, DEFAULT_CONTRACT_DATA } = await import('./contract-defaults')
  const quote = await getQuote(quoteId)
  let ownerSignature = ''
  try {
    ownerSignature = await getOwnerSignature() // needs quotes.settings; blank is fine
  } catch {
    /* signature stays blank — a line is printed instead */
  }
  const today = new Date()
  const content = {
    data: {
      ...DEFAULT_CONTRACT_DATA,
      signDate: `${String(today.getDate()).padStart(2, '0')}/${String(today.getMonth() + 1).padStart(2, '0')}/${today.getFullYear()}`,
      ...contractDataFromQuote(quote),
    },
    clauses: DEFAULT_CLAUSES,
    fields: DEFAULT_DETAILS_FIELDS,
    ownerSignature,
  }
  const { data, error } = await quotes()
    .from('contracts')
    .insert({ quote_id: quoteId, content })
    .select()
    .single()
  if (error) throw new Error(error.message)
  return data as ContractRow
}

export async function getContractByQuote(quoteId: string): Promise<ContractRow | null> {
  const { data, error } = await quotes().from('contracts').select('*').eq('quote_id', quoteId).maybeSingle()
  if (error) throw new Error(error.message)
  return data as ContractRow | null
}

export async function updateContract(id: string, patch: Partial<ContractRow>): Promise<void> {
  const { data, error } = await quotes().from('contracts').update(patch).eq('id', id).select('id')
  if (error) throw new Error(error.message)
  assertWritten(data)
}

export async function setContractStatus(id: string, status: ContractStatus): Promise<void> {
  // status → 'signed' auto-confirms the event via the DB trigger.
  const { data, error } = await quotes().from('contracts').update({ status }).eq('id', id).select('id')
  if (error) throw new Error(error.message)
  assertWritten(data)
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

export const saveDefaultChecklist = (items: string[]) => updateSettings({ default_prep_checklist: items })

/** Writes the defaults a new quote starts with. The other keys of quote_defaults (the deposit's
 *  due days, read by the money plan) are kept: the row is read, merged and written back. */
export async function saveQuoteDefaults(d: QuoteDefaults): Promise<void> {
  const current = (await getSettings()).quote_defaults
  await updateSettings({ quote_defaults: { ...current, ...d } })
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
