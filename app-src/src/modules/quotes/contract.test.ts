import { describe, expect, it } from 'vitest'
import {
  LIMITS,
  QUOTE_FACT_KEYS,
  addClause,
  addFact,
  blankTemplate,
  editClause,
  editFact,
  readContract,
  readTemplate,
  removeClause,
  removeFact,
  setFactValue,
  templateFactsOf,
  templateProblem,
  termFacts,
  textOk,
} from './contract'
import type { Fact, Template } from './contract'

const v2 = (over: Record<string, unknown> = {}) => ({
  v: 2,
  company: 'חברה בע״מ',
  customer: 'לקוח',
  signer: 'חותם',
  declaration: 'הצהרה',
  clauses: [{ id: 'k1', title: 'כותרת', text: 'טקסט' }],
  facts: [
    { key: 'customer', label: 'שם הלקוח', value: 'לקוח', note: '', src: 'quote' },
    { key: 'cap', label: 'תקרה', value: '30', note: 'הערה', src: 'template' },
  ],
  appendix: { quote_number: 'LY-1', issue_date: '2027-01-02', customer_name: 'לקוח', content: { layout: 'verticals', items: [] }, final_price: '1180.5', deposit_pct: 30 },
  ...over,
})

const good = (): Template => ({
  company: 'חברה',
  signer: '',
  declaration: 'הצהרה',
  clauses: [{ id: 'k1', title: 'כותרת', text: 'טקסט' }],
  facts: [{ key: 'cap', label: 'תקרה', value: '', note: '' }],
})

describe('reading a stored contract', () => {
  it('reads a version 2 contract as built in the database', () => {
    const c = readContract(v2())
    expect(c?.legacy).toBe(false)
    expect(c?.company).toBe('חברה בע״מ')
    expect(c?.facts.map((f) => f.src)).toEqual(['quote', 'template'])
    expect(c?.appendix?.quote_number).toBe('LY-1')
    // numbers the database sends as text are read as numbers
    expect(c?.appendix?.final_price).toBe(1180.5)
    expect(c?.appendix?.deposit_pct).toBe(30)
    expect(c?.appendix?.event_date).toBeNull()
  })

  it('refuses a version 2 contract whose clauses or lines are not the shape', () => {
    expect(readContract(v2({ clauses: [{ id: 'k1', title: 'x' }] }))).toBeNull()
    expect(readContract(v2({ facts: [{ key: 'x', label: 'y', src: 'elsewhere' }] }))).toBeNull()
    expect(readContract(v2({ clauses: 'k1' }))).toBeNull()
  })

  it('refuses a version it does not know, and anything that is not an object', () => {
    expect(readContract(v2({ v: 3 }))).toBeNull()
    expect(readContract(null)).toBeNull()
    expect(readContract([])).toBeNull()
  })

  it('reads a contract the old page wrote in its own words, with what was typed on it', () => {
    const c = readContract({
      data: { customerName: 'לקוח ישן', signerName: 'חותם ישן', signDate: '01/02/2026', guests: '20', lateFee: '' },
      clauses: [{ title: 'א', text: 'השוכר מתחייב' }, { title: 'ב', text: 'המשכיר רשאי' }],
      fields: [
        { key: 'signDate', label: 'תאריך חתימה', notes: '' },
        { key: 'guests', label: 'מספר משתתפים', notes: 'עד 30' },
        { key: 'lateFee', label: 'דמי איחור', notes: '' },
        { key: 'signerName', label: 'שם מורשה חתימה', notes: '' },
      ],
      ownerSignature: 'data:image/png;base64,iVBORw0KGgo=',
    })
    expect(c?.legacy).toBe(true)
    expect(c?.customer).toBe('לקוח ישן')
    expect(c?.signer).toBe('חותם ישן')
    expect(c?.signDate).toBe('01/02/2026')
    expect(c?.clauses.map((x) => x.text)).toEqual(['השוכר מתחייב', 'המשכיר רשאי'])
    // the sign date and the signer are shown where they belong, not as lines
    expect(c?.facts.map((f) => [f.key, f.value, f.note])).toEqual([
      ['guests', '20', 'עד 30'],
      ['lateFee', '', ''],
    ])
    expect(c?.ownerSignature).toMatch(/^data:image\/png/)
  })

  it('shows only a PNG picture as the old contract\'s signature', () => {
    expect(readContract({ data: {}, ownerSignature: 'javascript:alert(1)' })?.ownerSignature).toBe('')
    expect(readContract({ data: {}, ownerSignature: 'data:image/svg+xml;base64,PHN2Zz4=' })?.ownerSignature).toBe('')
  })

  it('reads the appendix the quote sheets draw, its numbers by the module\'s one rule', () => {
    const a = readContract(v2())!.appendix!
    expect(a.quote_number).toBe('LY-1')
    expect(a.content).toEqual({ layout: 'verticals', items: [] })
    const odd = readContract(v2({ appendix: { quote_number: 'LY-2', final_price: ' 12 ', subtotal: '0x1f', vat_rate: '0.18' } }))!.appendix!
    expect([odd.final_price, odd.subtotal, odd.vat_rate]).toEqual([null, null, 0.18])
  })
})

