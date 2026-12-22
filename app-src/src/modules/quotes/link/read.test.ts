// readLink: the function's answer is read strictly — any field out of shape and the page opens nothing.
import { describe, expect, it } from 'vitest'
import { readLink } from './read'

/** an answer as quotes.link_view gives it (65_quotes_share.sql); every number is made up */
const answer = () => ({
  state: 'open',
  version: 2,
  published: '2027-01-03',
  validUntil: '2027-01-17',
  note: 'נוסף ציוד',
  doc: {
    number: 'LY-270103-001',
    issued: '2027-01-02',
    customer: 'לקוח בדיקה',
    contact: 'דנה',
    type: 'יום גיבוש',
    date: '2027-02-10',
    hours: '9:00-16:00',
    guests: '40',
    lines: [
      { id: 'f1', vertical: 'food', name: 'ארוחה', desc: '', qty: 40, price: 10 },
      { id: 'v1', vertical: 'venue', name: 'מתחם', desc: 'יום מלא', qty: 1, price: 100 },
    ],
    terms: 'תנאים',
    cancel: 'ביטול',
    showVat: true,
    totals: {
      layout: 'verticals',
      byVertical: { venue: 100, food: 400 },
      subtotal: 500, discount: 0, net: 500, vat: 90, total: 590, deposit: 177, balance: 413,
      vatRate: 0.18, discountPct: 0, depositPct: 30,
    },
  },
})

type Answer = ReturnType<typeof answer>

describe('readLink', () => {
  it('reads an answer into the page state, verticals in their order', () => {
    const r = readLink(answer())
    expect(r).not.toBeNull()
    const q = r!.state.quote
    expect(r!.isDemo).toBe(false)
    expect(r!.state.view).toBe('quote')
    expect(q.verticals.map((v) => v.key)).toEqual(['venue', 'food'])
    expect(q.verticals[0]).toMatchObject({ he: 'מקום', ar: 'المكان' })
    expect([q.hoursFrom, q.hoursTo]).toEqual(['09:00', '16:00'])
    expect(q.vat).toBe(0.18)
    expect(q.changeNote).toBe('נוסף ציוד')
    expect(r!.totals).toMatchObject({ total: 590, deposit: 177, byVertical: { venue: 100, food: 400 } })
    expect(q.date).toBe('2027-02-10')
  })

  it('an expired quote opens on the expired view', () => {
    expect(readLink({ ...answer(), state: 'expired' })!.state.view).toBe('expired')
  })

  it('a quote without VAT shows none, missing dates read as empty, free-text hours stay as written', () => {
    const a = answer()
    a.doc.showVat = false
    ;(a.doc as Record<string, unknown>).date = null
    ;(a.doc as Record<string, unknown>).issued = null
    ;(a as Record<string, unknown>).validUntil = null
    a.doc.hours = 'אחר הצהריים'
    a.note = ''
    const q = readLink(a)!.state.quote
    expect(q.vat).toBe(0)
    expect([q.date, q.issued, q.validUntil]).toEqual(['', '', ''])
    expect([q.hoursFrom, q.hoursTo]).toEqual(['אחר הצהריים', ''])
    expect(q.changeNote).toBeUndefined()
  })

  it('counts a text in characters as the database does: 150 emoji fit a 200-character name', () => {
    const a = answer()
    a.doc.lines[0].name = '🐟'.repeat(150)
    expect(readLink(a)).not.toBeNull()
    a.doc.lines[0].name = '🐟'.repeat(201)
    expect(readLink(a)).toBeNull()
  })

  const broken: [string, (a: Answer) => void][] = [
    ['an unknown state', (a) => { a.state = 'draft' }],
    ['version 0', (a) => { a.version = 0 }],
    ['a fractional version', (a) => { a.version = 1.5 }],
    ['no publish date', (a) => { (a as Record<string, unknown>).published = null }],
    ['a date not yyyy-mm-dd', (a) => { a.validUntil = '17/01/2027' }],
    ['an empty quote number', (a) => { a.doc.number = '' }],
    ['a customer name too long', (a) => { a.doc.customer = 'x'.repeat(301) }],
    ['a number as text', (a) => { (a.doc.lines[0] as Record<string, unknown>).price = '10' }],
    ['a negative quantity', (a) => { a.doc.lines[0].qty = -1 }],
    ['a line outside the verticals', (a) => { a.doc.lines[0].vertical = 'drinks' }],
    ['two lines with one id', (a) => { a.doc.lines[1].id = 'f1' }],
    ['a line with no id', (a) => { a.doc.lines[1].id = '' }],
    ['showVat not a boolean', (a) => { (a.doc as Record<string, unknown>).showVat = 'true' }],
    ['flat totals', (a) => { a.doc.totals.layout = 'flat' }],
    ['a total missing', (a) => { delete (a.doc.totals as Record<string, unknown>).deposit }],
    ['a vertical without its sum', (a) => { delete (a.doc.totals.byVertical as Record<string, unknown>).food }],
    ['lines not a list', (a) => { (a.doc as Record<string, unknown>).lines = {} }],
  ]
  it.each(broken)('opens nothing for %s', (_name, spoil) => {
    const a = answer()
    spoil(a)
    expect(readLink(a)).toBeNull()
  })

  it('opens nothing for an answer that is not an object', () => {
    for (const v of [null, 'x', 1, [], { state: 'open' }]) expect(readLink(v)).toBeNull()
  })
})
