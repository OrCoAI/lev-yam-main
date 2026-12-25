import { describe, expect, it } from 'vitest'
import { NOTE_MAX, whatChanged, type VersionDoc } from './what-changed'

const line = (id: string, more = {}) => ({ id, vertical: 'food', name: `שורה ${id}`, desc: '', qty: 1, price: 10, ...more })
const doc = (more: Partial<VersionDoc> = {}): VersionDoc => ({
  customer: 'לקוח', contact: 'קשר', type: 'יום צוות', date: '2027-01-12', hours: '09:00–16:00', guests: '25',
  lines: [line('a'), line('b')], terms: 't', cancel: 'c', showVat: true,
  totals: { total: 100, discountPct: 0, depositPct: 30, vatRate: 0.18 }, ...more,
})
const note = (now: Partial<VersionDoc>, before: Partial<VersionDoc> = {}) => whatChanged({ before: doc(before), now: doc(now) })
const totals = (more: Partial<VersionDoc['totals']>) => ({ ...doc().totals, ...more })

describe('whatChanged', () => {
  it('says each event detail with what it was, ranges kept in their order', () => {
    expect(note({ guests: '40' })).toBe('מספר המשתתפים: \u206640\u2069 (במקום \u206625\u2069).')
    expect(note({ date: '2027-02-01' })).toBe('תאריך האירוע: 01/02/2027 (במקום 12/01/2027).')
    expect(note({ hours: '10:00–14:00' })).toBe('שעות: \u206610:00–14:00\u2069 (במקום \u206609:00–16:00\u2069).')
  })
  it('a detail that was empty, or is now', () => {
    expect(note({ guests: '40' }, { guests: '' })).toBe('מספר המשתתפים: \u206640\u2069.')
    expect(note({ guests: '' })).toBe('מספר המשתתפים: הוסר.')
    expect(note({ date: null })).toBe('תאריך האירוע: הוסר.')
  })
  it('lines: added, removed, changed, and the total last', () => {
    expect(note({ lines: [line('a', { qty: 3, price: 12.5 }), line('c')], totals: totals({ total: 1250 }) })).toBe(
      'נוסף: שורה c. הוסר: שורה b. שורה a: כמות 3 (במקום 1), מחיר 12.50 ₪ (במקום 10 ₪). סה״כ: 1,250 ₪ (במקום 100 ₪).',
    )
    expect(note({ lines: [line('a', { name: 'קפה' }), line('b', { desc: 'חם' })] })).toBe('קפה: במקום שורה a. שורה b: הפירוט עודכן.')
  })
  it('discount, deposit, texts and VAT', () => {
    expect(note({ totals: totals({ discountPct: 10, depositPct: 50 }), terms: 'x', cancel: 'y', showVat: false })).toBe(
      'הנחה: 10%. מקדמה: 50% (במקום 30%). התנאים עודכנו. מדיניות הביטול עודכנה. חישוב המע״מ עודכן.',
    )
    expect(note({}, { totals: totals({ discountPct: 10 }) })).toBe('ההנחה הוסרה.')
  })
  it('a line’s own discount: given, changed, taken off', () => {
    const pct = (value: number) => ({ disc: { kind: 'pct' as const, value } })
    expect(note({ lines: [line('a', pct(10)), line('b', { disc: { kind: 'amount', value: 5 } })] })).toBe('שורה a: הנחה 10%. שורה b: הנחה 5 ₪.')
    expect(note({ lines: [line('a', pct(20)), line('b')] }, { lines: [line('a', pct(10)), line('b', pct(5))] })).toBe('שורה a: הנחה 20% (במקום 10%). שורה b: ההנחה הוסרה.')
  })
  it('names: said to have changed, the old one never quoted', () => {
    expect(note({ customer: 'אחר', contact: 'אחרת' })).toBe('שם הלקוח עודכן. איש הקשר עודכן.')
  })
  it('a difference with no words of its own is still said', () => {
    expect(note({ lines: [line('b'), line('a')] })).toBe('עודכנו פרטים בהצעה.')
  })
  it('never passes the limit, and keeps the total', () => {
    const many = Array.from({ length: 30 }, (_, i) => line(`n${i}`, { name: 'שם ארוך מאוד '.repeat(8) }))
    for (const n of [note({ guests: '40', lines: many, totals: totals({ total: 9 }) }), note({ lines: many.map((l) => ({ ...l, qty: 2 })), totals: totals({ total: 9 }) }, { lines: many })]) {
      expect(n.length).toBeLessThanOrEqual(NOTE_MAX)
      expect(n.endsWith('ועוד שינויים. סה״כ: 9 ₪ (במקום 100 ₪).')).toBe(true)
    }
  })
})