// The template's rules, held to the database's: the vectors live once, in
// supabase/tests/rls_matrix.sql, in its dollar-quoted block tagged `templates` (the matrix
// holds quotes.assert_contract_template to them). Expanded here as the matrix expands them.
interface TemplateVectors {
  reserved: string[]
  base: Record<string, unknown>
  vectors: { name: string; ok: boolean; edits?: [string, unknown][] }[]
}
const files = import.meta.glob<string>('../../../../supabase/tests/rls_matrix.sql', { query: '?raw', import: 'default', eager: true })
const block = (Object.values(files)[0] ?? '').split('$templates$')
const SPEC: TemplateVectors = JSON.parse(block[1] ?? '{}')

function expand(base: Record<string, unknown>, edits: [string, unknown][] = []): unknown {
  const t = structuredClone(base)
  for (const [path, raw] of edits) {
    const keys = path.split('.')
    let at = t as Record<string, unknown>
    for (const k of keys.slice(0, -1)) at = at[k] as Record<string, unknown>
    const last = keys[keys.length - 1]
    let v = raw
    const d = raw as { $repeat?: number; $copies?: number; id?: string }
    if (typeof d === 'object' && d !== null && d.$repeat !== undefined) v = 'x'.repeat(d.$repeat)
    else if (typeof d === 'object' && d !== null && d.$copies !== undefined && d.id) {
      const first = (at[last] as Record<string, string>[])[0]
      v = Array.from({ length: d.$copies }, (_, i) => ({ ...first, [d.id!]: `${first[d.id!]}${i + 1}` }))
    }
    at[last] = v
  }
  return t
}
const refused = (raw: unknown): boolean => {
  const r = readTemplate(raw)
  return r.kind !== 'ok' || templateProblem(r.template) !== null
}

describe('the template vectors shared with the database', () => {
  it('are found in the RLS matrix, once', () => {
    expect(block).toHaveLength(3)
    expect(SPEC.vectors.length).toBeGreaterThanOrEqual(30)
  })
  it('reserve the keys the screen reserves', () => {
    expect(SPEC.reserved).toEqual(QUOTE_FACT_KEYS)
  })
  it.each((SPEC.vectors ?? []).map((v) => [v.name, v] as const))('%s', (_name, v) => {
    expect(refused(expand(SPEC.base, v.edits))).toBe(!v.ok)
  })
  it('refuses a template line under every key the quote fills', () => {
    for (const k of SPEC.reserved) expect(refused(expand(SPEC.base, [['facts.0.key', k]]))).toBe(true)
  })
})

