// The pure steps of the vertical editor: what a new quote starts with, how a stored body is
// read back, and that every body the editor can produce is one the totals rule accepts.
import { describe, expect, it } from 'vitest'
import {
  MAX_LINES,
  addLine,
  draftFromCatalog,
  factDraft,
  factPatch,
  joinHours,
  lineDraft,
  linesOf,
  newContent,
  openBody,
  parseAmount,
  statusesFor,
  parsePct,
  pct,
  readDefaults,
  removeLine,
  setDeposit,
  setDiscount,
  setVat,
  splitHours,
  totalsOf,
  updateLine,
} from './content'
import { contentTotals, showsVat, strictNum } from './totals'
import type { QuoteRow } from './types'

const D = readDefaults({ depositPct: 30, vatRate: 0.18, terms: 'T', cancellation: 'C' })
const line = (name: string, qty: number, price: number) => ({ name, desc: '', qty, price })

describe('defaults', () => {
  it('fall back when the settings row has none', () => {
    expect(readDefaults({})).toEqual({ depositPct: 30, vatRate: 0.18, terms: '', cancellation: '' })
    expect(readDefaults(null).depositPct).toBe(30)
  })
  it('take a percent inside 0–100; anything else falls back', () => {
    expect(readDefaults({ depositPct: '12.5' }).depositPct).toBe(12.5)
    for (const bad of [250, -1, 'abc', 12.345]) expect(readDefaults({ depositPct: bad }).depositPct).toBe(30)
    expect(readDefaults({ vatRate: 0.175 }).vatRate).toBe(0.175)
    expect(readDefaults({ vatRate: 18 }).vatRate).toBe(0.18)
  })
  it('a new quote is vertical, empty, with VAT on and no discount', () => {
    const c = newContent(D)
    expect(c).toMatchObject({ layout: 'verticals', items: [], discountPct: 0, depositPct: 30, terms: 'T' })
    expect(c.tweaks).toEqual({ showVat: true })
    expect(contentTotals(c)?.total).toBe(0)
  })
})

describe('how a stored body opens', () => {
  it('a body with no lines starts as a new vertical quote', () => {
    for (const empty of [{}, { items: [] }, null, 'x']) expect(openBody(empty, D)).toEqual({ kind: 'vertical', content: newContent(D) })
  })
  it('an old quote that kept only its totals is not opened as a new one', () => {
    expect(openBody({}, D, 'paid')).toEqual({ kind: 'flat' })
  })
  it('a body with lines and no layout is an old flat quote, never read as an empty one', () => {
    expect(openBody({ items: [{ desc: 'x', qty: '1', price: '' }] }, D)).toEqual({ kind: 'flat' })
    expect(openBody({ layout: 'classic', items: [{ desc: 'x' }] }, D)).toEqual({ kind: 'flat' })
  })
  it('a vertical body opens as itself', () => {
    expect(openBody(newContent(D), D)).toEqual({ kind: 'vertical', content: newContent(D) })
  })
})

describe('lines', () => {
  it('a line joins the end of its own vertical', () => {
    let c = newContent(D)
    c = addLine(c, 'venue', line('a', 1, 100))
    c = addLine(c, 'content', line('c', 1, 300))
    c = addLine(c, 'venue', line('b', 2, 50))
    expect(c.items.map((l) => l.name)).toEqual(['a', 'b', 'c'])
    expect(linesOf(c, 'venue').map((l) => l.name)).toEqual(['a', 'b'])
    expect(new Set(c.items.map((l) => l.id)).size).toBe(3)
  })
  it('is edited and removed by id', () => {
    let c = addLine(newContent(D), 'food', line('a', 1, 100))
    const id = c.items[0].id
    c = updateLine(c, id, line('a2', 3, 10))
    expect(c.items[0]).toMatchObject({ id, vertical: 'food', name: 'a2', qty: 3, price: 10 })
    expect(removeLine(c, id).items).toEqual([])
  })
  it('stops at the cap', () => {
    let c = newContent(D)
    for (let i = 0; i < MAX_LINES + 5; i++) c = addLine(c, 'food', line('x', 1, 1))
    expect(c.items).toHaveLength(MAX_LINES)
  })
  it('a per-person saved item starts with the number of participants', () => {
    expect(draftFromCatalog({ name: 'ארוחה', description: 'לאדם', price: 100 }, '40')).toMatchObject({ qty: 40, price: 100 })
    expect(draftFromCatalog({ name: 'מתחם', description: 'יום שלם', price: 500 }, '40').qty).toBe(1)
    expect(draftFromCatalog({ name: 'وجبة', description: 'للشخص', price: null }, '')).toMatchObject({ qty: 1, price: 0 })
    expect(draftFromCatalog({ name: 'وجبة', description: 'للشخص', price: 5 }, '12').qty).toBe(12)
  })
  it('...and only when the words stand alone ("לאישור" is not "לאיש")', () => {
    expect(draftFromCatalog({ name: 'הגברה', description: 'בכפוף לאישור מראש', price: 100 }, '40').qty).toBe(1)
    expect(draftFromCatalog({ name: 'כיבוד (לאדם)', description: '', price: 100 }, '40').qty).toBe(40)
    expect(draftFromCatalog({ name: 'לאדם', description: '', price: 100 }, '40').qty).toBe(40)
    expect(draftFromCatalog({ name: 'מחיר,לאדם.', description: '', price: 100 }, '40').qty).toBe(40)
  })
})

