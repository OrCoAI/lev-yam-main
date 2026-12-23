// The contract as the screen reads it, and the template it is built from
// (64_quotes_contract_template.sql builds and stores both). No React here: contract.test.ts holds
// the reading, the rules and the editing steps.
//
// The limits are the database's own. A check here refuses at least what the database refuses (it
// counts UTF-16 units where the database counts characters, and trims all white space where the
// database trims spaces), so a template the screen lets through is one the database stores. The
// template vectors in supabase/tests/rls_matrix.sql hold the database and this file to one answer.
import { PNG_DATA_URL } from './link/read'
import { isObject, isPlainNumber } from './totals'
import type { QuoteRow } from './types'

export const LIMITS = {
  clauses: 60,
  title: 200,
  text: 8000,
  facts: 30,
  label: 120,
  value: 300,
  company: 200,
  signer: 120,
  declaration: 2000,
} as const

/** the lines of "עיקרי ההסכם" the quote fills (quotes.contract_quote_keys): a template line may not take one of these keys */
export const QUOTE_FACT_KEYS: readonly string[] = ['customer', 'phone', 'email', 'eventDate', 'hours', 'eventType', 'guests', 'price', 'paymentTerms']

export interface Clause {
  id: string
  title: string
  text: string
}

/** A line of "עיקרי ההסכם" in a template. */
export interface TemplateFact {
  key: string
  label: string
  value: string
  note: string
}

/** A line of "עיקרי ההסכם" in a contract: filled by the quote, or set by the template. */
export interface Fact extends TemplateFact {
  src: 'quote' | 'template'
}

export interface Template {
  company: string
  signer: string
  declaration: string
  clauses: Clause[]
  facts: TemplateFact[]
}

/** The quote as it stood when the contract was built: what its appendix is drawn from. */
export type Appendix = Pick<
  QuoteRow,
  | 'quote_number'
  | 'issue_date'
  | 'customer_name'
  | 'contact_person'
  | 'phone'
  | 'email'
  | 'event_type'
  | 'event_date'
  | 'hours'
  | 'guests'
  | 'content'
  | 'subtotal'
  | 'discount_pct'
  | 'final_price'
  | 'vat_rate'
  | 'deposit_pct'
>

/** What the contract screen and its sheet show. A contract the old page wrote (`legacy`) keeps the
 *  words it was written in, and Lev Yam's signature if one was copied into it then. */
export interface ContractDoc {
  legacy: boolean
  company: string
  customer: string
  signer: string
  declaration: string
  clauses: Clause[]
  facts: Fact[]
  appendix: Appendix | null
  /** legacy only: the signature the old page copied into the contract */
  ownerSignature: string
  /** legacy only: the date typed on the contract */
  signDate: string
}

/** The words of a contract the old page wrote: fixed in its code, not stored with it. */
const LEGACY_COMPANY = 'גיסר אל פז בע״מ'
const LEGACY_DECLARATION =
  'אני מאשר/ת כי קראתי את ההסכם, הבנתי את תנאיו, אני מסכים/ה להם ומתחייב/ת לפעול לפיהם. ידוע לי כי הפרה של תנאי מהותי עשויה להביא להפסקת האירוע לאלתר וללא החזר כספי.'

const str = (v: unknown): string => (typeof v === 'string' ? v : '')
const isStr = (v: unknown): v is string => typeof v === 'string'

/** a text the database accepts: at least `lo` characters once trimmed, at most `hi` as written */
export const textOk = (v: string, lo: number, hi: number): boolean => v.trim().length >= lo && v.length <= hi

const CLAUSE_ID = /^[a-z0-9_-]{1,40}$/
const FACT_KEY = /^[A-Za-z][A-Za-z0-9_]{0,39}$/

function readClauses(v: unknown): Clause[] | null {
  if (!Array.isArray(v)) return null
  const out: Clause[] = []
  for (const c of v) {
    if (!isObject(c) || !isStr(c.id) || !isStr(c.title) || !isStr(c.text)) return null
    out.push({ id: c.id, title: c.title, text: c.text })
  }
  return out
}

