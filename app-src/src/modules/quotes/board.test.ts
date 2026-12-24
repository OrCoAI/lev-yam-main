import { describe, expect, it } from 'vitest'
import { byNearest, customerAt, canGo, doorsOf, passes, PLACE, sameBoard, stepFacts, todoOf, wanting } from './board'
import { quotesStrings } from './i18n'
import type { NextStep, QuoteRow, Stage, StepKey } from './types'

const next = (id: string, o: Partial<NextStep> = {}): NextStep => ({
  id, stage: 'sent', who: 'us', step: 'send', late: false, unseen: 0, day: null, amount: null, version: 1, agreed: false,
  gap: null, seen: 1, rev: 'r', ...o,
})
const quote = (id: string, event_date: string | null) => ({ id, event_date }) as QuoteRow
const board = (...n: NextStep[]) => Object.fromEntries(n.map((x) => [x.id, x]))

describe('what Lev Yam has to do', () => {
  it('is late first, then where the customer has an old version, then by event day, with no date last, and nobody else’s turn left out', () => {
    const quotes = [quote('none', null), quote('b', '2027-03-02'), quote('late', '2027-03-09'), quote('a', '2027-03-01'), quote('cust', '2027-01-01'), quote('old', '2027-04-01')]
    const b = board(next('none'), next('b'), next('late', { late: true }), next('a'), next('cust', { who: 'customer' }), next('old', { gap: 'changed' }))
    expect(todoOf(quotes, b).map((q) => q.id)).toEqual(['late', 'old', 'a', 'b', 'none'])
  })
  it('lists the nearest event first, then no date, then what passed, the latest first', () => {
    const quotes = [quote('past', '2027-01-01'), quote('none', null), quote('far', '2027-05-01'), quote('today', '2027-03-01'), quote('yesterday', '2027-02-28')]
    expect(quotes.sort(byNearest('2027-03-01')).map((q) => q.id)).toEqual(['today', 'far', 'none', 'yesterday', 'past'])
  })
  it('filters by turn, by stage, by both, or not at all', () => {
    const f = (mine: boolean, stage: Stage | null) => ({ mine, stage })
    expect([f(false, null), f(true, null), f(false, 'sent'), f(true, 'sent'), f(true, 'paid')].map((x) => passes(next('x'), x))).toEqual([true, true, true, true, false])
    const theirs = next('x', { who: 'customer' })
    expect([f(false, 'sent'), f(true, null), f(true, 'sent')].map((x) => passes(theirs, x))).toEqual([true, false, false])
  })
})

it('a stage that needs a record leads to where it is written', () => {
  const all = { manage: true, contracts: true, money: true }
  const doors = (o: Partial<NextStep>, vertical = true) => doorsOf(next('x', o), vertical, all).map((d) => `${d.stage} ${d.place}`)
  expect(doors({})).toEqual(['agreed share'])
  expect(doors({ version: null })).toEqual([])
  expect(doors({ stage: 'agreed' })).toEqual(['signed contract'])
  expect(doors({ stage: 'signed', step: 'deposit' })).toEqual(['deposit pay'])
  expect(doors({ stage: 'signed', step: 'collect_later', who: 'later' })).toEqual(['paid pay'])
  expect(doors({ stage: 'deposit', step: 'balance' })).toEqual(['paid pay'])
  expect([doors({ stage: 'paid' }), doors({ who: 'none' }), doors({}, false)]).toEqual([[], [], []])
  expect(doorsOf(next('x', { stage: 'agreed' }), true, { ...all, contracts: false })).toEqual([])
  expect([canGo('pay', { ...all, money: false }), canGo('pay', { ...all, manage: false }), canGo('share', { ...all, manage: false }), canGo('talk', { manage: false, contracts: false, money: false })]).toEqual([false, false, false, true])
})

it('two answers of the board are the same until a quote moves, comes or goes', () => {
  const b = board(next('a'), next('b'))
  expect(sameBoard(b, board(next('b'), next('a')))).toBe(true)
  expect(sameBoard(b, board(next('a'), next('b', { rev: 's' })))).toBe(false)
  expect(sameBoard(b, board(next('a')))).toBe(false)
  expect(sameBoard(b, board(next('a'), next('c')))).toBe(false)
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
