// The owner screens' mirror of quotes.compute_totals (supabase/schema/62_quotes_catalog.sql):
// a quote body (quotes.quotes.content) in, its totals out. The database computes what is stored;
// this shows the same numbers while the owner types. The verticals rule and the exact decimal
// arithmetic live once, in link/totals.ts, shared with the customer page; this file adds the
// parsing of a stored body and the old flat quotes' rule. totals.test.ts holds it to the vectors
// in supabase/tests/rls_matrix.sql — change the rules there, here and in the SQL together.
import {
  add,
  fromNumber,
  mul,
  parseDec,
  roundHalfUp,
  shekels,
  shift,
  storedRates,
  sub,
  toNumber,
  verticalTotalsAgorot,
  ZERO,
} from './link/totals'
import type { Dec } from './link/totals'

/** quotes.num: a value read as the old quote page read it — strings and numbers only, else 0 */
export function num(v: unknown): Dec {
  if (typeof v === 'number') return fromNumber(v)
  return typeof v === 'string' ? parseDec(v.replace(/[^\d.-]/g, '')) : ZERO
}

/** quotes.truthy: JS truthiness of a JSON value; `dflt` when the key is absent */
const truthy = (v: unknown, dflt: boolean): boolean => (v === undefined ? dflt : Boolean(v))

export interface ContentTotals {
  layout: 'verticals' | 'flat'
  subtotal: number
  discountPct: number
  discount: number
  net: number
  vatRate: number
  vat: number
  total: number
  depositPct: number
  deposit: number
  balance: number
  /** per vertical key, verticals layout only */
  byVertical: Record<string, number> | null
}

const isObject = (v: unknown): v is Record<string, unknown> => typeof v === 'object' && v !== null && !Array.isArray(v)

/** The totals of a quote body, or null when it has no items array yet. Amounts in shekels. */
export function contentTotals(content: unknown): ContentTotals | null {
  if (!isObject(content) || !Array.isArray(content.items)) return null
  const items = content.items.map((i) => (isObject(i) ? i : {}))
  const tweaks = isObject(content.tweaks) ? content.tweaks : {}
  const showVat = truthy(tweaks.showVat, true)
  const at = (k: string, dflt: unknown) => (k in content ? content[k] : dflt)
  const { discountPct, vatRate, depositPct } = storedRates(
    truthy(tweaks.showDiscount, false) ? num(at('discountPct', '10')) : ZERO,
    num(at('vatRate', 0.18)),
    num(at('depositPct', '30')),
  )
  const rates = { discountPct: toNumber(discountPct), vatRate: toNumber(vatRate), depositPct: toNumber(depositPct) }

  if (content.layout === 'verticals') {
    const lines = items.map((i) => ({
      key: typeof i.vertical === 'string' ? i.vertical : '', // as the SQL: a non-string vertical is ''
      qty: num(i.qty),
      price: num(i.price),
    }))
    const t = verticalTotalsAgorot(lines, discountPct, showVat ? vatRate : ZERO, depositPct)
    return {
      layout: 'verticals',
      ...rates,
      subtotal: shekels(t.subtotal),
      discount: shekels(t.discount),
      net: shekels(t.net),
      vat: shekels(t.vat),
      total: shekels(t.total),
      deposit: shekels(t.deposit),
      balance: shekels(t.balance),
      byVertical: Object.fromEntries(Object.entries(t.byVertical).map(([k, d]) => [k, shekels(d)])),
    }
  }

  // the old page's math: exact sums, the total to the whole shekel, the deposit to the agora
  const subtotal = items.reduce<Dec>((s, i) => add(s, mul(num(i.qty), num(i.price))), ZERO)
  const discount = shift(mul(subtotal, discountPct), -2)
  const net = sub(subtotal, discount)
  const vat = showVat ? mul(net, vatRate) : ZERO
  const total = roundHalfUp(add(net, vat), 0)
  const deposit = roundHalfUp(shift(mul(total, depositPct), -2), 2)
  const cents = (d: Dec) => toNumber(roundHalfUp(d, 2))
  return {
    layout: 'flat',
    ...rates,
    subtotal: cents(subtotal),
    discount: cents(discount),
    net: cents(net),
    vat: cents(vat),
    total: toNumber(total),
    deposit: toNumber(deposit),
    balance: toNumber(sub(total, deposit)),
    byVertical: null,
  }
}
