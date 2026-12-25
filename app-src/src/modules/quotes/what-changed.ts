// The "what changed" note of a new version, written from the difference between the version the
// customer knows and the quote now (quotes.version_changes, 65_quotes_share.sql). Always in
// Hebrew, the document's language, whatever language the screen is in. Lev Yam may rewrite it
// before publishing; the customer reads it at the top of the page.
import { formatDate } from './format'
import { money } from './link/format'
import type { LineDisc } from './link/totals'

/** the database's limit on a version's note (quotes.quote_versions.change_note) */
export const NOTE_MAX = 300
const NAME_MAX = 40
const MORE = 'ועוד שינויים.'

interface DocLine {
  id: string
  vertical: string
  name: string
  desc: string
  qty: number
  price: number
  disc?: LineDisc
}
/** A version as the database keeps it (quotes.version_doc). */
export interface VersionDoc {
  customer: string
  contact: string
  type: string
  date: string | null
  hours: string
  guests: string
  lines: DocLine[]
  terms: string
  cancel: string
  showVat: boolean
  totals: { total: number; discountPct: number; depositPct: number; vatRate: number }
}
export interface VersionChanges {
  before: VersionDoc
  now: VersionDoc
}

/** Hours and ranges keep their order inside right-to-left text (LRI … PDI). */
const ltr = (s: string) => (!s.trim() || /\p{L}/u.test(s) ? s : `\u2066${s}\u2069`)
const nis = (n: number) => `${money(n)} ₪`
const instead = (now: string, before: string) => (before ? `${now} (במקום ${before})` : now)
const nameOf = (l: DocLine) => {
  const name = (l.name.trim() || l.desc.trim() || 'שורה ללא שם').replace(/\s+/g, ' ')
  return name.length > NAME_MAX ? `${name.slice(0, NAME_MAX - 1).trimEnd()}…` : name
}

/** One event detail, or null when it is the same. */
function fact(label: string, before: string, now: string): string | null {
  const [a, b] = [before.trim(), now.trim()]
  if (a === b) return null
  return b ? `${label}: ${instead(b, a)}.` : `${label}: הוסר.`
}

const off = (d: LineDisc | undefined): string => (!d ? '' : d.kind === 'pct' ? `${d.value}%` : nis(d.value))

function lineChange(a: DocLine, b: DocLine): string | null {
  const parts = [
    a.name.trim() !== b.name.trim() && `במקום ${nameOf(a)}`,
    a.qty !== b.qty && `כמות ${instead(String(b.qty), String(a.qty))}`,
    a.price !== b.price && `מחיר ${instead(nis(b.price), nis(a.price))}`,
    off(a.disc) !== off(b.disc) && (b.disc ? `הנחה ${instead(off(b.disc), off(a.disc))}` : 'ההנחה הוסרה'),
    a.desc.trim() !== b.desc.trim() && 'הפירוט עודכן',
  ].filter((p) => p !== false)
  return parts.length ? `${nameOf(b)}: ${parts.join(', ')}.` : null
}

export function whatChanged({ before, now }: VersionChanges): string {
  const old = new Map(before.lines.map((l) => [l.id, l]))
  const kept = new Set(now.lines.map((l) => l.id))
  const added = now.lines.filter((l) => !old.has(l.id)).map(nameOf)
  const removed = before.lines.filter((l) => !kept.has(l.id)).map(nameOf)
  const [t0, t1] = [before.totals, now.totals]

  const said = [
    fact('תאריך האירוע', formatDate(before.date), formatDate(now.date)),
    fact('שעות', ltr(before.hours), ltr(now.hours)),
    fact('מספר המשתתפים', ltr(before.guests), ltr(now.guests)),
    fact('סוג האירוע', before.type, now.type),
    added.length > 0 && `נוסף: ${added.join(', ')}.`,
    removed.length > 0 && `הוסר: ${removed.join(', ')}.`,
    ...now.lines.map((l) => {
      const was = old.get(l.id)
      return was ? lineChange(was, l) : null
    }),
    t0.discountPct !== t1.discountPct && (t1.discountPct > 0 ? `הנחה: ${instead(`${t1.discountPct}%`, t0.discountPct > 0 ? `${t0.discountPct}%` : '')}.` : 'ההנחה הוסרה.'),
    t0.depositPct !== t1.depositPct && `מקדמה: ${instead(`${t1.depositPct}%`, `${t0.depositPct}%`)}.`,
    before.terms.trim() !== now.terms.trim() && 'התנאים עודכנו.',
    before.cancel.trim() !== now.cancel.trim() && 'מדיניות הביטול עודכנה.',
    // the old name is never quoted: a correction may be of somebody else's name
    before.customer.trim() !== now.customer.trim() && 'שם הלקוח עודכן.',
    before.contact.trim() !== now.contact.trim() && 'איש הקשר עודכן.',
    (before.showVat !== now.showVat || t0.vatRate !== t1.vatRate) && 'חישוב המע״מ עודכן.',
  ].filter((s): s is string => typeof s === 'string')
  // the total is what the customer looks for: it closes the note, however much was cut before it
  const total = t0.total !== t1.total ? `סה״כ: ${instead(nis(t1.total), nis(t0.total))}.` : ''
  // a difference with no words of its own (the order of the lines, say) is still a difference
  if (!said.length && !total) return 'עודכנו פרטים בהצעה.'

  const full = [...said, total].filter(Boolean).join(' ')
  if (full.length <= NOTE_MAX) return full
  const tail = [MORE, total].filter(Boolean).join(' ')
  let head = ''
  for (const s of said) {
    if (head.length + s.length + 1 + tail.length > NOTE_MAX) break
    head += `${s} `
  }
  return head + tail
}
