// A drawn signature: finger, pen or mouse, through Pointer Events. The signature is kept as
// strokes — lists of points in fractions of the pad's box — and the canvas is only ever a
// drawing of them: clear, then replay. So it can be redrawn at any size and pixel density (a
// phone is turned, a window resized or zoomed), a stroke survives every re-render of the page,
// and the pad can be unmounted and shown again (the customer flips to the appendix and back)
// from the strokes the parent holds. The strokes are handed up when one ends — the signature is sent
// as them, never as a picture. In memory only.
import { useEffect, useLayoutEffect, useRef, useState, type PointerEvent } from 'react'
import type { Stroke } from './types'

const INK = '#1a3340'
/** line width in CSS px at the size a stroke was drawn */
const LINE = 2.6

const pixelRatio = (): number => window.devicePixelRatio || 1

/** A place in the pad as a fraction of its box; a pointer that left the pad stops at its edge. */
const inBox = (v: number): number => Math.min(1, Math.max(0, v))

/**
 * Draw the strokes on a canvas fitted to its element at the device's pixel ratio. A stroke
 * drawn in a box of another shape is scaled as a whole to fit this one, centred: never cropped,
 * never stretched.
 */
function render(c: HTMLCanvasElement, strokes: readonly Stroke[]) {
  const r = c.getBoundingClientRect()
  const d = pixelRatio()
  // setting the size also clears the bitmap and resets the context
  c.width = Math.round(r.width * d)
  c.height = Math.round(r.height * d)
  const x = c.getContext('2d')
  if (!x || !r.width || !r.height) return
  x.scale(d, d)
  x.lineCap = 'round'
  x.lineJoin = 'round'
  x.strokeStyle = INK
  for (const s of strokes) {
    // the stroke's own box is `aspect` wide and 1 high; `k` is that unit in CSS px here
    const k = Math.min(r.width / s.aspect, r.height)
    const left = (r.width - s.aspect * k) / 2
    const top = (r.height - k) / 2
    x.lineWidth = Math.max(1, (LINE * k) / r.height)
    x.beginPath()
    for (let i = 0; i < s.pts.length; i += 2) {
      const px = left + s.pts[i] * s.aspect * k
      const py = top + s.pts[i + 1] * k
      if (i === 0) {
        x.moveTo(px, py)
        // a dot, so a tap leaves a mark
        x.lineTo(px + 0.1, py + 0.1)
      } else {
        x.lineTo(px, py)
      }
    }
    x.stroke()
  }
  x.lineWidth = LINE
}

interface Props {
  /** the signature so far; empty = nothing drawn */
  strokes: readonly Stroke[]
  /** called when a stroke ends, and on clear (no strokes) */
  onChange: (strokes: Stroke[]) => void
  label: string
  hint: string
  clearLabel: string
}

