// The function's answer, read strictly before anything reaches the page: a field of the wrong
// type or past its size, a line outside the three verticals, a total that is not a number —
// any of them, and the answer is not a quote. The page then says it could not open the quote;
// it never shows a part of one. React writes every string as text, so nothing here is markup.
import { dmy, splitHours } from './format'
import type { Loaded } from './load'
import { blankState, FACT_INPUT } from './store'
import type { Totals } from './totals'
import { VERTICAL_NAMES, VERTICALS, type Agreement, type ChangeRequest, type FactKey, type KeyFact, type Message, type Quote, type QuoteLine, type QuoteVertical, type VerticalKey } from './types'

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
const bool = (v: unknown): boolean => need(typeof v === 'boolean', v as boolean)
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


/** The conversation as the page keeps it: threads under their anchor. */
export interface Talk {
  threads: Record<string, Message[]>
  requests: Partial<Record<FactKey, ChangeRequest>>
  changed: boolean
  canRequest: boolean
}

/** a thread's anchor, as the database writes it: 'general', 'line:<id>' or 'clause:<id>' */
const anchorOf = (v: unknown): string => {
  const a = text(v, 110)
  return need(a === 'general' || /^(?:line|clause):\S{1,100}$/.test(a), a)
}

function readTalkOrThrow(raw: unknown): Talk {
  const t = obj(raw)
  const threads: Record<string, Message[]> = Object.create(null)
  let count = 0
  for (const rawThread of need(Array.isArray(t.threads), t.threads as unknown[])) {
    const th = obj(rawThread)
    const id = anchorOf(th.anchor)
    need(!(id in threads), null)
    const msgs = need(Array.isArray(th.msgs) && th.msgs.length > 0, th.msgs as unknown[])
    count += msgs.length
    need(count <= 500, null)
    threads[id] = msgs.map((rawMsg) => {
      const m = obj(rawMsg)
      const who = need(m.who === 'you' || m.who === 'us', m.who as Message['who'])
      const seq = need(typeof m.seq === 'number' && Number.isInteger(m.seq) && m.seq >= 1, m.seq as number)
      const name = who === 'you' ? text(m.name, 80) : need(m.name === null, undefined)
      return { seq, who, name, text: text(m.text, 2000), isNew: bool(m.isNew) }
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
    changed: bool(t.changed),
    canRequest: bool(t.canRequest),
  }
}

function readAgreementOrThrow(raw: unknown): Agreement {
  const a = obj(raw)
  return { us: bool(a.us), you: bool(a.you), canApprove: bool(a.canApprove) }
}

/** The contract the link shows once both sides agreed: its clauses and its key facts. */
export interface ContractPart {
  clauses: Quote['clauses']
  keyFacts: KeyFact[]
}

function readContractOrThrow(raw: unknown): ContractPart | null {
  if (raw === null) return null
  const c = obj(raw)
  const ids = new Set<string>()
  const clauses = need(Array.isArray(c.clauses) && c.clauses.length >= 1 && c.clauses.length <= 60, c.clauses as unknown[]).map((rawClause) => {
    const k = obj(rawClause)
    const id = text(k.id, 40)
    need(/^[a-z0-9_-]+$/.test(id) && !ids.has(id), null)
    ids.add(id)
    return { id, t: text(k.title, 200), p: text(k.text, 8000) }
  })
  const keyFacts = need(Array.isArray(c.facts) && c.facts.length <= 40, c.facts as unknown[]).map((rawFact) => {
    const f = obj(rawFact)
    return { label: text(f.label, 120), value: text(f.value, 300), note: text(f.note, 300) }
  })
  return { clauses, keyFacts }
}

/** The quote with the contract's clauses and key facts, or with none before there is a contract. */
export const withContract = (quote: Quote, c: ContractPart | null): Quote => ({ ...quote, clauses: c?.clauses ?? [], keyFacts: c?.keyFacts ?? [] })

/** What a write answers beside the conversation: the agreement and the contract, when it sends them. */
export interface More {
  talk: Talk
  agreement?: Agreement
  /** null: no contract on the link (yet); absent: the answer did not say */
  contract?: ContractPart | null
}

/** A write's answer, read as strictly as the quote; null if any part of it is off. */
export function readMore(raw: unknown): More | null {
  try {
    const r = obj(raw)
    return {
      talk: readTalkOrThrow(r.talk),
      ...('agreement' in r ? { agreement: readAgreementOrThrow(r.agreement) } : null),
      ...('contract' in r ? { contract: readContractOrThrow(r.contract) } : null),
    }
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
    need(r.state === 'open' || r.state === 'expired', null)
    // once both sides agreed the link carries the contract, and the page opens on it
    const contract = readContractOrThrow(r.contract)
    const view = contract ? 'contract' : r.state === 'open' ? 'quote' : 'expired'
    const version = need(typeof r.version === 'number' && Number.isInteger(r.version) && r.version >= 1, r.version as number)
    const d = obj(r.doc)
    const verticals = readLines(d.lines)
    const tot = readTotals(d.totals, verticals)
    const showVat = bool(d.showVat)
    const hoursRaw = text(d.hours, 100)
    const h = splitHours(hoursRaw)
    const note = text(r.note, 300)
    const quote: Quote = withContract({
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
      keyFacts: [],
    }, contract)
    const talk = readTalkOrThrow(r.talk)
    return { state: { ...blankState(quote, view), ...talk, agreement: readAgreementOrThrow(r.agreement) }, isDemo: false, totals: tot.totals }
  } catch (e) {
    if (e === BAD) return null
    throw e
  }
}
