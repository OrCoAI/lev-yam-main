// readLink: the function's answer is read strictly — any field out of shape and the page opens nothing.
import { describe, expect, it } from 'vitest'
import { readLink, readMore } from './read'

/** an answer as quotes.link_view gives it (65_quotes_share.sql, its conversation 66_quotes_comments.sql, its agreement
 *  67_quotes_agreement.sql); every number is made up */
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
  agreement: { us: true, you: false, canApprove: true },
  contract: null as null | Record<string, unknown>,
  payment: null as null | Record<string, unknown>,
})

/** the payment as the link carries it once signed: the deposit due, unless told otherwise */
const payment = (over: Record<string, unknown> = {}) => ({ deposit: 177, depositDue: '2026-12-30', got: 0, left: 590, ...over })

/** the contract the link carries once both sides agreed */
const contract = () => ({
  company: 'חברה בע״מ',
  customer: 'לקוח בדיקה',
  signer: 'החותם',
  declaration: 'קראתי והבנתי.',
  clauses: [
    { id: 'k1', title: 'מטרת ההסכם', text: 'הסכם זה מסדיר…' },
    { id: 'k2', title: 'תשלום', text: 'כמפורט בעיקרי ההסכם.' },
  ] as Record<string, unknown>[],
  facts: [
    { label: 'שם הלקוח', value: 'לקוח בדיקה', note: '' },
    { label: 'זמן חסד לפינוי', value: '30 דקות', note: '' },
  ] as Record<string, unknown>[],
  hash: 'ab'.repeat(32),
  signed: null as Record<string, unknown> | null,
})