describe('the summary controls', () => {
  it('the discount is its percent: above zero it applies, zero is none', () => {
    const c = setDiscount(addLine(newContent(D), 'venue', line('a', 1, 1000)), 10)
    expect(totalsOf(c)).toMatchObject({ subtotal: 1000, discount: 100, net: 900, vat: 162, total: 1062 })
    expect(totalsOf(setDiscount(c, 0)).discount).toBe(0)
  })
  it('VAT off, deposit percent', () => {
    const c = setDeposit(setVat(addLine(newContent(D), 'venue', line('a', 1, 1000)), false), 50)
    expect(totalsOf(c)).toMatchObject({ vat: 0, total: 1000, deposit: 500, balance: 500 })
  })
  it('what the screen shows is what the database will store', () => {
    let c = setDeposit(setDiscount(newContent(D), 12.5), 33.33)
    c = addLine(c, 'venue', line('a', 2.5, 100.01))
    c = addLine(c, 'food', line('b', 40, 99.9))
    for (const body of [c, setVat(c, false)]) {
      const shown = totalsOf(body)
      const stored = contentTotals(JSON.parse(JSON.stringify(body)))
      expect(stored).toMatchObject({ ...shown, byVertical: { venue: shown.byVertical.venue, food: shown.byVertical.food } })
    }
  })
  it('percents stay inside 0–100, two decimals', () => {
    expect(pct(-5)).toBe(0)
    expect(pct(101)).toBe(100)
    expect(pct(12.345)).toBe(12.35)
  })
})

describe('reading a stored vertical body back', () => {
  const body = (over: Record<string, unknown>) => ({ ...newContent(D), ...over })
  const item = (over: Record<string, unknown>) => ({ id: 'a', vertical: 'food', name: 'n', desc: '', qty: 1, price: 10, ...over })

  it('round-trips what the editor wrote', () => {
    const c = setDiscount(addLine(newContent(D), 'food', line('a', 2.5, 99.9)), 5)
    expect(openBody(JSON.parse(JSON.stringify(c)), D)).toEqual({ kind: 'vertical', content: c })
  })
  it('reads plain numeric strings as the numbers they are, and keeps the saved-list id', () => {
    const read = openBody(body({ items: [item({ qty: '2', price: '10.5', catalog_id: 'k' })] }), D)
    expect(read).toMatchObject({ kind: 'vertical', content: { items: [{ qty: 2, price: 10.5, catalog_id: 'k' }] } })
  })
  it('a rate the body does not name is the totals rule\'s default, not the settings\'', () => {
    const other = readDefaults({ depositPct: 50, vatRate: 0.17 })
    const read = openBody({ layout: 'verticals', items: [item({})] }, other)
    expect(read).toMatchObject({ kind: 'vertical', content: { vatRate: 0.18, discountPct: 0, depositPct: 30, tweaks: { showVat: true } } })
  })
  it('is unreadable, never silently changed, when the editor could not show it as it is', () => {
    const bad = [
      body({ items: [null] }),
      body({ items: [item({ vertical: 'nope' })] }),
      body({ items: [item({ id: 5 })] }),
      body({ items: [item({ qty: 'two' })] }),
      body({ items: [item({ price: -3 })] }),
      body({ items: [item({ price: undefined })] }),
      body({ items: [item({ price: 10.005 })] }),
      body({ discountPct: 'abc' }),
      body({ discountPct: 150 }),
      body({ discountPct: 1.005 }),
      body({ vatRate: 0.1234 }),
      body({ depositPct: -1 }),
      body({ vatRate: 2 }),
    ]
    for (const b of bad) expect(openBody(JSON.parse(JSON.stringify(b)), D)).toEqual({ kind: 'unreadable' })
  })
})

