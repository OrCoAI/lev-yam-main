// The function's answer, read strictly before anything reaches the page: a field of the wrong
// type or past its size, a line outside the three verticals, a total that is not a number —
// any of them, and the answer is not a quote. The page then says it could not open the quote;
// it never shows a part of one. React writes every string as text, so nothing here is markup.
import { dmy, splitHours } from './format'
import type { Loaded } from './load'
import { blankState, FACT_INPUT, INK_MAX, INK_MIN, STROKES_MAX } from './store'
import { lineGross, type LineDisc, type Totals } from './totals'
import { VERTICAL_NAMES, VERTICALS, type Agreement, type ChangeRequest, type FactKey, type KeyFact, type Message, type Payment, type Quote, type QuoteLine, type QuoteVertical, type SignedInfo, type Stroke, type VerticalKey } from './types'
import { signedView } from './view'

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

/** a day the function already wrote as dd.mm.yyyy */
const shownDate = (v: unknown): string => need(typeof v === 'string' && /^\d{2}\.\d{2}\.\d{4}$/.test(v), v as string)

/** A line's own discount, never more than the line; a line without one does not name it. */
function readDisc(v: unknown, gross: number): LineDisc | null {
  if (v === undefined) return null
  const d = obj(v)
  const kind = need(d.kind === 'pct' || d.kind === 'amount', d.kind as LineDisc['kind'])
  const value = amount(d.value)
  return need(value <= (kind === 'pct' ? 100 : gross), { kind, value })
}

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
    const n = { qty: amount(l.qty), price: amount(l.price) }
    const disc = readDisc(l.disc, lineGross(n))
    by[vertical].push({ id, name: text(l.name, 200), desc: text(l.desc, 1000), ...n, ...(disc && { disc }) })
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

/** The contract the link shows once both sides agreed: its clauses and its key facts, its hash, and
 *  its signing once signed. */
export interface ContractPart {
  parties: Quote['parties']
  clauses: Quote['clauses']
  keyFacts: KeyFact[]
  declaration: string
  hash: string
  signed: SignedInfo | null
}

/** A picture of a signature as the settings store it; anything else is not shown. */
export const PNG_DATA_URL = /^data:image\/png;base64,[A-Za-z0-9+/]+={0,2}$/
/** Lev Yam's signature as a signed contract may carry it (68_quotes_signing.sql, quotes.owner_signature_ok). */
export const isSignaturePng = (v: unknown): v is string => typeof v === 'string' && v.length <= 400_000 && PNG_DATA_URL.test(v)

/** A drawn signature, within the database's own limits (68_quotes_signing.sql, quotes.sig_strokes). */
function readStrokes(v: unknown): Stroke[] {
  let n = 0
  const strokes = need(Array.isArray(v) && v.length >= 1 && v.length <= STROKES_MAX, v as unknown[]).map((raw) => {
    const s = obj(raw)
    const aspect = need(typeof s.aspect === 'number' && s.aspect >= 0.2 && s.aspect <= 10, s.aspect as number)
    const pts = need(Array.isArray(s.pts) && s.pts.length >= 2 && s.pts.length % 2 === 0, s.pts as unknown[])
    n += pts.length
    need(n <= INK_MAX, null)
    return { aspect, pts: pts.map((p) => need(typeof p === 'number' && p >= 0 && p <= 1, p as number)) }
  })
  return need(n >= INK_MIN, strokes)
}

function readSigned(raw: unknown): SignedInfo | null {
  if (raw === null) return null
  const s = obj(raw)
  const method = need(s.method === 'link' || s.method === 'paper' || s.method === 'owner', s.method as SignedInfo['method'])
  return {
    name: text(s.name, 80),
    d: shownDate(s.d),
    t: need(typeof s.t === 'string' && /^(?:\d{2}:\d{2})?$/.test(s.t), s.t as string),
    method,
    strokes: s.strokes === null ? null : readStrokes(s.strokes),
    us: s.us === null ? null : need(isSignaturePng(s.us), s.us as string),
  }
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
  const hash = need(typeof c.hash === 'string' && /^[0-9a-f]{64}$/.test(c.hash), c.hash as string)
  // the limits of 64's template (company 200, signer 120, declaration 2,000) and of a customer's name
  const parties = { company: text(c.company, 200), customer: text(c.customer, 300), signer: text(c.signer, 120) }
  return { parties, clauses, keyFacts, declaration: text(c.declaration, 2000), hash, signed: readSigned(c.signed) }
}

