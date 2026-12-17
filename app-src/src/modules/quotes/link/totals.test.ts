// The customer sees these numbers and agrees to them — the page's totals must be exact and
// must add up: deposit + balance = total, subtotal − discount + VAT = total.
import { describe, expect, it } from 'vitest'
import { DEMO_QUOTE } from './demo'
import { computeTotals, lineTotal, VAT_RATE } from './totals'

const agorot = (n: number) => Math.round(n * 100)

const one = (qty: number, price: number) => [{ key: 'venue', lines: [{ qty, price }] }]

describe('computeTotals', () => {
  it('no discount: net equals the subtotal and the discount is 0', () => {
    const t = computeTotals({ verticals: one(1, 1000), discountPct: 0, vatRate: VAT_RATE, depositPct: 30 })
    expect(t).toEqual({
      byVertical: { venue: 1000 },
      subtotal: 1000,
      discount: 0,
      net: 1000,
      vat: 180,
      total: 1180,
      deposit: 354,
      balance: 826,
    })
  })

  it('a discount comes off the subtotal before VAT', () => {
    const t = computeTotals({
      verticals: [
        { key: 'venue', lines: [{ qty: 1, price: 1000 }, { qty: 1, price: 1000 }] },
        { key: 'food', lines: [{ qty: 40, price: 10 }, { qty: 40, price: 40 }] },
        { key: 'content', lines: [{ qty: 1, price: 1000 }] },
      ],
      discountPct: 10,
      vatRate: VAT_RATE,
      depositPct: 30,
    })
    expect(t.byVertical).toEqual({ venue: 2000, food: 2000, content: 1000 })
    expect(t.subtotal).toBe(5000)
    expect(t.discount).toBe(500)
    expect(t.net).toBe(4500)
    expect(t.vat).toBe(810)
    expect(t.total).toBe(5310)
    expect(t.deposit).toBe(1593)
    expect(t.balance).toBe(3717)
  })

  it('VAT off: the total is the net', () => {
    const t = computeTotals({ verticals: one(2, 500), discountPct: 10, vatRate: 0, depositPct: 50 })
    expect(t.net).toBe(900)
    expect(t.vat).toBe(0)
    expect(t.total).toBe(900)
    expect(t.deposit).toBe(450)
    expect(t.balance).toBe(450)
  })

  it('rounds each amount to the agora and still adds up', () => {
    // 3 × 33.33 = 99.99; 7% off = 6.9993 → 7.00; net 92.99; VAT 16.7382 → 16.74; total 109.73
    const t = computeTotals({ verticals: one(3, 33.33), discountPct: 7, vatRate: VAT_RATE, depositPct: 30 })
    expect(t.subtotal).toBe(99.99)
    expect(t.discount).toBe(7)
    expect(t.net).toBe(92.99)
    expect(t.vat).toBe(16.74)
    expect(t.total).toBe(109.73)
    expect(t.deposit).toBe(32.92) // 32.919 → 32.92
    expect(t.balance).toBe(76.81)
    expect(agorot(t.deposit) + agorot(t.balance)).toBe(agorot(t.total))
  })

  it('VAT rounds a true half up, whatever the float says', () => {
    // 854.25 × 0.18 = 153.765 exactly, which a float multiplication lands just under
    expect(computeTotals({ verticals: one(1, 854.25), discountPct: 0, vatRate: VAT_RATE, depositPct: 0 }).vat).toBe(153.77)
    // 13.25 × 0.18 = 2.385
    expect(computeTotals({ verticals: one(1, 13.25), discountPct: 0, vatRate: VAT_RATE, depositPct: 0 }).vat).toBe(2.39)
  })

  it('the deposit is rounded to the agora, as the events spine plans it', () => {
    const t = computeTotals({ verticals: one(1, 1005), discountPct: 0, vatRate: 0, depositPct: 30 })
    expect(t.total).toBe(1005)
    expect(t.deposit).toBe(301.5)
    expect(t.balance).toBe(703.5)
    expect(agorot(t.deposit) + agorot(t.balance)).toBe(agorot(t.total))
  })

  it('carries no binary float noise (0.1 + 0.2)', () => {
    const t = computeTotals({
      verticals: [{ key: 'food', lines: [{ qty: 1, price: 0.1 }, { qty: 1, price: 0.2 }] }],
      discountPct: 0,
      vatRate: 0,
      depositPct: 0,
    })
    expect(t.subtotal).toBe(0.3)
    expect(t.total).toBe(0.3)
    expect(t.deposit).toBe(0)
    expect(t.balance).toBe(0.3)
  })

  it('an empty quote is all zeros', () => {
    const t = computeTotals({ verticals: [], discountPct: 10, vatRate: VAT_RATE, depositPct: 30 })
    expect(t).toEqual({ byVertical: {}, subtotal: 0, discount: 0, net: 0, vat: 0, total: 0, deposit: 0, balance: 0 })
  })

  it('lineTotal is quantity × unit price', () => {
    expect(lineTotal({ qty: 40, price: 10 })).toBe(400)
    expect(lineTotal({ qty: 3, price: 33.33 })).toBe(99.99)
  })
})

describe('the demo quote', () => {
  it('is plainly made up: round unit prices and a round subtotal', () => {
    const prices = DEMO_QUOTE.verticals.flatMap((v) => v.lines.map((l) => l.price))
    for (const p of prices) expect(p % 10).toBe(0)
    const t = computeTotals({
      verticals: DEMO_QUOTE.verticals,
      discountPct: DEMO_QUOTE.discountPct,
      vatRate: DEMO_QUOTE.vat,
      depositPct: DEMO_QUOTE.depositPct,
    })
    expect(t.subtotal).toBe(5000)
    expect(t.total).toBe(5310)
    expect(t.deposit).toBe(1593)
    expect(t.balance).toBe(3717)
    expect(agorot(t.deposit) + agorot(t.balance)).toBe(agorot(t.total))
  })
})