/** a signing on the link as the function answers it (68_quotes_signing.sql's link_contract) */
const signedOnLink = () => ({
  name: 'דנה לוי',
  d: '23.12.2026',
  t: '14:05',
  method: 'link',
  strokes: [{ aspect: 2.5, pts: [0.1, 0.2, 0.3, 0.4, 0.5, 0.6] }] as Record<string, unknown>[],
  us: 'data:image/png;base64,iVBORw0KGgo=' as string | null,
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

  it('a line keeps its own discount, never above the line', () => {
    const a = answer()
    const line = a.doc.lines[0] as Record<string, unknown>
    line.disc = { kind: 'pct', value: 10 }
    expect(readLink(a)!.state.quote.verticals.flatMap((v) => v.lines).filter((l) => l.disc)).toEqual([expect.objectContaining({ disc: { kind: 'pct', value: 10 } })])
    for (const d of [null, 1, { kind: 'x', value: 1 }, { kind: 'pct', value: 101 }, { kind: 'amount', value: 1e9 }, { kind: 'pct', value: '1' }]) {
      line.disc = d
      expect(readLink(a)).toBeNull()
    }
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

  it('reads the conversation: threads under their full anchor, requests by detail', () => {
    const s = readLink(answer())!.state
    expect(Object.keys(s.threads).sort()).toEqual(['general', 'line:f1'])
    expect(s.threads['line:f1'].map((m) => [m.who, m.name, m.isNew])).toEqual([['you', 'דנה', false], ['us', undefined, true]])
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

  it('reads the agreement, and opens on the quote until there is a contract', () => {
    const s = readLink(answer())!.state
    expect(s.agreement).toEqual({ us: true, you: false, canApprove: true })
    expect([s.view, s.quote.clauses, s.quote.keyFacts]).toEqual(['quote', [], []])
  })

  it('once both agreed it opens on the contract, its clauses and key facts as sent', () => {
    const a = answer()
    a.agreement = { us: true, you: true, canApprove: false }
    a.contract = contract()
    a.talk.threads.push({ anchor: 'clause:k2', msgs: [{ seq: 6, who: 'you', name: 'דנה', text: 'מתי?', isNew: false }] })
    const s = readLink(a)!.state
    expect(s.view).toBe('contract')
    expect(s.quote.clauses.map((c) => [c.id, c.t])).toEqual([['k1', 'מטרת ההסכם'], ['k2', 'תשלום']])
    expect(s.quote.keyFacts[1]).toEqual({ label: 'זמן חסד לפינוי', value: '30 דקות', note: '' })
    expect(Object.keys(s.threads)).toContain('clause:k2')
    expect([s.quote.contractHash, s.signed]).toEqual(['ab'.repeat(32), null])
    expect([s.quote.parties, s.quote.declaration]).toEqual([{ company: 'חברה בע״מ', customer: 'לקוח בדיקה', signer: 'החותם' }, 'קראתי והבנתי.'])
  })

  it('once signed it opens on the signed view, with the signing as the function sent it', () => {
    const a = answer()
    a.agreement = { us: true, you: true, canApprove: false }
    a.contract = { ...contract(), signed: signedOnLink() }
    a.payment = payment()
    const s = readLink(a)!.state
    expect(s.view).toBe('signed')
    expect(s.signed).toEqual({ ...signedOnLink(), strokes: [{ aspect: 2.5, pts: [0.1, 0.2, 0.3, 0.4, 0.5, 0.6] }] })
  })

  it('reads a paper signing: no strokes, no Lev Yam signature, and maybe no time', () => {
    const a = answer()
    a.contract = { ...contract(), signed: { ...signedOnLink(), method: 'paper', strokes: null, us: null, t: '' } }
    a.payment = payment()
    expect(readLink(a)!.state.signed).toMatchObject({ method: 'paper', strokes: null, us: null, t: '' })
    a.contract = { ...contract(), signed: { ...signedOnLink(), method: 'owner', strokes: null } }
    expect(readLink(a)!.state.signed).toMatchObject({ method: 'owner', strokes: null })
  })

  it('once signed, the payment decides the view: deposit due, balance left, all paid', () => {
    const view = (over: Record<string, unknown>) => {
      const a = answer()
      a.contract = { ...contract(), signed: signedOnLink() }
      a.payment = payment(over)
      return readLink(a)!.state
    }
    expect(view({}).view).toBe('signed')
    expect(view({}).payment).toEqual({ deposit: 177, depositDue: '30.12.2026', got: 0, left: 590, total: null, update: null, extra: false })
    // an update agreed since: the total as it stands, and its day
    expect(view({ total: 700, update: { d: '02.01.2027', guests: '45' }, extra: true }).payment).toMatchObject({ total: 700, update: { d: '02.01.2027', guests: '45' }, extra: true })
    expect(view({ deposit: 100, got: 100, left: 490 }).view).toBe('deposit')
    expect(view({ got: 590, left: 0 }).view).toBe('paid')
    // no deposit in the quote: straight to the one payment
    expect(view({ deposit: 0, depositDue: null }).view).toBe('deposit')
  })

  const signedWith = (a: Answer, pay: Record<string, unknown> | null) => {
    a.contract = { ...contract(), signed: signedOnLink() }
    a.payment = pay
  }
  const brokenMore: [string, (a: Answer) => void][] = [
    ['no agreement', (a) => { delete (a as Record<string, unknown>).agreement }],
    ['an agreement flag not a boolean', (a) => { (a.agreement as Record<string, unknown>).you = 1 }],
    ['no contract key at all', (a) => { delete (a as Record<string, unknown>).contract }],
    ['a signed contract without its payment', (a) => signedWith(a, null)],
    ['a payment before the signing', (a) => { a.contract = contract(); a.payment = payment() }],
    ['an amount left below zero', (a) => signedWith(a, payment({ left: -1 }))],
    ['an amount received as text', (a) => signedWith(a, payment({ got: '0' }))],
    ['a due date out of shape', (a) => signedWith(a, payment({ depositDue: '30.12.2026' }))],
    ['an update with no day', (a) => signedWith(a, payment({ update: { guests: '45' } }))],
    ['no payment key at all', (a) => { delete (a as Record<string, unknown>).payment }],
    ['a contract with no clauses', (a) => { a.contract = { ...contract(), clauses: [] } }],
    ['two clauses with one id', (a) => { const c = contract(); c.clauses[1].id = 'k1'; a.contract = c }],
    ['a clause id out of shape', (a) => { const c = contract(); c.clauses[0].id = 'K 1'; a.contract = c }],
    ['a clause too long', (a) => { const c = contract(); c.clauses[0].text = 'x'.repeat(8001); a.contract = c }],
    ['a fact with no note', (a) => { const c = contract(); delete c.facts[0].note; a.contract = c }],
    ['facts not a list', (a) => { a.contract = { ...contract(), facts: {} as Record<string, unknown>[] } }],
    ['a contract without its declaration', (a) => { const c: Record<string, unknown> = contract(); delete c.declaration; a.contract = c }],
    ['a declaration too long', (a) => { a.contract = { ...contract(), declaration: 'x'.repeat(2001) } }],
    ['a contract without its hash', (a) => { a.contract = { ...contract(), hash: undefined as unknown as string } }],
    ['a hash out of shape', (a) => { a.contract = { ...contract(), hash: 'AB'.repeat(32) } }],
    ['a signing of an unknown kind', (a) => { a.payment = payment(); a.contract = { ...contract(), signed: { ...signedOnLink(), method: 'fax' } } }],
    ['a signing day out of shape', (a) => { a.payment = payment(); a.contract = { ...contract(), signed: { ...signedOnLink(), d: '2026-12-23' } } }],
    ['a point off the pad', (a) => { a.payment = payment(); a.contract = { ...contract(), signed: { ...signedOnLink(), strokes: [{ aspect: 2, pts: [0.1, 1.2] }] } } }],
    ['a stroke with an odd count', (a) => { a.payment = payment(); a.contract = { ...contract(), signed: { ...signedOnLink(), strokes: [{ aspect: 2, pts: [0.1, 0.2, 0.3] }] } } }],
    ['a signature of a single tap', (a) => { a.payment = payment(); a.contract = { ...contract(), signed: { ...signedOnLink(), strokes: [{ aspect: 2, pts: [0.1, 0.2, 0.3, 0.4] }] } } }],
    ['strokes past the cap', (a) => { a.payment = payment(); a.contract = { ...contract(), signed: { ...signedOnLink(), strokes: [{ aspect: 2, pts: Array(4002).fill(0.5) }] } } }],
    ['Lev Yam\'s signature as an address', (a) => { a.payment = payment(); a.contract = { ...contract(), signed: { ...signedOnLink(), us: 'https://example.com/s.png' } } }],
    ['Lev Yam\'s signature as another picture', (a) => { a.payment = payment(); a.contract = { ...contract(), signed: { ...signedOnLink(), us: 'data:image/svg+xml;base64,PHN2Zz4=' } } }],
  ]
  it.each(brokenMore)('opens nothing for %s', (_name, spoil) => {
    const a = answer()
    spoil(a)
    expect(readLink(a)).toBeNull()
  })

  it('reads a write\'s answer on its own, with what it says of the agreement and the contract, and refuses one out of shape', () => {
    const talk = answer().talk
    expect(readMore({ talk })?.talk.requests.guests).toEqual({ a: '45', b: '' })
    expect(readMore({ talk })).not.toHaveProperty('deal')
    const more = readMore({ talk, agreement: { us: true, you: true, canApprove: false }, contract: contract(), payment: null })
    expect(more?.agreement).toEqual({ us: true, you: true, canApprove: false })
    expect(more?.deal?.contract?.clauses).toHaveLength(2)
    expect(readMore({ talk, contract: null, payment: null })?.deal?.contract).toBeNull()
    expect(readMore({ talk: { threads: [], requests: [], changed: false } })).toBeNull()
    expect(readMore({ talk, agreement: {} })).toBeNull()
  })

  it('opens nothing for an answer that is not an object', () => {
    for (const v of [null, 'x', 1, [], { state: 'open' }]) expect(readLink(v)).toBeNull()
  })
})
