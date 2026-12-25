// The body of a vertical quote — quotes.quotes.content with layout 'verticals' — and the pure
// steps the editor takes on it. A quote built before the vertical editor keeps its flat body
// (types.ts QuoteContent) and is read-only; nothing here touches one.
// Quantities and prices are stored as numbers: the database refuses anything else on a
// vertical quote (quotes.strict_num, supabase/schema/62_quotes_catalog.sql).
import { joinHours, splitHours } from './link/format'
import { computeTotals, fromNumber, lineGross, toNumber, VAT_RATE } from './link/totals'
import type { LineDisc, Totals } from './link/totals'
import { VERTICALS } from './link/types'
import { isObject, isPlainNumber, readDisc as strictDisc, showsVat } from './totals'
import { STATUSES } from './types'
import type { CatalogItem, QuoteRow, QuoteStatus, Vertical } from './types'

export interface VLine {
  id: string
  vertical: Vertical
  name: string
  desc: string
  qty: number
  price: number
  /** the line's own discount; absent when it has none */
  disc?: LineDisc
  /** the saved-list item the line was picked from; a free line has none */
  catalog_id?: string
}

// a type, not an interface: it is written to QuoteRow.content, a plain record
export type VerticalContent = {
  layout: 'verticals'
  items: VLine[]
  vatRate: number
  /** 0 = no discount, and no discount line on the customer's page */
  discountPct: number
  depositPct: number
  tweaks: { showVat: boolean }
  terms: string
  cancellation: string
}

/** quotes.settings.quote_defaults, as far as a new quote reads it */
export interface QuoteDefaults {
  depositPct: number
  vatRate: number
  terms: string
  cancellation: string
}

const text = (v: unknown): string => (typeof v === 'string' ? v : '')
const clamp = (n: number, lo: number, hi: number) => Math.min(hi, Math.max(lo, n))
/** a percent as the totals rule stores it: 0–100, two decimals */
export const pct = (n: number): number => Math.round(clamp(n, 0, 100) * 100) / 100
/** a VAT rate as a percent for a label: 0.18 → 18 */
export const vatPercent = (rate: number): number => Math.round(rate * 1000) / 10

export const MAX_LINES = 200
// a line's texts, as long as a saved-list item's (catalog_items, 62_quotes_catalog.sql)
export const NAME_MAX = 120
export const DESC_MAX = 500
export const TEXT_MAX = 4000
/** the totals rule's deposit when a body names none (quotes.compute_totals) */
const DEPOSIT_PCT = 30

/** A stored number between `lo` and `hi` with at most `places` decimals; `dflt` when the key is
 *  absent; null when it is anything else. */
function stored(v: unknown, dflt: number, lo: number, hi: number, places = 2): number | null {
  if (v === undefined) return dflt
  const n = isPlainNumber(v) ? Number(v) : Number.NaN
  const f = 10 ** places
  return n >= lo && n <= hi && Math.round(n * f) / f === n ? n : null
}

export function readDefaults(raw: unknown): QuoteDefaults {
  const r = isObject(raw) ? raw : {}
  return {
    depositPct: stored(r.depositPct, DEPOSIT_PCT, 0, 100) ?? DEPOSIT_PCT,
    vatRate: stored(r.vatRate, VAT_RATE, 0, 1, 3) ?? VAT_RATE,
    terms: text(r.terms).slice(0, TEXT_MAX),
    cancellation: text(r.cancellation).slice(0, TEXT_MAX),
  }
}

export function newContent(d: QuoteDefaults): VerticalContent {
  return {
    layout: 'verticals',
    items: [],
    vatRate: d.vatRate,
    discountPct: 0,
    depositPct: d.depositPct,
    tweaks: { showVat: true },
    terms: d.terms,
    cancellation: d.cancellation,
  }
}

/** A line's own discount as stored; null when it is not one, or takes more than the line. */
function readDisc(v: unknown, line: { qty: number; price: number }): LineDisc | undefined | null {
  try {
    const d = strictDisc(v, fromNumber(lineGross(line)))
    return d ? { kind: d.kind, value: toNumber(d.value) } : undefined
  } catch {
    return null
  }
}