export function SignaturePad({ strokes, onChange, label, hint, clearLabel }: Props) {
  const canvas = useRef<HTMLCanvasElement>(null)
  // the pad's own copy: what the parent held at mount, plus what was drawn since
  const drawn = useRef<Stroke[]>([...strokes])
  // the id of the one pointer that is drawing
  const active = useRef<number | null>(null)
  // true from the first touch, so the hint goes at once while the strokes are handed up only when one ends
  const [inked, setInked] = useState(false)

  useLayoutEffect(() => {
    if (canvas.current) render(canvas.current, drawn.current)
  }, [])

  // the page let the signature go while the pad stayed (a reload after a refused signing): start
  // again, so old ink is neither shown nor sent with the next stroke
  useEffect(() => {
    if (strokes.length > 0 || drawn.current.length === 0 || active.current !== null) return
    drawn.current = []
    setInked(false)
    if (canvas.current) render(canvas.current, [])
  }, [strokes])

  // the pad changed size or the screen its pixel density: refit and replay
  useEffect(() => {
    const c = canvas.current
    if (!c) return
    const refit = () => {
      const r = c.getBoundingClientRect()
      const d = pixelRatio()
      if (!r.width || !r.height || (Math.round(r.width * d) === c.width && Math.round(r.height * d) === c.height)) return
      // a stroke in progress ends here: its box is gone
      active.current = null
      render(c, drawn.current)
    }
    const watch = typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(refit)
    watch?.observe(c)
    // a zoom or a move to another screen changes the pixel ratio without changing the box;
    // the query matches one ratio only, so it is asked again after every change
    let density: MediaQueryList | null = null
    const onDensity = () => {
      refit()
      listen()
    }
    const listen = () => {
      density?.removeEventListener('change', onDensity)
      density = typeof window.matchMedia === 'function' ? window.matchMedia(`(resolution: ${pixelRatio()}dppx)`) : null
      density?.addEventListener('change', onDensity)
    }
    listen()
    return () => {
      watch?.disconnect()
      density?.removeEventListener('change', onDensity)
    }
  }, [])

  const down = (e: PointerEvent<HTMLCanvasElement>) => {
    // one stroke at a time, by one finger or the main mouse button: a second touch, a second
    // device or a right click neither draws nor disturbs the stroke in progress
    if (active.current !== null || !e.isPrimary || e.button !== 0) return
    const c = e.currentTarget
    const x = c.getContext('2d')
    const r = c.getBoundingClientRect()
    if (!x || !r.width || !r.height) return
    active.current = e.pointerId
    c.setPointerCapture(e.pointerId)
    const fx = inBox((e.clientX - r.left) / r.width)
    const fy = inBox((e.clientY - r.top) / r.height)
    const a = fx * r.width
    const b = fy * r.height
    drawn.current.push({ aspect: r.width / r.height, pts: [fx, fy] })
    x.beginPath()
    x.moveTo(a, b)
    x.lineTo(a + 0.1, b + 0.1)
    x.stroke()
    x.beginPath()
    x.moveTo(a, b)
    setInked(true)
    e.preventDefault()
  }

  /** The stroke is over — the pointer lifted, was cancelled, or was taken away: hand the drawing up. */
  const end = (e: PointerEvent<HTMLCanvasElement>) => {
    if (active.current !== e.pointerId) return
    active.current = null
    onChange([...drawn.current])
  }

  const move = (e: PointerEvent<HTMLCanvasElement>) => {
    if (active.current !== e.pointerId) return
    // no button held any more: the release happened where the pad could not see it
    if (e.buttons === 0) return end(e)
    const x = e.currentTarget.getContext('2d')
    const stroke = drawn.current[drawn.current.length - 1]
    if (!x || !stroke) return
    // measured on every move: a mouse wheel can scroll the page under a pressed pointer
    const r = e.currentTarget.getBoundingClientRect()
    if (!r.width || !r.height) return
    const fx = inBox((e.clientX - r.left) / r.width)
    const fy = inBox((e.clientY - r.top) / r.height)
    const a = fx * r.width
    const b = fy * r.height
    stroke.pts.push(fx, fy)
    // one segment per move: the path restarts here, so the next move does not stroke the whole line again
    x.lineTo(a, b)
    x.stroke()
    x.beginPath()
    x.moveTo(a, b)
  }

  const clear = () => {
    active.current = null
    drawn.current = []
    if (canvas.current) render(canvas.current, [])
    setInked(false)
    onChange([])
  }

  return (
    <>
      <div className="field">
        <span className="lab" id="padLabel">{label}</span>
        <div className="pad">
          <canvas ref={canvas} role="img" aria-labelledby="padLabel" onPointerDown={down} onPointerMove={move} onPointerUp={end} onPointerCancel={end} onLostPointerCapture={end} />
          <div className="pad-hint" hidden={inked || strokes.length > 0}>{hint}</div>
        </div>
      </div>
      <div className="row pad-tools">
        <button className="link-btn" type="button" onClick={clear}>
          <span>{clearLabel}</span>
        </button>
      </div>
    </>
  )
}
