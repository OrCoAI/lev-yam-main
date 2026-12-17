// The money math of a quote built from verticals — a pure function, so the page and its tests
// agree. The database function the plan's PR 2 adds will be held to the same test vectors.
//
// Rounding rule: the math runs in whole agorot, so no binary-float drift can tip a half the wrong
// way. Every derived amount is rounded half-up to the agora at the step where it is born. The
// deposit is the total × its percent, rounded to the agora — the rule the events spine plans
// payments by (`supabase/schema/40_events.sql`: round(final_price * deposit_pct / 100, 2)) — and
// the balance is what is left, so deposit + balance equals the total to the agora.

interface TotalsLine {
  qty: number
  price: number
}

interface TotalsInput {
  verticals: ReadonlyArray<{ key: string; lines: ReadonlyArray<TotalsLine> }>
  /** discount on the subtotal, in percent (0 = none) */
  discountPct: number
  /** VAT rate as a fraction (0.18); 0 = VAT off */
  vatRate: number
  /** deposit as a percent of the total */
  depositPct: number
}

export interface Totals {
  /** sum of each vertical's lines, by vertical key */
  byVertical: Record<string, number>
  subtotal: number
  discount: number
  /** subtotal less the discount, before VAT */
  net: number
  vat: number
  total: number
  deposit: number
  balance: number
}

export const VAT_RATE = 0.18

/** shekels → whole agorot */
const toAgorot = (n: number): number => Math.round((n + Number.EPSILON) * 100)

/**
 * `percent`% of an amount in agorot, rounded half-up. The percent is carried as a whole number of
 * hundredths, so the product is an exact integer and the one division lands exactly on a half
 * when the true value is one.
 */
const percentOf = (agorot: number, percent: number): number => Math.round((agorot * Math.round((percent || 0) * 100)) / 10000)

const lineAgorot = (line: TotalsLine): number => Math.round(line.qty * toAgorot(line.price))

export function lineTotal(line: TotalsLine): number {
  return lineAgorot(line) / 100
}

export function computeTotals(input: TotalsInput): Totals {
  const byVertical: Record<string, number> = {}
  let subtotal = 0
  for (const v of input.verticals) {
    const sum = v.lines.reduce((acc, l) => acc + lineAgorot(l), 0)
    byVertical[v.key] = (byVertical[v.key] ?? 0) + sum
    subtotal += sum
  }
  const discount = percentOf(subtotal, input.discountPct)
  const net = subtotal - discount
  const vat = percentOf(net, (input.vatRate || 0) * 100)
  const total = net + vat
  const deposit = percentOf(total, input.depositPct)
  const balance = total - deposit
  for (const key of Object.keys(byVertical)) byVertical[key] /= 100
  return {
    byVertical,
    subtotal: subtotal / 100,
    discount: discount / 100,
    net: net / 100,
    vat: vat / 100,
    total: total / 100,
    deposit: deposit / 100,
    balance: balance / 100,
  }
}