const isVerticalKey = (v: unknown): v is Vertical => (VERTICALS as readonly unknown[]).includes(v)

/** A stored vertical body as the editor holds it, or null when the editor could not show it as it
 *  is: a line outside the three verticals, a quantity or a price that is not a number of zero or
 *  more, a rate out of range, a number finer than its column stores (the database would round it,
 *  the screen would not). Such a body is never opened for editing — saving it back would rewrite
 *  what was not read. A rate the body does not name is the totals rule's own default. */
function readVertical(c: Record<string, unknown>): VerticalContent | null {
  const items: VLine[] = []
  for (const it of Array.isArray(c.items) ? c.items : []) {
    if (!isObject(it) || !isVerticalKey(it.vertical) || typeof it.id !== 'string') return null
    const qty = stored(it.qty, Number.NaN, 0, Infinity)
    const price = stored(it.price, Number.NaN, 0, Infinity)
    if (qty === null || price === null || Number.isNaN(qty + price)) return null
    const disc = readDisc(it.disc, { qty, price })
    if (disc === null) return null
    items.push({
      id: it.id,
      vertical: it.vertical,
      name: text(it.name),
      desc: text(it.desc),
      qty,
      price,
      ...(disc ? { disc } : {}),
      ...(typeof it.catalog_id === 'string' ? { catalog_id: it.catalog_id } : {}),
    })
  }
  const vatRate = stored(c.vatRate, VAT_RATE, 0, 1, 3)
  const discountPct = stored(c.discountPct, 0, 0, 100)
  const depositPct = stored(c.depositPct, DEPOSIT_PCT, 0, 100)
  if (vatRate === null || discountPct === null || depositPct === null) return null
  // the VAT switch is true, false or absent (the database refuses anything else)
  const vatSwitch = isObject(c.tweaks) ? c.tweaks.showVat : undefined
  if (vatSwitch !== undefined && typeof vatSwitch !== 'boolean') return null
  return {
    layout: 'verticals',
    items,
    vatRate,
    discountPct,
    depositPct,
    tweaks: { showVat: showsVat(c) },
    terms: text(c.terms),
    cancellation: text(c.cancellation),
  }
}

/** How the quote screen opens a stored body. */
export type Body =
  | { kind: 'vertical'; content: VerticalContent }
  /** built before the vertical editor: shown on its own sheet, read-only */
  | { kind: 'flat' }
  /** a vertical body the editor cannot show as it is (readVertical) */
  | { kind: 'unreadable' }

/** Built in the vertical editor (quotes.is_vertical, 71_quotes_money.sql). */
export const isVertical = (content: unknown): content is Record<string, unknown> => isObject(content) && content.layout === 'verticals'

export interface StatusFacts {
  signed: boolean
  published: boolean
  /** both sides approved the latest version */
  agreed: boolean
}

/** The statuses set by hand on a quote. A vertical quote is 'paid' when its
 *  payments are recorded and until one is taken back, never by hand; an old one, and a signed one that
 *  comes to 0 (no payment to record or take back), keep the manual step. A signed quote is not put
 *  back to waiting, nor a published one to a draft (quotes.status_fits, 63_quotes_spine.sql). A
 *  published quote is agreed only by both approvals, and an agreed one waits no more (67_quotes_agreement.sql);
 *  what makes a published quote expire is its validity date. */
export function statusesFor(q: Pick<QuoteRow, 'content' | 'status' | 'final_price' | 'closed_at' | 'paid_before'>, { signed, published, agreed }: StatusFacts): QuoteStatus[] {
  if (q.closed_at) return [q.status]
  // an old quote updated after it was paid has payments from then on (69_quotes_amendments.sql)
  const byHand = (!isVertical(q.content) && q.paid_before === null) || (q.final_price === 0 && signed)
  if (q.status === 'paid' && !byHand) return ['paid']
  const totalsOnly = !isVertical(q.content) && !hasLines(q.content) && q.final_price !== null
  const updated = q.paid_before !== null
  const refused: Record<QuoteStatus, boolean> = {
    draft: signed || published || totalsOnly || updated,
    sent: signed || agreed || updated,
    expired: signed || published || updated,
    approved: published && !agreed && !signed,
    paid: !byHand,
    declined: false,
  }
  return STATUSES.filter((s) => s === q.status || !refused[s])
}

