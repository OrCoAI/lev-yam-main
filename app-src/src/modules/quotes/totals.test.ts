// The owner screens show totals before the database stores them, so the two must agree to the
// agora. The vectors live once, in supabase/tests/rls_matrix.sql, in its dollar-quoted block
// tagged `vectors`: the matrix holds quotes.compute_totals to them, this file holds the owner
// mirror and the customer page's computeTotals to them.
import { describe, expect, it } from 'vitest'
import { computeTotals } from './link/totals'
import type { LineDisc, Totals } from './link/totals'
import { contentTotals, num } from './totals'

interface Vector {
  name: string
  content: Record<string, unknown>
  expect: ReturnType<typeof contentTotals>
}

const files = import.meta.glob<string>('../../../../supabase/tests/rls_matrix.sql', { query: '?raw', import: 'default', eager: true })
const matrix = Object.values(files)[0] ?? ''
const block = matrix.split('$vectors$')
const VECTORS: Vector[] = JSON.parse(block[1])

describe('the shared vectors', () => {
  it('are found in the RLS matrix, once', () => {
    expect(block).toHaveLength(3)
    expect(VECTORS.length).toBeGreaterThanOrEqual(10)
  })

  it.each(VECTORS.map((v) => [v.name, v] as const))('%s', (_name, v) => {
    expect(contentTotals(v.content)).toEqual(v.expect)
  })

  it('the customer page agrees on every verticals vector', () => {
    const vertical = VECTORS.filter((v) => v.content.layout === 'verticals')
    expect(vertical.length).toBeGreaterThan(0)
    for (const v of vertical) {
      const items = v.content.items as { vertical?: unknown; qty: string | number; price: string | number; disc?: LineDisc | null }[]
      const tweaks = v.content.tweaks as { showVat?: boolean }
      const t = computeTotals({
        verticals: items.map((i) => ({
          key: typeof i.vertical === 'string' ? i.vertical : '',
          lines: [{ qty: Number(i.qty), price: Number(i.price), ...(i.disc ? { disc: i.disc } : {}) }],
        })),
        discountPct: Number(v.content.discountPct ?? 0),
        vatRate: tweaks.showVat === false ? 0 : Number(v.content.vatRate),
        depositPct: Number(v.content.depositPct),
      })
      const pick = (o: Totals | NonNullable<Vector['expect']>) => ({
        subtotal: o.subtotal, discount: o.discount, vat: o.vat, total: o.total,
        deposit: o.deposit, balance: o.balance, byVertical: o.byVertical,
      })
      expect(pick(t)).toEqual(pick(v.expect!))
    }
  })
})

describe('a line’s own discount', () => {
  const total = (layout: string | undefined, disc: unknown) => contentTotals({ layout, items: [{ vertical: 'food', qty: 1, price: 100, disc }], vatRate: 0 })
  it('is refused, as the database refuses it, when it is not one or takes more than the line', () => {
    for (const layout of ['verticals', undefined])
      for (const d of [5, 'x', {}, { kind: 'pct' }, { kind: 'pct', value: 101 }, { kind: 'amount', value: 100.01 }, { kind: 'pct', value: -1 }, { kind: 'pct', value: 1, more: 1 }, { kind: 'pct', value: 1.234 }])
        expect(() => total(layout, d)).toThrow()
    expect(total('verticals', null)?.total).toBe(100)
    expect(total(undefined, { kind: 'amount', value: 100 })?.total).toBe(0)
  })
})

describe('num — the old quote page parser', () => {
  const n = (v: unknown) => {
    const d = num(v)
    return Number(d.n) / 10 ** d.s
  }
  it('reads the leading number after dropping everything but digits, "." and "-"', () => {
    expect(n('1,000.5 ₪')).toBe(1000.5)
    expect(n('1.5.2')).toBe(1.5)
    expect(n('5-3')).toBe(5)
    expect(n('.5')).toBe(0.5)
    expect(n('-2')).toBe(-2)
    expect(n(0.18)).toBe(0.18)
  })
  it('anything unreadable is 0', () => {
    for (const v of ['', '-', 'abc', null, undefined, true, {}]) expect(n(v)).toBe(0)
  })
})