describe('number fields', () => {
  it('reads what an owner types', () => {
    expect(parseAmount('1,250.5', 2)).toBe(1250.5)
    expect(parseAmount('₪ 300', 2)).toBe(300)
    expect(parseAmount('2.5', 3)).toBe(2.5)
    expect(parseAmount('1,250,000', 2)).toBe(1250000)
  })
  it('a comma is read only where it separates thousands', () => {
    for (const unclear of ['12,50', '1,5', '1,2345', ',500', '1,250,5']) expect(parseAmount(unclear, 2)).toBeNull()
  })
  it('refuses what is not an amount', () => {
    for (const bad of ['', 'abc', '-5', '1.234', '1e3', '1.', '.5', '12345678901']) expect(parseAmount(bad, 2)).toBeNull()
  })
})

describe('a percent and a line, as typed', () => {
  it('a percent is 0–100 with at most two decimals', () => {
    expect(parsePct('12.5')).toBe(12.5)
    expect(parsePct('100')).toBe(100)
    for (const bad of ['', '100.01', '150', '-1', '1.234', 'abc']) expect(parsePct(bad)).toBeNull()
  })
  it('a line form gives the line to store, trimmed', () => {
    expect(lineDraft({ name: ' מתחם ', desc: ' יום ', qty: '2', price: '1,250.50', disc: '', discKind: 'pct' })).toEqual({ name: 'מתחם', desc: 'יום', qty: 2, price: 1250.5 })
  })
  it('or says which number cannot be read', () => {
    expect(lineDraft({ name: 'a', desc: '', qty: 'x', price: '10', disc: '', discKind: 'pct' })).toEqual({ bad: { qty: true, price: false, disc: false } })
    expect(lineDraft({ name: 'a', desc: '', qty: '1', price: '', disc: '', discKind: 'pct' })).toEqual({ bad: { qty: false, price: true, disc: false } })
  })
  it('a line’s own discount: a percent or an amount, none when empty or 0, never more than the line', () => {
    const f = { name: 'a', desc: '', qty: '2', price: '50' }
    expect(lineDraft({ ...f, disc: '10', discKind: 'pct' })).toMatchObject({ disc: { kind: 'pct', value: 10 } })
    expect(lineDraft({ ...f, disc: '100', discKind: 'amount' })).toMatchObject({ disc: { kind: 'amount', value: 100 } })
    for (const disc of ['', ' ', '0']) expect(lineDraft({ ...f, disc, discKind: 'pct' })).not.toHaveProperty('disc')
    for (const [disc, discKind] of [['101', 'pct'], ['100.01', 'amount'], ['x', 'pct'], ['-1', 'amount']] as const)
      expect(lineDraft({ ...f, disc, discKind })).toEqual({ bad: { qty: false, price: false, disc: true } })
  })
})

describe('hours', () => {
  it('splits the stored text and joins it back', () => {
    expect(splitHours('09:00–16:00')).toEqual({ from: '09:00', to: '16:00' })
    expect(splitHours(' 9.30 - 14:00 ')).toEqual({ from: '09:30', to: '14:00' })
    expect(splitHours('אחר הצהריים')).toEqual({ from: '', to: '' })
    expect(joinHours('09:00', '16:00')).toBe('09:00–16:00')
    expect(joinHours('', '')).toBe('')
  })
})