export const hasLines = (content: unknown): boolean => isObject(content) && Array.isArray(content.items) && content.items.length > 0

export function openBody(content: unknown, d: QuoteDefaults, status: QuoteStatus = 'draft'): Body {
  if (isVertical(content)) {
    const read = readVertical(content)
    return read ? { kind: 'vertical', content: read } : { kind: 'unreadable' }
  }
  // nothing was ever built in it — a draft with no lines at all: it starts as a vertical quote. Past
  // a draft it is an old quote that kept only its totals (as quotes.next_step reads it).
  const blank = status === 'draft' && !hasLines(content)
  return blank ? { kind: 'vertical', content: newContent(d) } : { kind: 'flat' }
}

export const linesOf = (c: VerticalContent, v: Vertical): VLine[] => c.items.filter((l) => l.vertical === v)

/** The totals the screen shows while the owner works: the customer page's own rule, which the
 *  database's follows to the agora (totals.test.ts holds the two to the same vectors). */
export const totalsOf = (c: VerticalContent): Totals =>
  computeTotals({
    verticals: VERTICALS.map((key) => ({ key, lines: linesOf(c, key) })),
    discountPct: c.discountPct,
    vatRate: c.tweaks.showVat ? c.vatRate : 0,
    depositPct: c.depositPct,
  })

/** What the owner typed in a number field: digits with an optional decimal part. Spaces and ₪ are
 *  dropped, and so is a comma that separates thousands (1,250.50); any other comma is not read —
 *  "12,50" may have meant twelve and a half. Null when it is not a number, negative, or finer than
 *  `places` decimals. */
export function parseAmount(raw: string, places: number): number | null {
  const typed = raw.replace(/[\s₪]/g, '')
  const s = /^\d{1,3}(,\d{3})+(\.\d+)?$/.test(typed) ? typed.replace(/,/g, '') : typed
  if (!new RegExp(`^\\d{1,9}(\\.\\d{1,${places}})?$`).test(s)) return null
  return Number(s)
}

/** A percent as typed: 0–100 with at most two decimals; null when it is anything else. */
export function parsePct(raw: string): number | null {
  const n = parseAmount(raw, 2)
  return n !== null && n <= 100 ? n : null
}

export interface LineDraft {
  name: string
  desc: string
  qty: number
  price: number
  disc?: LineDisc
}

/** The three numbers of a line as typed. */
export interface LineNumbers {
  qty: string
  price: string
  disc: string
  discKind: LineDisc['kind']
}
export type BadNumbers = Record<'qty' | 'price' | 'disc', boolean>

/** A discount as typed; none is 0, and null is what cannot be read. */
export const parseDisc = (f: Pick<LineNumbers, 'disc' | 'discKind'>): number | null =>
  f.disc.trim() === '' ? 0 : f.discKind === 'pct' ? parsePct(f.disc) : parseAmount(f.disc, 2)

/** A line as its form holds it — the line to store, or which of its numbers cannot be read. */
export function lineDraft(f: LineNumbers & { name: string; desc: string }): LineDraft | { bad: BadNumbers } {
  const qty = parseAmount(f.qty, 2)
  const price = parseAmount(f.price, 2)
  const off = parseDisc(f)
  const tooMuch = off !== null && f.discKind === 'amount' && qty !== null && price !== null && off > lineGross({ qty, price })
  if (qty === null || price === null || off === null || tooMuch) return { bad: { qty: qty === null, price: price === null, disc: off === null || tooMuch } }
  return { name: f.name.trim(), desc: f.desc.trim(), qty, price, ...(off > 0 ? { disc: { kind: f.discKind, value: off } } : {}) }
}

export const newLineId = (): string => crypto.randomUUID()

export function addLine(
  c: VerticalContent,
  vertical: Vertical,
  draft: LineDraft,
  catalogId?: string,
  id = newLineId(),
): VerticalContent {
  if (c.items.length >= MAX_LINES) return c
  const line: VLine = { id, vertical, ...draft, ...(catalogId ? { catalog_id: catalogId } : {}) }
  // after the last line of its vertical, so the stored order reads as the cards do
  const last = c.items.map((l) => l.vertical).lastIndexOf(vertical)
  const items = last < 0 ? [...c.items, line] : [...c.items.slice(0, last + 1), line, ...c.items.slice(last + 1)]
  return { ...c, items }
}

