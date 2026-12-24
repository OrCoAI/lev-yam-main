// The signature as it is sent: rounded as the database keeps it, and thinned to its cap rather than refused.
import { describe, expect, it } from 'vitest'
import { INK_MAX, inkEnough, packStrokes, STROKES_MAX } from './store'

describe('packStrokes', () => {
  it('rounds every number to three places and keeps a short signature whole', () => {
    expect(packStrokes([{ aspect: 2.123456, pts: [0.11119, 0.2, 0.3333, 0.4] }])).toEqual([{ aspect: 2.123, pts: [0.111, 0.2, 0.333, 0.4] }])
  })

  it('thins a signature past the cap evenly, each stroke keeping its first and last point', () => {
    const long = (n: number) => ({ aspect: 3, pts: Array.from({ length: 2 * n }, (_, i) => (i % 100) / 100) })
    const strokes = [long(3000), long(2500), { aspect: 3, pts: [0.5, 0.5] }]
    const out = packStrokes(strokes)
    expect(out.reduce((n, s) => n + s.pts.length, 0)).toBeLessThanOrEqual(INK_MAX)
    for (const [i, s] of out.entries()) {
      const was = strokes[i].pts
      expect(s.pts.slice(0, 2)).toEqual(was.slice(0, 2))
      expect(s.pts.slice(-2)).toEqual(was.slice(-2))
      expect(s.pts.length % 2).toBe(0)
    }
    // a tap stays a tap
    expect(out[2].pts).toEqual([0.5, 0.5])
  })

  it('sends no more strokes than the database keeps: the first ones drawn', () => {
    const many = Array.from({ length: STROKES_MAX + 5 }, (_, i) => ({ aspect: 2, pts: [i / 100, 0.5] }))
    const out = packStrokes(many)
    expect(out).toHaveLength(STROKES_MAX)
    expect(out[out.length - 1].pts[0]).toBe((STROKES_MAX - 1) / 100)
  })
})

describe('inkEnough', () => {
  it('takes three points or more as a signature, as the database does; a tap or a dot is not one', () => {
    expect(inkEnough([])).toBe(false)
    expect(inkEnough([{ aspect: 2, pts: [0.1, 0.1] }, { aspect: 2, pts: [0.2, 0.2] }])).toBe(false)
    expect(inkEnough([{ aspect: 2, pts: [0.1, 0.1, 0.2, 0.2] }, { aspect: 2, pts: [0.3, 0.3] }])).toBe(true)
  })
})