/** The page's state with the contract the link sent — its terms and their hash on the quote, its
 *  signing beside it — or with none before there is a contract. */
const NO_PARTIES = { company: '', customer: '', signer: '' }

export const withContract = <S extends { quote: Quote; signed: SignedInfo | null }>(s: S, c: ContractPart | null): S => ({
  ...s,
  quote: {
    ...s.quote,
    parties: c?.parties ?? NO_PARTIES,
    clauses: c?.clauses ?? [],
    keyFacts: c?.keyFacts ?? [],
    declaration: c?.declaration ?? '',
    contractHash: c?.hash ?? '',
  },
  signed: c?.signed ?? null,
})

function readUpdate(raw: unknown): Payment['update'] {
  if (raw === undefined || raw === null) return null
  const u = obj(raw)
  return { d: shownDate(u.d), guests: text(u.guests, 100) }
}

function readPaymentOrThrow(raw: unknown): Payment | null {
  if (raw === null) return null
  const p = obj(raw)
  return {
    deposit: amount(p.deposit),
    depositDue: optDate(p.depositDue),
    got: amount(p.got),
    left: amount(p.left),
    // a database that does not send them yet has no updates
    total: p.total === undefined ? null : amount(p.total),
    update: readUpdate(p.update),
    extra: p.extra !== undefined && bool(p.extra),
  }
}

/** The contract and the payment, which go together: a payment exactly once the contract is signed. */
export interface Deal {
  contract: ContractPart | null
  payment: Payment | null
}

function readDealOrThrow(r: Obj): Deal {
  const contract = readContractOrThrow(r.contract)
  const payment = readPaymentOrThrow(r.payment)
  return need(!!contract?.signed === (payment !== null), { contract, payment })
}

/** What a write answers beside the conversation: the agreement, and the contract with its payment, when it sends them. */
export interface More {
  talk: Talk
  agreement?: Agreement
  /** its contract is null when there is none on the link (yet); absent: the answer did not say */
  deal?: Deal
}

/** A write's answer, read as strictly as the quote; null if any part of it is off. */
export function readMore(raw: unknown): More | null {
  try {
    const r = obj(raw)
    return {
      talk: readTalkOrThrow(r.talk),
      ...('agreement' in r ? { agreement: readAgreementOrThrow(r.agreement) } : null),
      ...('contract' in r ? { deal: readDealOrThrow(r) } : null),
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
    // once both sides agreed the link carries the contract, and the page opens on it — once signed, on where the payment stands
    const { contract, payment } = readDealOrThrow(r)
    const view = payment ? signedView(payment) : contract ? 'contract' : r.state === 'open' ? 'quote' : 'expired'
    const version = need(typeof r.version === 'number' && Number.isInteger(r.version) && r.version >= 1, r.version as number)
    const d = obj(r.doc)
    const verticals = readLines(d.lines)
    const tot = readTotals(d.totals, verticals)
    const showVat = bool(d.showVat)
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
      verticals,
      terms: text(d.terms, 4000),
      cancel: text(d.cancel, 4000),
      parties: NO_PARTIES,
      clauses: [],
      keyFacts: [],
      declaration: '',
      contractHash: '',
    }
    const talk = readTalkOrThrow(r.talk)
    return {
      state: withContract({ ...blankState(quote, view), ...talk, agreement: readAgreementOrThrow(r.agreement), payment }, contract),
      isDemo: false,
      totals: tot.totals,
    }
  } catch (e) {
    if (e === BAD) return null
    throw e
  }
}