describe('event details', () => {
  const row = {
    customer_name: 'לקוח',
    contact_person: '',
    phone: '050-0000000',
    email: '',
    event_type: 'יום צוות',
    event_date: '2027-03-01',
    guests: '40',
    hours: '09:00–16:00',
    lead_source_id: null,
  } as QuoteRow

  it('a form starts from what the row holds', () => {
    expect(factDraft('customer', row)).toEqual({ a: 'לקוח', b: '' })
    expect(factDraft('date', row).a).toBe('2027-03-01')
    expect(factDraft('hours', row)).toEqual({ a: '09:00', b: '16:00' })
    expect(factDraft('lead', row).a).toBe('')
    expect(factDraft('guests', row).a).toBe('40')
  })
  it('a saved detail writes its own column, trimmed', () => {
    expect(factPatch('customer', '  חברה  ')).toEqual({ customer_name: 'חברה' })
    expect(factPatch('type', 'כנס')).toEqual({ event_type: 'כנס' })
    expect(factPatch('date', '')).toEqual({ event_date: null })
    expect(factPatch('lead', 'abc')).toEqual({ lead_source_id: 'abc' })
    expect(factPatch('hours', '10:00', '15:30')).toEqual({ hours: '10:00–15:30' })
    expect(factPatch('hours', '', '')).toEqual({ hours: '' })
    // an evening that runs past midnight
    expect(factPatch('hours', '19:00', '00:30')).toEqual({ hours: '19:00–00:30' })
    expect(factPatch('guests', '')).toEqual({ guests: '' })
    expect(factPatch('guests', '120')).toEqual({ guests: '120' })
  })
  it('says why a detail cannot be saved', () => {
    expect(factPatch('hours', '10:00', '')).toBe('hoursBoth')
    expect(factPatch('hours', '', '15:00')).toBe('hoursBoth')
    expect(factPatch('hours', '09:00', '09:00')).toBe('hoursSame')
    expect(factPatch('customer', '   ')).toBe('customerEmpty')
    for (const bad of ['0', '20–30', '2.5', 'כ-40', '12345']) expect(factPatch('guests', bad)).toBe('guestsNumber')
  })
  it('a line picked from the saved list can be given its id up front', () => {
    const c = addLine(newContent(D), 'food', line('a', 1, 1), 'cat-1', 'line-1')
    expect(c.items[0]).toMatchObject({ id: 'line-1', catalog_id: 'cat-1' })
  })
})

describe('strictNum, the mirror of quotes.strict_num', () => {
  it('reads numbers and plain numeric strings exactly', () => {
    expect(strictNum(2.5)).toEqual(strictNum('2.5'))
    expect(strictNum('-3')).toEqual(strictNum(-3))
  })
  it('refuses everything else', () => {
    for (const bad of ['1,250', '₪ 300', '', '1e3', ' 5', null, undefined, true, {}, Number.NaN, Number.POSITIVE_INFINITY]) {
      expect(() => strictNum(bad)).toThrow()
    }
  })
  it('a vertical body with a non-number is refused, an old flat body still reads it as 0', () => {
    const items = [{ vertical: 'food', qty: 'two', price: 10 }]
    expect(() => contentTotals({ layout: 'verticals', items })).toThrow()
    expect(contentTotals({ items })?.total).toBe(0)
  })
  it('a vertical body refuses a quantity or a price finer than two decimals, and a rate that is not a number', () => {
    const body = (over: Record<string, unknown>) => ({ layout: 'verticals', items: [{ vertical: 'food', qty: 1, price: 10 }], ...over })
    expect(() => contentTotals(body({ items: [{ vertical: 'food', qty: 200000, price: 0.005 }] }))).toThrow()
    expect(() => contentTotals(body({ items: [{ vertical: 'food', qty: '1.005', price: 10 }] }))).toThrow()
    expect(() => contentTotals(body({ discountPct: '50 percent' }))).toThrow()
    expect(() => contentTotals(body({ depositPct: 'abc' }))).toThrow()
    expect(contentTotals(body({ items: [{ vertical: 'food', qty: '2.50', price: 10.5 }] }))?.subtotal).toBe(26.25)
  })
  it('a vertical body refuses a rate finer than its column, never rounds it', () => {
    const body = (over: Record<string, unknown>) => ({ layout: 'verticals', items: [{ vertical: 'food', qty: 1, price: 1000 }], ...over })
    expect(() => contentTotals(body({ discountPct: 12.345 }))).toThrow()
    expect(() => contentTotals(body({ discountPct: '12.3449999999999999999' }))).toThrow()
    expect(() => contentTotals(body({ depositPct: 33.333 }))).toThrow()
    expect(() => contentTotals(body({ vatRate: 0.1785 }))).toThrow()
    expect(contentTotals(body({ vatRate: 0.175, depositPct: '12.50' }))).toMatchObject({ total: 1175, deposit: 146.88 })
    // an old flat body keeps the old page's rule: the rate is rounded to its column
    expect(contentTotals({ items: [{ qty: 1, price: 1000 }], vatRate: 0.1785 })?.vatRate).toBe(0.179)
  })
  it('reads the VAT switch one way for the totals, the list and the contract', () => {
    expect(showsVat({ tweaks: { showVat: false } })).toBe(false)
    expect(showsVat({ tweaks: { showVat: 0 } })).toBe(false)
    expect(showsVat({ tweaks: {} })).toBe(true)
    expect(showsVat({})).toBe(true)
    expect(showsVat(null)).toBe(true)
    // an old flat quote keeps any switch; a vertical one takes true, false or none
    expect(contentTotals({ items: [{ qty: 1, price: 1000 }], tweaks: { showVat: 0 } })?.total).toBe(1000)
    const vertical = (tweaks: unknown) => ({ layout: 'verticals', items: [{ id: 'a', vertical: 'food', qty: 1, price: 1000 }], tweaks })
    expect(contentTotals(vertical({ showVat: false }))?.total).toBe(1000)
    expect(contentTotals(vertical('none'))?.total).toBe(1180)
    // 0 is also what a browser reads from a number too small for a double (the database does not)
    for (const odd of [0, 1, null, 'true']) {
      expect(() => contentTotals(vertical({ showVat: odd }))).toThrow()
      expect(openBody(vertical({ showVat: odd }), D).kind).toBe('unreadable')
    }
  })
})

