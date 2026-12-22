// The function's answer, read strictly before anything reaches the page: a field of the wrong
// type or past its size, a line outside the three verticals, a total that is not a number —
// any of them, and the answer is not a quote. The page then says it could not open the quote;
// it never shows a part of one. React writes every string as text, so nothing here is markup.
import { dmy, splitHours } from './format'
import type { Loaded } from './load'
import { blankState, FACT_INPUT } from './store'
import type { Totals } from './totals'
import { VERTICAL_NAMES, VERTICALS, type ChangeRequest, type FactKey, type Message, type Quote, type QuoteLine, type QuoteVertical, type VerticalKey } from './types'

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


/** The conversation as the page keeps it: threads under the id of their line or clause, or 'general'. */
export interface Talk {
  threads: Record<string, Message[]>
  requests: Partial<Record<FactKey, ChangeRequest>>
  changed: boolean
  canRequest: boolean
}

/** 'general', 'line:<id>' or 'clause:<id>' → the id the page's threads go by */
const threadId = (anchor: string): string => {
  if (anchor === 'general') return anchor
  const m = /^(?:line|clause):(\S{1,100})$/.exec(anchor)
  return need(m !== null, m?.[1] ?? '')
}

function readTalkOrThrow(raw: unknown): Talk {
  const t = obj(raw)
  const threads: Record<string, Message[]> = Object.create(null)
  let count = 0
  for (const rawThread of need(Array.isArray(t.threads), t.threads as unknown[])) {
    const th = obj(rawThread)
    const id = threadId(text(th.anchor, 110))
    need(!(id in threads), null)
    const msgs = need(Array.isArray(th.msgs) && th.msgs.length > 0, th.msgs as unknown[])
    count += msgs.length
    need(count <= 500, null)
    threads[id] = msgs.map((rawMsg) => {
      const m = obj(rawMsg)
      const who = need(m.who === 'you' || m.who === 'us', m.who as Message['who'])
      const seq = need(typeof m.seq === 'number' && Number.isInteger(m.seq) && m.seq >= 1, m.seq as number)
      const name = who === 'you' ? text(m.name, 80) : need(m.name === null, undefined)
      return { seq, who, name, text: text(m.text, 2000), isNew: need(typeof m.isNew === 'boolean', m.isNew as boolean) }
    })
  }
  const requests: Partial<Record<FactKey, ChangeRequest>> = {}
  for (const rawReq of need(Array.isArray(t.requests) && t.requests.length <= Object.keys(FACT_INPUT).length, t.requests as unknown[])) {
    const r = obj(rawReq)
    const field = need(Object.prototype.hasOwnProperty.call(FACT_INPUT, r.field as string) && !(r.field as string in requests), r.field as FactKey)
    requests[field] = { a: text(r.a, 80), b: text(r.b, 5) }
  }
  return {
    threads,
    requests,
    changed: need(typeof t.changed === 'boolean', t.changed as boolean),
    canRequest: need(typeof t.canRequest === 'boolean', t.canRequest as boolean),
  }
}

/** The conversation in an answer, read as strictly as the quote; null if any part of it is off. */
export function readTalk(raw: unknown): Talk | null {
  try {
    return readTalkOrThrow(raw)
  } catch (e) {
    if (e === BAD) return null
    throw e
  }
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
    const talk = readTalkOrThrow(r.talk)
    return { state: { ...blankState(quote, view), ...talk }, isDemo: false, totals: tot.totals }
  } catch (e) {
    if (e === BAD) return null
    throw e
  }
}
