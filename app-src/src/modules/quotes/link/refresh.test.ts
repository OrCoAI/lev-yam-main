import { describe, expect, it } from 'vitest'
import { demoState } from './demo'
import { carry, inTheMiddle, sameDoc } from './refresh'
import type { LinkState } from './types'

const page = (o: Partial<LinkState> = {}): LinkState => ({ ...demoState('contract'), ...o })
const answer = (o: Partial<LinkState> = {}): LinkState => ({ ...demoState('contract'), ...o })
const newer = (s: LinkState): LinkState => ({ ...s, quote: { ...s.quote, version: s.quote.version + 1 } })
const mine: Partial<LinkState> = {
  custName: 'דנה', sub: 'quote', shown: ['x'], unfolded: ['clauses'], open: 'general', sg: { name: 'דנה', id: '123', read: true }, sigStrokes: [[[1, 2]]] as unknown as LinkState['sigStrokes'],
}

describe('an answer that arrives by itself', () => {
  it('of the same document leaves everything the customer did', () => {
    expect(carry(page(mine), answer())).toMatchObject(mine)
  })
  it('of a newer one keeps what was typed, and asks to read and sign anew', () => {
    const next = carry(page(mine), newer(answer()))
    expect(next).toMatchObject({ custName: 'דנה', open: 'general', sg: { name: 'דנה', id: '123', read: false }, sigStrokes: answer().sigStrokes })
    expect(next.quote.version).toBe(answer().quote.version + 1)
  })
  it('of a signed one drops the name and the ID', () => {
    expect(carry(page(mine), { ...answer(), view: 'deposit' }).sg).toEqual(answer().sg)
  })
  it('is another document by its version, its step or its contract', () => {
    expect(sameDoc(page(), answer())).toBe(true)
    expect(sameDoc(page(), newer(answer()))).toBe(false)
    expect(sameDoc(page(), answer({ view: 'quote' }))).toBe(false)
    expect(sameDoc(page(), { ...answer(), quote: { ...answer().quote, contractHash: 'other' } })).toBe(false)
  })
  it('waits while the customer writes, approves or signs', () => {
    const idle = page({ editing: null, approving: false, sg: { name: 'דנה', id: '', read: false }, sigStrokes: [] })
    expect(inTheMiddle(idle, false)).toBe(false)
    expect(inTheMiddle(idle, true)).toBe(true)
    const onQuote = [{ editing: 'guests' }, { approving: true }] as Partial<LinkState>[]
    const onContract = [{ sg: mine.sg }, { sigStrokes: mine.sigStrokes }] as Partial<LinkState>[]
    for (const o of onQuote) expect(inTheMiddle({ ...idle, ...o, view: 'quote' }, false)).toBe(true)
    for (const o of onContract) expect(inTheMiddle({ ...idle, ...o, view: 'contract' }, false)).toBe(true)
    // left over from the other step: its form is not on the page, so nothing is taken away
    for (const o of onQuote) expect(inTheMiddle({ ...idle, ...o, view: 'contract' }, false)).toBe(false)
    for (const o of onContract) expect(inTheMiddle({ ...idle, ...o, view: 'quote' }, false)).toBe(false)
  })
})