export const updateLine = (c: VerticalContent, id: string, draft: LineDraft): VerticalContent => ({
  ...c,
  items: c.items.map((l) => {
    if (l.id !== id) return l
    // the form holds the whole of the discount: without one, the line has none
    const { disc: _was, ...rest } = l
    return { ...rest, ...draft }
  }),
})

export const removeLine = (c: VerticalContent, id: string): VerticalContent => ({
  ...c,
  items: c.items.filter((l) => l.id !== id),
})

export const setDiscount = (c: VerticalContent, n: number): VerticalContent => ({ ...c, discountPct: pct(n) })
/** the least a deposit can be typed as: none at all is a waiver, which the owner approves (73_quotes_lockdown.sql) */
export const DEPOSIT_MIN = 1
export const setDeposit = (c: VerticalContent, n: number): VerticalContent => ({ ...c, depositPct: pct(n) })
export const setVat = (c: VerticalContent, on: boolean): VerticalContent => ({ ...c, tweaks: { showVat: on } })

/** A saved item priced per person starts with the number of participants; anything else with 1.
 *  Read from the item's wording — a starting quantity only, the owner changes it on the line. */
// no lookbehind: an older Safari cannot parse one, and the whole module would fail to load
const PER_PERSON = /(?:^|\P{L})(?:לאדם|למשתתף|לאיש|للشخص|لكل شخص|للفرد)(?!\p{L})/u
export function draftFromCatalog(item: Pick<CatalogItem, 'name' | 'description' | 'price'>, guests: string): LineDraft {
  const n = Number.parseInt(guests, 10)
  const perPerson = PER_PERSON.test(`${item.name} ${item.description}`)
  return { name: item.name, desc: item.description, qty: perPerson && n > 0 ? n : 1, price: item.price ?? 0 }
}

export { joinHours, splitHours } from './link/format'

/** a number of participants as typed: whole, 1 to 9999 */
export const guestsOk = (typed: string): boolean => /^[1-9]\d{0,3}$/.test(typed.trim())

/** The event details the quote screen shows and edits, in their order. */
export const FACT_KEYS = ['customer', 'contact', 'phone', 'email', 'type', 'date', 'hours', 'guests', 'lead'] as const
export type FactKey = (typeof FACT_KEYS)[number]
export type FactError = 'hoursSame' | 'hoursBoth' | 'guestsNumber' | 'customerEmpty'

/** the column each detail is kept in */
/** the column each event detail is kept in */
export const FACT_COL = {
  customer: 'customer_name',
  contact: 'contact_person',
  phone: 'phone',
  email: 'email',
  type: 'event_type',
  date: 'event_date',
  hours: 'hours',
  guests: 'guests',
  lead: 'lead_source_id',
} as const satisfies Record<FactKey, keyof QuoteRow>

/** What one event detail holds now, as its form starts: `b` is the end hour, for `hours` only. */
export function factDraft(k: FactKey, row: QuoteRow): { a: string; b: string } {
  if (k === 'hours') {
    const h = splitHours(row.hours)
    return { a: h.from, b: h.to }
  }
  return { a: row[FACT_COL[k]] ?? '', b: '' }
}

/** What saving one event detail writes to the quote's row, or why it cannot be saved. */
export function factPatch(k: FactKey, a: string, b = ''): Partial<QuoteRow> | FactError {
  const v = a.trim()
  if (k === 'hours') {
    if (!v !== !b) return 'hoursBoth'
    // an end before the start is an event that runs past midnight; only the same hour is a mistake
    if (v && b === v) return 'hoursSame'
    return { hours: joinHours(v, b) }
  }
  if (k === 'customer' && !v) return 'customerEmpty'
  // a whole number, so a line priced per person can start from it; empty = not known yet
  if (k === 'guests' && v && !guestsOk(v)) return 'guestsNumber'
  // the two columns that are not text hold null when empty
  return { [FACT_COL[k]]: k === 'date' || k === 'lead' ? v || null : v }
}
