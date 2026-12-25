import { describe, expect, it } from 'vitest'
import { amended, amendLines, followGuests, linePatch } from './amend'
import { contentTotals } from './totals'

const vertical = { layout: 'verticals', vatRate: 0, items: [
  { id: 'a', vertical: 'food', name: 'ארוחה', desc: 'לאדם', qty: 40, price: 10, disc: { kind: 'pct', value: 10 } },
  { id: 'b', vertical: 'venue', name: 'מתחם', desc: '', qty: 1, price: 100 },
] }
const old = { items: [{ id: 'x', desc: 'מתחם', qty: '1', price: '1,000.555 ליום' }], tweaks: { showVat: false } }

describe('the lines an update opens on', () => {
  it('are the same for both layouts, an old one by its description and its leading number', () => {
    expect(amendLines(vertical)[0]).toEqual({ name: 'ארוחה', qty: '40', price: '10', disc: '10', discKind: 'pct' })
    expect(amendLines(old)).toEqual([{ name: 'מתחם', qty: '1', price: '1000.555', disc: '', discKind: 'pct' }])
    expect(amendLines({})).toEqual([])
  })
  it('a quantity that was the participants follows them, any other stands', () => {
    const [meal, venue] = amendLines(vertical)
    expect([followGuests(meal, '40', '35'), followGuests(venue, '40', '35')]).toEqual(['35', '1'])
    // not known before, or not a number yet: nothing moves
    expect([followGuests(meal, '30–40', '35'), followGuests(meal, '40', '')]).toEqual(['40', '40'])
  })
})

describe('what an update names of a line', () => {
  const [meal, venue] = amendLines(vertical)
  it('is only what changed', () => {
    expect(linePatch(meal, meal)).toEqual({})
    expect(linePatch(meal, { ...meal, qty: '35' })).toEqual({ qty: 35 })
    expect(linePatch(venue, { ...venue, price: '1,250.5' })).toEqual({ price: 1250.5 })
    expect(linePatch(venue, { ...venue, disc: '20', discKind: 'amount' })).toEqual({ disc: { kind: 'amount', value: 20 } })
    expect(linePatch(meal, { ...meal, discKind: 'amount' })).toEqual({ disc: { kind: 'amount', value: 10 } })
    // the kind alone, with no discount before or now, is no change; an emptied one takes it off
    expect(linePatch(venue, { ...venue, discKind: 'amount' })).toEqual({})
    for (const disc of ['', '0']) expect(linePatch(meal, { ...meal, disc })).toEqual({ disc: null })
  })
  it('or which number cannot be read; one that was not touched is not judged', () => {
    expect(linePatch(venue, { ...venue, qty: 'x', disc: '101' })).toEqual({ bad: { qty: true, price: false, disc: true } })
    const [l] = amendLines(old)
    expect(linePatch(l, { ...l, qty: '2' })).toEqual({ qty: 2 })
  })
})

it('the body it makes keeps what was not touched, and comes to the new total', () => {
  const next = amended(vertical, [{ qty: 30, disc: null }, {}])
  expect((next.items as unknown[])[0]).toEqual({ id: 'a', vertical: 'food', name: 'ארוחה', desc: 'לאדם', qty: 30, price: 10 })
  expect([contentTotals(vertical)?.total, contentTotals(next)?.total]).toEqual([460, 400])
  expect(amended(old, [{ qty: 2 }]).items).toEqual([{ id: 'x', desc: 'מתחם', qty: 2, price: '1,000.555 ליום' }])
})
