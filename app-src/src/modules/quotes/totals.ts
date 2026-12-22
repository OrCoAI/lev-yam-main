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

/** What quotes.strict_num accepts: a number, or a string that is nothing but a plain decimal number. */
const PLAIN = /^-?\d+(\.\d+)?$/
export const isPlainNumber = (v: unknown): v is number | string =>
  typeof v === 'number' ? Number.isFinite(v) : typeof v === 'string' && PLAIN.test(v)

/** quotes.strict_num: a number of a vertical quote — a quantity, a price, a rate. The database
 *  refuses anything that is not a plain number; so does this. */
export function strictNum(v: unknown): Dec {
  if (!isPlainNumber(v)) throw new Error('בהצעה יש כמות, מחיר או אחוז שאינם מספר / في العرض كمية أو سعر أو نسبة ليست رقمًا')
  return typeof v === 'number' ? fromNumber(v) : parseDec(v)
}

/** quotes.strict_amount: a number of a vertical quote at the precision its column stores — a strict
 *  number with at most `places` decimals (a quantity, a price and a percent two, the VAT rate
 *  three), so the database and a browser always read the same value. */
export function strictAmount(v: unknown, places: number): Dec {
  const d = strictNum(v)
  if (sub(d, roundHalfUp(d, places)).n !== 0n) throw new Error('בהצעה יש מספר עם יותר מדי ספרות אחרי הנקודה / في العرض رقم بخانات عشرية أكثر من المسموح')
  return d
}

/** quotes.truthy: JS truthiness of a JSON value; `dflt` when the key is absent */
const truthy = (v: unknown, dflt: boolean): boolean => (v === undefined ? dflt : Boolean(v))

export const isObject = (v: unknown): v is Record<string, unknown> => typeof v === 'object' && v !== null && !Array.isArray(v)

/** Whether a quote body's total includes VAT, as the totals rule reads the switch: on unless
 *  `tweaks.showVat` is there and falsy. */
export function showsVat(content: unknown): boolean {
  const tweaks = isObject(content) && isObject(content.tweaks) ? content.tweaks : {}
  return truthy(tweaks.showVat, true)
}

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

/** The totals of a quote body, or null when it has no items array yet. Amounts in shekels.
 *  Throws, as the database raises, on a vertical quote whose quantity or price is not a number. */
export function contentTotals(content: unknown): ContentTotals | null {
  if (!isObject(content) || !Array.isArray(content.items)) return null
  const items = content.items.map((i) => (isObject(i) ? i : {}))
  const tweaks = isObject(content.tweaks) ? content.tweaks : {}
  const verticals = content.layout === 'verticals'
  // a vertical quote's VAT switch is true, false or absent; the database refuses anything else
  if (verticals && tweaks.showVat !== undefined && typeof tweaks.showVat !== 'boolean') {
    throw new Error('בהצעה סימון המע״מ אינו ערך של כן או לא / في العرض خيار الضريبة ليس قيمة نعم أو لا')
  }
  const showVat = showsVat(content)
  const at = (k: string, dflt: unknown) => (k in content ? content[k] : dflt)
  // a vertical quote's discount is its discountPct, none when absent; an old flat quote's applies
  // only while its showDiscount switch is on, and defaults to 10. A vertical quote's rates are
  // read strictly, as its quantities and prices are: one finer than its column is refused.
  const flatDiscount = truthy(tweaks.showDiscount, false) ? num(at('discountPct', '10')) : ZERO
  const { discountPct, vatRate, depositPct } = verticals
    ? storedRates(strictAmount(at('discountPct', 0), 2), strictAmount(at('vatRate', 0.18), 3), strictAmount(at('depositPct', 30), 2))
    : storedRates(flatDiscount, num(at('vatRate', 0.18)), num(at('depositPct', 30)))
  const rates = { discountPct: toNumber(discountPct), vatRate: toNumber(vatRate), depositPct: toNumber(depositPct) }

  if (verticals) {
    const lines = items.map((i) => ({
      key: typeof i.vertical === 'string' ? i.vertical : '', // as the SQL: a non-string vertical is ''
      qty: strictAmount(i.qty, 2),
      price: strictAmount(i.price, 2),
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
