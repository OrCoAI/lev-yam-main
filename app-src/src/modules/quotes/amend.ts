// The pure steps of an update (AmendCard.tsx): what the form of the final participants and price holds,
// what of it changed, and the body it would make. Works on both layouts, as quotes.amend_lines does
// (69_quotes_amendments.sql): an entry per line, in their order, naming only what changes — so a line
// that was not touched keeps its own words, "100 ליום" of an old quote included.
import { guestsOk, parseAmount, parseDisc, type BadNumbers, type LineNumbers } from './content'
import { toNumber, type LineDisc } from './link/totals'
import { isObject, num } from './totals'
import type { LinePatch } from './types'

/** A line as the form opens on it. */
export interface AmendLine extends LineNumbers {
  name: string
}

const words = (v: unknown): string => (typeof v === 'string' ? v.trim() : '')

export function amendLines(content: Record<string, unknown>): AmendLine[] {
  const items = Array.isArray(content.items) ? content.items : []
  return items.map((it: unknown) => {
    const i = isObject(it) ? it : {}
    const d = isObject(i.disc) ? (i.disc as unknown as LineDisc) : null
    return {
      name: words(i.name) || words(i.desc),
      qty: String(toNumber(num(i.qty))),
      price: String(toNumber(num(i.price))),
      disc: d ? String(d.value) : '',
      discKind: d?.kind ?? 'pct',
    }
  })
}

/** The quantity a line takes when the participants change: theirs, where it was theirs before. */
export const followGuests = (was: AmendLine, guestsWas: string, guestsNow: string): string =>
  guestsOk(guestsWas) && was.qty === guestsWas.trim() && guestsOk(guestsNow) ? guestsNow.trim() : was.qty

/** What was changed in one line, or which of its numbers cannot be read. A number that was not touched is
 *  not judged (an old quote's may be finer than a form takes), and whether an amount takes more than its
 *  line is the totals' to say (contentTotals). */
export function linePatch(was: AmendLine, now: AmendLine): LinePatch | { bad: BadNumbers } {
  const qty = parseAmount(now.qty, 2)
  const price = parseAmount(now.price, 2)
  const off = parseDisc(now)
  const touched = {
    qty: now.qty.trim() !== was.qty,
    price: now.price.trim() !== was.price,
    disc: now.disc.trim() !== was.disc || (was.disc !== '' && now.discKind !== was.discKind),
  }
  const bad = { qty: touched.qty && qty === null, price: touched.price && price === null, disc: touched.disc && off === null }
  if (bad.qty || bad.price || bad.disc) return { bad }
  const patch: LinePatch = {}
  if (touched.qty && qty !== null) patch.qty = qty
  if (touched.price && price !== null) patch.price = price
  if (touched.disc && off) patch.disc = { kind: now.discKind, value: off }
  else if (touched.disc && was.disc !== '') patch.disc = null
  return patch
}

/** The body with the changes in it, as the database will write it. */
export function amended(content: Record<string, unknown>, patches: LinePatch[]): Record<string, unknown> {
  const items = Array.isArray(content.items) ? content.items : []
  return {
    ...content,
    items: items.map((it: unknown, i) => {
      const next: Record<string, unknown> = { ...(isObject(it) ? it : {}), ...patches[i] }
      if (next.disc === null) delete next.disc
      return next
    }),
  }
}