describe('statusesFor', () => {
  it('a closed quote keeps its status until it is opened again', () => {
    const old = { content: {}, status: 'paid' as const, final_price: 5000 }
    expect(statusesFor({ ...old, closed_at: '2026-12-24T10:00:00Z', paid_before: null }, none)).toEqual(['paid'])
    expect(statusesFor({ ...old, closed_at: null, paid_before: null }, none).length).toBeGreaterThan(1)
  })

  const none = { signed: false, published: false, agreed: false }
  const lines = { items: [{ qty: '1', price: '10' }] }
  it('an old quote that kept only its totals does not go back to an empty draft', () => {
    expect(statusesFor({ content: {}, status: 'sent', final_price: 5000, closed_at: null, paid_before: null }, none)).not.toContain('draft')
  })
  it('one that nothing was ever written in does, and so does an old one with lines', () => {
    expect(statusesFor({ content: {}, status: 'sent', final_price: null, closed_at: null, paid_before: null }, none)).toContain('draft')
    expect(statusesFor({ content: lines, status: 'sent', final_price: 10, closed_at: null, paid_before: null }, none)).toContain('draft')
  })
  it('a published quote is no draft again, and a signed one neither waits nor expires', () => {
    const q = { content: { layout: 'verticals', items: [] }, status: 'approved', final_price: 100, closed_at: null, paid_before: null } as const
    expect(statusesFor(q, { signed: false, published: true, agreed: true })).toEqual(['approved', 'declined'])
    expect(statusesFor(q, { signed: true, published: true, agreed: true })).toEqual(['approved', 'declined'])
  })
  it('a published quote is agreed by both approvals and expires by its date, never by hand', () => {
    const q = { content: { layout: 'verticals', items: [] }, status: 'sent', final_price: 100, closed_at: null, paid_before: null } as const
    expect(statusesFor(q, { signed: false, published: true, agreed: false })).toEqual(['sent', 'declined'])
    expect(statusesFor({ ...q, status: 'declined' }, { signed: false, published: true, agreed: true })).toEqual(['approved', 'declined'])
  })
  it('an old quote updated after it was paid follows its payments', () => {
    const q = { content: lines, status: 'approved', final_price: 220, closed_at: null } as const
    expect(statusesFor({ ...q, paid_before: null }, none)).toContain('paid')
    expect(statusesFor({ ...q, paid_before: 200 }, none)).not.toContain('paid')
  })
})

describe('a line’s own discount in a stored body', () => {
  const body = (disc: unknown) => ({ layout: 'verticals', items: [{ id: 'l', vertical: 'food', name: 'a', desc: '', qty: 2, price: 50, disc }] })
  const defaults = readDefaults({})
  it('is read, and goes when the line is saved without one', () => {
    const b = openBody(body({ kind: 'amount', value: 30 }), defaults)
    if (b.kind !== 'vertical') throw new Error('not opened')
    expect(totalsOf(b.content).subtotal).toBe(70)
    const none = updateLine(b.content, 'l', { name: 'a', desc: '', qty: 2, price: 50 })
    expect(none.items[0]).not.toHaveProperty('disc')
    expect(totalsOf(none).subtotal).toBe(100)
  })
  it('one the screen cannot show is not opened for editing', () => {
    for (const d of [{ kind: 'amount', value: 101 }, { kind: 'pct', value: 101 }, { kind: 'pct' }, { kind: 'x', value: 1 }, 5, { kind: 'pct', value: 1.234 }])
      expect(openBody(body(d), defaults).kind).toBe('unreadable')
  })
})
