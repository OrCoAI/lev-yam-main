// The money math of a quote built from verticals — the one TypeScript copy of the rule the
// database applies (quotes.compute_totals, supabase/schema/62_quotes_catalog.sql). The customer
// page calls computeTotals; the owner screens' content mirror (../totals.ts) builds on the same
// core. Both are held to the vectors in supabase/tests/rls_matrix.sql (../totals.test.ts).
//
// The math is exact: every number is a decimal — an integer over a power of ten, in BigInt — so
// no binary-float error can tip a half the wrong way. Every amount is rounded half up (as JS
// Math.round, negatives included) to the agora where it is born: a line, the discount, the VAT,
// the deposit. The deposit is the total × its percent — the rule the events spine plans payments
// by (`40_events.sql`: round(final_price * deposit_pct / 100, 2)) — and the balance is what is
// left, so deposit + balance equals the total to the agora.

/** n / 10^s */
export interface Dec {
  n: bigint
  s: number
}

const pow10 = (k: number): bigint => 10n ** BigInt(k)
export const ZERO: Dec = { n: 0n, s: 0 }

const scaleTo = (a: Dec, s: number): bigint => a.n * pow10(s - a.s)
export const add = (a: Dec, b: Dec): Dec => {
  const s = Math.max(a.s, b.s)
  return { n: scaleTo(a, s) + scaleTo(b, s), s }
}
export const sub = (a: Dec, b: Dec): Dec => add(a, { n: -b.n, s: b.s })
export const mul = (a: Dec, b: Dec): Dec => ({ n: a.n * b.n, s: a.s + b.s })
/** × 10^k */
export const shift = (a: Dec, k: number): Dec => (k >= 0 ? { n: a.n * pow10(k), s: a.s } : { n: a.n, s: a.s - k })

const floorDiv = (a: bigint, b: bigint): bigint => {
  const q = a / b
  return a % b !== 0n && a < 0n !== b < 0n ? q - 1n : q
}

/** half up (floor(x + ½)) to `places` decimals */
export const roundHalfUp = (a: Dec, places: number): Dec => {
  if (a.s <= places) return a
  const f = pow10(a.s - places)
  return { n: floorDiv(2n * a.n + f, 2n * f), s: places }
}

export const toNumber = (a: Dec): number => Number(a.n) / Number(pow10(a.s))

/** the leading number of a string ("-12.5abc" → -12.5), else 0 */
export const parseDec = (text: string): Dec => {
  const m = text.match(/^-?(?:\d+\.?\d*|\.\d+)/)
  if (!m) return ZERO
  const neg = m[0].startsWith('-')
  const [int, frac = ''] = (neg ? m[0].slice(1) : m[0]).split('.')
  const n = BigInt((int || '0') + frac)
  return { n: neg ? -n : n, s: frac.length }
}

/**
 * A finite JS number as the decimal it prints as — 0.1 is 1/10, not the nearest double — with
 * an exponent form read as Postgres reads the same jsonb number (1e-7 is 0.0000001).
 */
export function fromNumber(x: number): Dec {
  if (!Number.isFinite(x)) return ZERO
  const [mantissa, exp = '0'] = String(x).split('e')
  return shift(parseDec(mantissa), Number(exp))
}

/** The rates at the precision quotes.quotes stores them: percents to hundredths, VAT to thousandths. */
export const storedRates = (discountPct: Dec, vatRate: Dec, depositPct: Dec) => ({
  discountPct: roundHalfUp(discountPct, 2),
  vatRate: roundHalfUp(vatRate, 3),
  depositPct: roundHalfUp(depositPct, 2),
})

/** `pct` percent of an amount in agorot, to the agora */
const percentOf = (agorot: Dec, pct: Dec): Dec => roundHalfUp(shift(mul(agorot, pct), -2), 0)

/** A line's own discount (ADR 0100): a percent of the line, or an amount taken off it. */
export interface LineDisc {
  kind: 'pct' | 'amount'
  value: number
}
export interface DecDisc {
  kind: LineDisc['kind']
  value: Dec
}
/** What a line's discount takes off `gross`, both in shekels and exact (quotes.line_off). */
export const lineOff = (d: DecDisc | null, gross: Dec): Dec =>
  d === null ? ZERO : d.kind === 'pct' ? shift(mul(gross, d.value), -2) : d.value

export interface VerticalLine {
  key: string
  qty: Dec
  price: Dec
  disc: DecDisc | null
}

/** A line of a vertical quote, in agorot: before its own discount, and after it. */
export function lineAgorot(l: Omit<VerticalLine, 'key'>): { gross: Dec; net: Dec } {
  const gross = roundHalfUp(mul(l.qty, roundHalfUp(shift(l.price, 2), 0)), 0)
  return { gross, net: sub(gross, roundHalfUp(shift(lineOff(l.disc, shift(gross, -2)), 2), 0)) }
}

/** The verticals rule, in agorot: every input as a decimal, every output in whole agorot. */
export function verticalTotalsAgorot(lines: readonly VerticalLine[], discount_: Dec, vat_: Dec, deposit_: Dec) {
  const { discountPct, vatRate, depositPct } = storedRates(discount_, vat_, deposit_)
  // no prototype: a line whose vertical is "constructor" must not read an inherited value
  const byVertical: Record<string, Dec> = Object.create(null)
  let subtotal = ZERO
  for (const l of lines) {
    const line = lineAgorot(l).net
    byVertical[l.key] = add(byVertical[l.key] ?? ZERO, line)
    subtotal = add(subtotal, line)
  }
  const discount = percentOf(subtotal, discountPct)
  const net = sub(subtotal, discount)
  const vat = roundHalfUp(mul(net, vatRate), 0)
  const total = add(net, vat)
  const deposit = percentOf(total, depositPct)
  return { byVertical, subtotal, discount, net, vat, total, deposit, balance: sub(total, deposit) }
}

/** agorot → shekels, as a number */
export const shekels = (agorot: Dec): number => toNumber(shift(agorot, -2))

interface TotalsLine {
  qty: number
  price: number
  disc?: LineDisc
}
const decLine = (l: TotalsLine) => ({
  qty: fromNumber(l.qty),
  price: fromNumber(l.price),
  disc: l.disc ? { kind: l.disc.kind, value: fromNumber(l.disc.value) } : null,
})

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

/** What a line comes to, after its own discount. */
export const lineTotal = (line: TotalsLine): number => shekels(lineAgorot(decLine(line)).net)
/** ...and before it. */
export const lineGross = (line: TotalsLine): number => shekels(lineAgorot(decLine(line)).gross)

export function computeTotals(input: TotalsInput): Totals {
  const lines = input.verticals.flatMap((v) =>
    v.lines.map((l) => ({ key: v.key, ...decLine(l) })),
  )
  const t = verticalTotalsAgorot(lines, fromNumber(input.discountPct), fromNumber(input.vatRate), fromNumber(input.depositPct))
  const byVertical: Record<string, number> = Object.create(null)
  for (const v of input.verticals) byVertical[v.key] = shekels(t.byVertical[v.key] ?? ZERO)
  return {
    byVertical,
    subtotal: shekels(t.subtotal),
    discount: shekels(t.discount),
    net: shekels(t.net),
    vat: shekels(t.vat),
    total: shekels(t.total),
    deposit: shekels(t.deposit),
    balance: shekels(t.balance),
  }
}
