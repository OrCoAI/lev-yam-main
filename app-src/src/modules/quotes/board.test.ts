import { describe, expect, it } from 'vitest'
import { customerAt, passes, PLACE, stepFacts, todoOf, wanting } from './board'
import { quotesStrings } from './i18n'
import type { NextStep, QuoteRow, StepKey } from './types'

const next = (id: string, o: Partial<NextStep> = {}): NextStep => ({
  id, stage: 'sent', who: 'us', step: 'send', late: false, on: false, unseen: 0, day: null, amount: null, version: 1, agreed: false, ...o,
})
const quote = (id: string, event_date: string | null) => ({ id, event_date }) as QuoteRow
const board = (...n: NextStep[]) => Object.fromEntries(n.map((x) => [x.id, x]))

describe('what Lev Yam has to do', () => {
  it('is late first, then by event day, with no date last, and nobody else’s turn left out', () => {
    const quotes = [quote('none', null), quote('b', '2027-03-02'), quote('late', '2027-03-09'), quote('a', '2027-03-01'), quote('cust', '2027-01-01')]
    const b = board(next('none'), next('b'), next('late', { late: true }), next('a'), next('cust', { who: 'customer' }))
    expect(todoOf(quotes, b).map((q) => q.id)).toEqual(['late', 'a', 'b', 'none'])
  })
  it('filters by turn, by stage, or not at all', () => {
    expect([null, 'us', 'sent', 'paid'].map((f) => passes(next('x'), f as never))).toEqual([true, true, true, false])
    expect(passes(next('x', { who: 'later' }), 'us')).toBe(false)
  })
})

describe('the customer’s steps', () => {
  it('are four with a deposit and three without, and end past the last', () => {
    expect(customerAt('signed', true)).toEqual({ steps: ['step1', 'step2', 'step3', 'step4'], now: 2 })
    expect(customerAt('deposit', true).now).toBe(3)
    expect(customerAt('signed', false)).toEqual({ steps: ['step1', 'step2', 'step4'], now: 2 })
    // a part of the balance came on a quote with no deposit: still the last step
    expect(customerAt('deposit', false).now).toBe(2)
    expect([customerAt('paid', true).now, customerAt('paid', false).now]).toEqual([4, 3])
    expect([customerAt('draft', true).now, customerAt('declined', true).now]).toEqual([-1, -1])
  })
})

it('a day is wanted by the quotes on it that are still alive', () => {
  const quotes = [quote('a', '2027-03-01'), quote('b', '2027-03-01'), quote('gone', '2027-03-01'), quote('c', '2027-03-02')]
  const b = board(next('a'), next('b', { stage: 'signed' }), next('gone', { stage: 'declined' }), next('c'))
  expect(wanting(quotes, b, '2027-03-01').map((q) => q.id)).toEqual(['a', 'b'])
})

describe('the words of every step', () => {
  const he = quotesStrings('he').step
  const ar = quotesStrings('ar').step
  const keys = Object.keys(he) as StepKey[]
  it('has a button text exactly where it leads somewhere, in both languages', () => {
    for (const k of keys) expect([k, !!he[k].go, !!ar[k].go]).toEqual([k, k in PLACE, k in PLACE])
  })
  it('reads whole with every fact and with none (no finance.view, no date)', () => {
    const full = stepFacts(next('x', { day: '2027-03-12', amount: 35.4, unseen: 2, version: 3 }))
    expect(full).toEqual({ n: 2, day: '\u206812/03/2027\u2069', amount: '\u2068₪35.40\u2069', version: '\u20683\u2069' })
    const bare = stepFacts(next('x', { version: null }))
    for (const words of [he, ar])
      for (const k of keys)
        for (const f of [full, bare]) expect(words[k].sub(f)).not.toMatch(/undefined|null|NaN|false|: \.| {2}|^\s|\s$/)
  })
})
