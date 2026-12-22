// readLink: the function's answer is read strictly — any field out of shape and the page opens nothing.
import { describe, expect, it } from 'vitest'
import { readLink, readTalk } from './read'

/** an answer as quotes.link_view gives it (65_quotes_share.sql, its conversation 66_quotes_comments.sql); every number is made up */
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
  talk: {
    threads: [
      { anchor: 'line:f1', msgs: [
        { seq: 3, who: 'you', name: 'דנה', text: 'אפשר צמחוני?', isNew: false },
        { seq: 5, who: 'us', name: null, text: 'כן, בלי תוספת', isNew: true },
      ] },
      { anchor: 'general', msgs: [{ seq: 4, who: 'you', name: 'דנה', text: 'תודה', isNew: false }] },
    ] as { anchor: string; msgs: Record<string, unknown>[] }[],
    requests: [{ field: 'guests', a: '45', b: '' }] as Record<string, unknown>[],
    changed: false,
    canRequest: true,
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

  it('reads the conversation: threads under their line or general, requests by detail', () => {
    const s = readLink(answer())!.state
    expect(Object.keys(s.threads).sort()).toEqual(['f1', 'general'])
    expect(s.threads.f1.map((m) => [m.who, m.name, m.isNew])).toEqual([['you', 'דנה', false], ['us', undefined, true]])
    expect(s.requests).toEqual({ guests: { a: '45', b: '' } })
    expect([s.changed, s.canRequest]).toEqual([false, true])
  })

  const brokenTalk: [string, (a: Answer) => void][] = [
    ['no conversation', (a) => { delete (a as Record<string, unknown>).talk }],
    ['an anchor of another kind', (a) => { a.talk.threads[0].anchor = 'section:x' }],
    ['one thread twice', (a) => { a.talk.threads[1].anchor = 'line:f1' }],
    ['an empty thread', (a) => { a.talk.threads[1].msgs = [] }],
    ['a reply with a name', (a) => { a.talk.threads[0].msgs[1].name = 'x' }],
    ['a customer message with no name', (a) => { a.talk.threads[0].msgs[0].name = null }],
    ['a message too long', (a) => { a.talk.threads[0].msgs[0].text = 'x'.repeat(2001) }],
    ['a writer of a third kind', (a) => { a.talk.threads[0].msgs[0].who = 'them' }],
    ['a request for an unknown detail', (a) => { a.talk.requests[0].field = 'phone' }],
    ['one detail asked twice', (a) => { a.talk.requests.push({ field: 'guests', a: '50', b: '' }) }],
    ['canRequest not a boolean', (a) => { (a.talk as Record<string, unknown>).canRequest = 'yes' }],
  ]
  it.each(brokenTalk)('opens nothing for %s', (_name, spoil) => {
    const a = answer()
    spoil(a)
    expect(readLink(a)).toBeNull()
  })

  it('reads a write\'s answer on its own, and refuses one out of shape', () => {
    expect(readTalk(answer().talk)?.requests.guests).toEqual({ a: '45', b: '' })
    expect(readTalk({ threads: [], requests: [], changed: false })).toBeNull()
  })

  it('opens nothing for an answer that is not an object', () => {
    for (const v of [null, 'x', 1, [], { state: 'open' }]) expect(readLink(v)).toBeNull()
  })
})
