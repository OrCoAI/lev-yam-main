// Numbers, dates, hours, the phone and ₪ amounts sit in an LTR-isolated span inside the RTL page.
import type { ReactNode } from 'react'
import { lineGross, lineTotal, type LineDisc } from './totals'
import type { Quote } from './types'

/** The hours column is free text ('09:00–16:00'); the owner's editor writes it from two time
 *  fields, and the customer's page reads it the same way. */
export function splitHours(hours: string): { from: string; to: string } {
  const m = /^\s*(\d{1,2}[:.]\d{2})\s*[–—-]\s*(\d{1,2}[:.]\d{2})\s*$/.exec(hours)
  const hhmm = (s: string) => s.replace('.', ':').padStart(5, '0')
  return m ? { from: hhmm(m[1]), to: hhmm(m[2]) } : { from: '', to: '' }
}
export const joinHours = (from: string, to: string): string => (from && to ? `${from}–${to}` : from || to)

export function Num({ children }: { children: ReactNode }) {
  return <span className="num">{children}</span>
}

/** A value the contract wrote as text: one with no letters in it (a date, hours, a count) is a
 *  number, isolated so the page's right-to-left order cannot turn it around. */
export function FactText({ v }: { v: string }) {
  return /\p{L}/u.test(v) ? <>{v}</> : <Num>{v}</Num>
}

/** An amount with its agorot whenever it has any, so the rows of a summary add up to its total. */
export const money = (n: number): string => {
  // not a number: say so with a dash, never a made-up 0
  if (!Number.isFinite(n)) return '—'
  const v = Math.round(n * 100) / 100 || 0 // `|| 0`: an amount that rounds to nothing is 0, never −0
  const digits = Number.isInteger(v) ? 0 : 2
  return v.toLocaleString('en-US', { minimumFractionDigits: digits, maximumFractionDigits: digits })
}

export function Nis({ n }: { n: number }) {
  return <Num>{Number.isFinite(n) ? '₪' : ''}{money(n)}</Num>
}

/** An amount that is taken off (a discount): −₪92.50; nothing off is ₪0, with no sign. */
export function Minus({ n }: { n: number }) {
  return <Num>{n > 0 ? '−' : ''}₪{money(n)}</Num>
}

/** How a line's amount is made: 2 × ₪100 */
export function Each({ qty, price }: { qty: number; price: number }) {
  return <Num>{qty} × ₪{money(price)}</Num>
}

/** A line's own discount as it is said: 10% or ₪200 */
export function Off({ d }: { d: LineDisc }) {
  return d.kind === 'pct' ? <Num>{d.value}%</Num> : <Nis n={d.value} />
}

/** What a line comes to; with a discount of its own, what it was before it is struck through beside. */
export function LineSum({ line }: { line: { qty: number; price: number; disc?: LineDisc } }) {
  return (
    <>
      {line.disc && (
        <s className="line-was">
          <Nis n={lineGross(line)} />
        </s>
      )}
      <Nis n={lineTotal(line)} />
    </>
  )
}

/** yyyy-mm-dd → dd.mm.yyyy */
export const dmy = (iso: string): string => iso.split('-').reverse().join('.')

/** The terms as written, with `{validUntil}` filled in. */
export const termsOf = (q: Pick<Quote, 'terms' | 'validUntil'>): string => q.terms.split('{validUntil}').join(q.validUntil)

export const hoursOf = (h: Pick<Quote, 'hoursFrom' | 'hoursTo'>): string => (h.hoursTo ? `${h.hoursFrom}–${h.hoursTo}` : h.hoursFrom)

const WA_NUMBER = '972506669138'
/** the same number as people dial it */
export const WA_DISPLAY = '050-666-9138'

const waHref = (text?: string): string =>
  `https://wa.me/${WA_NUMBER}${text ? `?text=${encodeURIComponent(text)}` : ''}`

/** A link that opens WhatsApp to Lev Yam, with `text` already typed. A plain link: nothing is tracked. */
export function WaLink({ className, text, children }: { className: string; text?: string; children: ReactNode }) {
  return (
    <a className={className} href={waHref(text)} target="_blank" rel="noopener noreferrer">
      {children}
    </a>
  )
}