describe('the template', () => {
  it('tells a template nobody filled from one that cannot be read', () => {
    expect(readTemplate({})).toEqual({ kind: 'empty' })
    expect(readTemplate({ company: 'x' })).toEqual({ kind: 'unreadable' })
    expect(readTemplate(null)).toEqual({ kind: 'unreadable' })
    expect(readTemplate(good())).toEqual({ kind: 'ok', template: good() })
  })

  it('accepts what the database stores', () => {
    expect(templateProblem(good())).toBeNull()
  })

  it('refuses, field by field, what the database refuses', () => {
    const t = good()
    expect(templateProblem({ ...t, company: '   ' })).toBe('company')
    expect(templateProblem({ ...t, company: 'x'.repeat(LIMITS.company + 1) })).toBe('company')
    expect(templateProblem({ ...t, signer: 'x'.repeat(LIMITS.signer + 1) })).toBe('signer')
    expect(templateProblem({ ...t, declaration: '' })).toBe('declaration')
    expect(templateProblem({ ...t, clauses: [] })).toBe('noClauses')
    expect(templateProblem({ ...t, clauses: Array.from({ length: LIMITS.clauses + 1 }, (_, i) => ({ id: `c${i}`, title: 't', text: 'x' })) })).toBe('tooManyClauses')
    expect(templateProblem({ ...t, clauses: [{ id: 'k1', title: ' ', text: 'x' }] })).toBe('clause')
    expect(templateProblem({ ...t, clauses: [{ id: 'k1', title: 't', text: 'x'.repeat(LIMITS.text + 1) }] })).toBe('clause')
    expect(templateProblem({ ...t, clauses: [{ id: 'K1', title: 't', text: 'x' }] })).toBe('clause')
    expect(templateProblem({ ...t, clauses: [t.clauses[0], t.clauses[0]] })).toBe('clause')
    expect(templateProblem({ ...t, facts: Array.from({ length: LIMITS.facts + 1 }, (_, i) => ({ key: `f${i}`, label: 'l', value: '', note: '' })) })).toBe('tooManyFacts')
    expect(templateProblem({ ...t, facts: [{ key: 'price', label: 'התמורה', value: '', note: '' }] })).toBe('fact')
    expect(templateProblem({ ...t, facts: [{ key: '1x', label: 'l', value: '', note: '' }] })).toBe('fact')
    expect(templateProblem({ ...t, facts: [{ key: 'cap', label: '', value: '', note: '' }] })).toBe('fact')
    expect(templateProblem({ ...t, facts: [{ key: 'cap', label: 'l', value: 'x'.repeat(LIMITS.value + 1), note: '' }] })).toBe('fact')
    expect(templateProblem({ ...t, facts: [t.facts[0], t.facts[0]] })).toBe('fact')
    // a blank template is refused at its first field
    expect(templateProblem(blankTemplate())).toBe('company')
  })

  it('counts a text the way the database is stricter about, never looser', () => {
    // the database trims spaces only; the screen trims every kind of white space
    expect(textOk('\n', 1, 10)).toBe(false)
    expect(textOk(' a ', 1, 3)).toBe(true)
    expect(textOk('abcd', 0, 3)).toBe(false)
  })

  it('adds, edits and removes clauses and lines with ids the database accepts', () => {
    let clauses = addClause(good().clauses, { title: ' חדש ', text: ' תוכן ' })
    expect(clauses).toHaveLength(2)
    const added = clauses[1]
    expect(added.id).toMatch(/^c[0-9a-f]{10}$/)
    expect([added.title, added.text]).toEqual(['חדש', 'תוכן'])
    clauses = editClause(clauses, added.id, { title: 'שונה', text: 'x' })
    expect(clauses[1]).toEqual({ id: added.id, title: 'שונה', text: 'x' })
    expect(clauses[0]).toEqual(good().clauses[0])
    expect(removeClause(clauses, 'k1').map((c) => c.id)).toEqual([added.id])

    let facts = addFact(good().facts, { label: ' דמי ניקיון ', value: '', note: '' })
    expect(facts[1].key).toMatch(/^f[0-9a-f]{10}$/)
    expect(facts[1].label).toBe('דמי ניקיון')
    facts = editFact(facts, 'cap', { label: 'תקרה', value: '40', note: '' })
    expect(facts[0].value).toBe('40')
    expect(removeFact(facts, 'cap')).toHaveLength(1)
    expect(templateProblem({ ...good(), clauses, facts })).toBeNull()
  })
})

describe('one contract\'s lines', () => {
  const facts: Fact[] = [
    { key: 'customer', label: 'שם', value: 'לקוח', note: '', src: 'quote' },
    { key: 'cap', label: 'תקרה', value: '30', note: '', src: 'template' },
  ]
  it('changes the value and note of a line the template set', () => {
    expect(setFactValue(facts, 'cap', ' 45 ', ' סוכם ')[1]).toEqual({ key: 'cap', label: 'תקרה', value: '45', note: 'סוכם', src: 'template' })
  })
  it('leaves a line the quote fills alone', () => {
    expect(setFactValue(facts, 'customer', 'אחר', '')).toEqual(facts)
  })
  it('sends the template\'s lines only, value and note only', () => {
    expect(templateFactsOf(facts)).toEqual([{ key: 'cap', value: '30', note: '' }])
  })
})

describe('the lines a signed contract carries', () => {
  it('are the link\'s: not the customer\'s phone or e-mail, nor a line with no value', () => {
    const f = (key: string, value: string) => ({ key, label: key, value, note: 'n' })
    const facts = [f('customer', 'דנה'), f('phone', '050'), f('email', 'a@b'), f('fee', ''), f('grace', '  '), f('tab', '\t'), f('guests', ' 40 ')]
    // a value of a tab is kept: the database trims spaces only, as the link and the hash do
    expect(termFacts(facts).map((x) => x.key)).toEqual(['customer', 'tab', 'guests'])
  })
})
