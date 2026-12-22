// The function's answer, read strictly before anything reaches the page: a field of the wrong
// type or past its size, a line outside the three verticals, a total that is not a number —
// any of them, and the answer is not a quote. The page then says it could not open the quote;
// it never shows a part of one. React writes every string as text, so nothing here is markup.
import { dmy, splitHours } from './format'
import type { Loaded } from './load'
import { blankState } from './store'
import type { Totals } from './totals'
import { VERTICAL_NAMES, VERTICALS, type Quote, type QuoteLine, type QuoteVertical, type VerticalKey } from './types'

type Obj = Record<string, unknown>
const isObj = (v: unknown): v is Obj => typeof v === 'object' && v !== null && !Array.isArray(v)

/** thrown by the readers below at the first value that is not what it should be */
const BAD = Symbol('bad answer')
function need<T>(ok: boolean, v: T): T {
  if (!ok) throw BAD
  return v
}

const obj = (v: unknown): Obj => need(isObj(v), v as Obj)
/** a string of at most `max` characters, counted as the database counts them (code points, not UTF-16 units) */
const text = (v: unknown, max: number): string =>
  need(typeof v === 'string' && (v.length <= max || [...v].length <= max), v as string)
const amount = (v: unknown): number => need(typeof v === 'number' && Number.isFinite(v) && v >= 0, v as number)
/** yyyy-mm-dd as dd.mm.yyyy; '' for a date the quote does not have (null) */
const optDate = (v: unknown): string => (v === null ? '' : dmy(need(typeof v === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(v), v as string)))

function readLines(v: unknown): QuoteVertical[] {
  const list = need(Array.isArray(v) && v.length <= 500, v as unknown[])
  const by: Record<VerticalKey, QuoteLine[]> = { venue: [], food: [], content: [] }
  const ids = new Set<string>()
  for (const raw of list) {
    const l = obj(raw)
    const id = text(l.id, 100)
    need(id !== '' && !ids.has(id), null)
    ids.add(id)
    const vertical = need((VERTICALS as readonly unknown[]).includes(l.vertical), l.vertical as VerticalKey)
    by[vertical].push({ id, name: text(l.name, 200), desc: text(l.desc, 1000), qty: amount(l.qty), price: amount(l.price) })
  }
  return VERTICALS.filter((k) => by[k].length > 0).map((key) => ({ key, ...VERTICAL_NAMES[key], lines: by[key] }))
}

function readTotals(raw: unknown, verticals: QuoteVertical[]) {
  const v = obj(raw)
  need(v.layout === 'verticals', null)
  const sums = obj(v.byVertical)
  const byVertical: Record<string, number> = Object.create(null)
  for (const vert of verticals) byVertical[vert.key] = amount(sums[vert.key])
  const totals: Totals = {
    byVertical,
    subtotal: amount(v.subtotal),
    discount: amount(v.discount),
    net: amount(v.net),
    vat: amount(v.vat),
    total: amount(v.total),
    deposit: amount(v.deposit),
    balance: amount(v.balance),
  }
  return { totals, vatRate: amount(v.vatRate), discountPct: amount(v.discountPct), depositPct: amount(v.depositPct) }
}

export function readLink(raw: unknown): Loaded | null {
  try {
    const r = obj(raw)
    const view = need(r.state === 'open' || r.state === 'expired', r.state === 'open' ? 'quote' : 'expired')
    const version = need(typeof r.version === 'number' && Number.isInteger(r.version) && r.version >= 1, r.version as number)
    const d = obj(r.doc)
    const verticals = readLines(d.lines)
    const tot = readTotals(d.totals, verticals)
    const showVat = need(typeof d.showVat === 'boolean', d.showVat as boolean)
    const hoursRaw = text(d.hours, 100)
    const h = splitHours(hoursRaw)
    const note = text(r.note, 300)
    const quote: Quote = {
      number: need(typeof d.number === 'string' && d.number !== '', text(d.number, 40)),
      version,
      issued: optDate(d.issued),
      updated: need(r.published !== null, optDate(r.published)),
      validUntil: optDate(r.validUntil),
      customer: text(d.customer, 300),
      contact: text(d.contact, 300),
      type: text(d.type, 300),
      date: d.date === null ? '' : need(typeof d.date === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(d.date), d.date as string),
      // hours that are not two times are shown as written, in the first field
      hoursFrom: h.from || hoursRaw.trim(),
      hoursTo: h.to,
      guests: text(d.guests, 100),
      changeNote: note || undefined,
      vat: showVat ? tot.vatRate : 0,
      discountPct: tot.discountPct,
      depositPct: tot.depositPct,
      // set when the contract is signed (the events spine); unknown until then
      depositDue: '',
      verticals,
      terms: text(d.terms, 4000),
      cancel: text(d.cancel, 4000),
      clauses: [],
    }
    return { state: blankState(quote, view), isDemo: false, totals: tot.totals }
  } catch (e) {
    if (e === BAD) return null
    throw e
  }
}