/** A list of lines: a contract's carry where each came from (`src`), a template's do not. */
function readFacts(v: unknown, withSrc: true): Fact[] | null
function readFacts(v: unknown, withSrc: false): TemplateFact[] | null
function readFacts(v: unknown, withSrc: boolean): (Fact | TemplateFact)[] | null {
  if (!Array.isArray(v)) return null
  const out: (Fact | TemplateFact)[] = []
  for (const f of v) {
    if (!isObject(f) || !isStr(f.key) || !isStr(f.label) || !isStr(f.value) || !isStr(f.note)) return null
    const line = { key: f.key, label: f.label, value: f.value, note: f.note }
    if (!withSrc) out.push(line)
    else if (f.src === 'quote' || f.src === 'template') out.push({ ...line, src: f.src })
    else return null
  }
  return out
}

function readAppendix(v: unknown): Appendix | null {
  if (!isObject(v) || !isStr(v.quote_number)) return null
  // a stored number as the rest of the module reads one (quotes.strict_num's rule)
  const n = (x: unknown): number | null => (isPlainNumber(x) ? Number(x) : null)
  return {
    quote_number: v.quote_number,
    issue_date: str(v.issue_date),
    customer_name: str(v.customer_name),
    contact_person: str(v.contact_person),
    phone: str(v.phone),
    email: str(v.email),
    event_type: str(v.event_type),
    event_date: isStr(v.event_date) ? v.event_date : null,
    hours: str(v.hours),
    guests: str(v.guests),
    content: isObject(v.content) ? v.content : {},
    subtotal: n(v.subtotal),
    discount_pct: n(v.discount_pct),
    final_price: n(v.final_price),
    vat_rate: n(v.vat_rate),
    deposit_pct: n(v.deposit_pct),
  }
}

/** A stored contract as the screen shows it; null when it is not a shape the screen knows. */
/** The lines a signed contract carries, as the customer's link shows them and the signature's hash
 *  covers them (68_quotes_signing.sql, quotes.contract_terms): not the customer's own phone and
 *  e-mail, nor a line with no value (Postgres' btrim drops spaces only). */
export const termFacts = <F extends { key: string; value: string }>(facts: readonly F[]): F[] =>
  facts.filter((f) => f.key !== 'phone' && f.key !== 'email' && f.value.replace(/^ +| +$/g, '') !== '')

export function readContract(content: unknown): ContractDoc | null {
  if (!isObject(content)) return null
  if (content.v === 2) {
    const clauses = readClauses(content.clauses)
    const facts = readFacts(content.facts, true)
    if (!clauses || !facts) return null
    return {
      legacy: false,
      company: str(content.company),
      customer: str(content.customer),
      signer: str(content.signer),
      declaration: str(content.declaration),
      clauses,
      facts,
      appendix: readAppendix(content.appendix),
      ownerSignature: '',
      signDate: '',
    }
  }
  if (content.v !== undefined) return null
  // the old page's shape: { data: {key: value}, clauses: [{title, text}], fields: [{key, label, notes}], ownerSignature }
  const data = isObject(content.data) ? content.data : {}
  const rawClauses = Array.isArray(content.clauses) ? content.clauses : []
  const rawFields = Array.isArray(content.fields) ? content.fields : []
  const clauses = rawClauses.filter(isObject).map((c, i) => ({ id: `old${i + 1}`, title: str(c.title), text: str(c.text) }))
  const facts = rawFields
    .filter(isObject)
    .filter((f) => isStr(f.key) && !['signDate', 'signerName'].includes(f.key))
    .map((f) => ({ key: str(f.key), label: str(f.label), value: str(data[str(f.key)]), note: str(f.notes), src: 'template' as const }))
  const sig = str(content.ownerSignature)
  return {
    legacy: true,
    company: LEGACY_COMPANY,
    customer: str(data.customerName),
    signer: str(data.signerName),
    declaration: LEGACY_DECLARATION,
    clauses,
    facts,
    appendix: null,
    ownerSignature: PNG_DATA_URL.test(sig) ? sig : '',
    signDate: str(data.signDate),
  }
}


// ── the template ───────────────────────────────────────────────────────────

type TemplateRead = { kind: 'empty' } | { kind: 'ok'; template: Template } | { kind: 'unreadable' }

export function readTemplate(raw: unknown): TemplateRead {
  if (isObject(raw) && Object.keys(raw).length === 0) return { kind: 'empty' }
  if (!isObject(raw) || !isStr(raw.company) || !isStr(raw.signer) || !isStr(raw.declaration)) return { kind: 'unreadable' }
  const clauses = readClauses(raw.clauses)
  const facts = readFacts(raw.facts, false)
  if (!clauses || !facts) return { kind: 'unreadable' }
  return { kind: 'ok', template: { company: raw.company, signer: raw.signer, declaration: raw.declaration, clauses, facts } }
}

export const blankTemplate = (): Template => ({ company: '', signer: '', declaration: '', clauses: [], facts: [] })

/** Why the database would refuse this template, in the order the screen shows the fields; null: it would store it. */
export type TemplateProblem =
  | 'company'
  | 'signer'
  | 'declaration'
  | 'noClauses'
  | 'tooManyClauses'
  | 'clause'
  | 'tooManyFacts'
  | 'fact'

export function clauseOk(c: Pick<Clause, 'title' | 'text'>): boolean {
  return textOk(c.title, 1, LIMITS.title) && textOk(c.text, 1, LIMITS.text)
}

export function factOk(f: Pick<TemplateFact, 'label' | 'value' | 'note'>): boolean {
  return textOk(f.label, 1, LIMITS.label) && textOk(f.value, 0, LIMITS.value) && textOk(f.note, 0, LIMITS.value)
}

export function templateProblem(t: Template): TemplateProblem | null {
  if (!textOk(t.company, 1, LIMITS.company)) return 'company'
  if (!textOk(t.signer, 0, LIMITS.signer)) return 'signer'
  if (!textOk(t.declaration, 1, LIMITS.declaration)) return 'declaration'
  if (t.clauses.length === 0) return 'noClauses'
  if (t.clauses.length > LIMITS.clauses) return 'tooManyClauses'
  const ids = new Set(t.clauses.map((c) => c.id))
  if (ids.size !== t.clauses.length || t.clauses.some((c) => !CLAUSE_ID.test(c.id) || !clauseOk(c))) return 'clause'
  if (t.facts.length > LIMITS.facts) return 'tooManyFacts'
  const keys = new Set(t.facts.map((f) => f.key))
  if (keys.size !== t.facts.length || t.facts.some((f) => !FACT_KEY.test(f.key) || QUOTE_FACT_KEYS.includes(f.key) || !factOk(f)))
    return 'fact'
  return null
}

/** A new id: one the list does not hold, in the database's alphabet. */
function freshId(prefix: string, taken: Set<string>): string {
  for (;;) {
    const id = prefix + crypto.randomUUID().replace(/-/g, '').slice(0, 10)
    if (!taken.has(id)) return id
  }
}

const newClauseId = (clauses: readonly Clause[]): string => freshId('c', new Set(clauses.map((c) => c.id)))
const newFactKey = (facts: readonly TemplateFact[]): string => freshId('f', new Set(facts.map((f) => f.key)))

/** text as it is stored: without the white space around it */
const clean = <T extends Record<string, string>>(o: T): T =>
  Object.fromEntries(Object.entries(o).map(([k, v]) => [k, v.trim()])) as T

export const addClause = (list: readonly Clause[], c: Pick<Clause, 'title' | 'text'>): Clause[] => [
  ...list,
  { id: newClauseId(list), ...clean({ title: c.title, text: c.text }) },
]
export const editClause = (list: readonly Clause[], id: string, c: Pick<Clause, 'title' | 'text'>): Clause[] =>
  list.map((x) => (x.id === id ? { id, ...clean({ title: c.title, text: c.text }) } : x))
export const removeClause = (list: readonly Clause[], id: string): Clause[] => list.filter((x) => x.id !== id)

export const addFact = (list: readonly TemplateFact[], f: Omit<TemplateFact, 'key'>): TemplateFact[] => [
  ...list,
  { key: newFactKey(list), ...clean({ label: f.label, value: f.value, note: f.note }) },
]
export const editFact = (list: readonly TemplateFact[], key: string, f: Omit<TemplateFact, 'key'>): TemplateFact[] =>
  list.map((x) => (x.key === key ? { key, ...clean({ label: f.label, value: f.value, note: f.note }) } : x))
export const removeFact = (list: readonly TemplateFact[], key: string): TemplateFact[] => list.filter((x) => x.key !== key)

/** One contract's line the template set, given a new value and note; the quote's lines are not the screen's to change. */
export function setFactValue(facts: readonly Fact[], key: string, value: string, note: string): Fact[] {
  return facts.map((f) => (f.key === key && f.src === 'template' ? { ...f, value: value.trim(), note: note.trim() } : f))
}

/** what save_contract_text takes for the lines: the template's, value and note only */
export const templateFactsOf = (facts: readonly Fact[]): Pick<Fact, 'key' | 'value' | 'note'>[] =>
  facts.filter((f) => f.src === 'template').map(({ key, value, note }) => ({ key, value, note }))
