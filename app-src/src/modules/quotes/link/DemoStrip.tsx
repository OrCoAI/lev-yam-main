// The dark strip above the page: a control of the demo, not of the page. Shown for `#demo*` only.
import { useEffect, useRef } from 'react'
import { DEMO_VIEWS } from './demo'
import { useT, type DictKey } from './i18n'
import type { View } from './types'

const LABEL: Record<View, DictKey> = {
  quote: 'sQuote',
  contract: 'sContract',
  signed: 'sSigned',
  deposit: 'sDeposit',
  paid: 'sPaid',
  expired: 'sExpired',
}

export function DemoStrip({ view, onGo }: { view: View; onGo: (view: View) => void }) {
  const { t, lang } = useT()
  const row = useRef<HTMLDivElement>(null)

  // On a phone the strip is one row that scrolls sideways: bring the pressed state into view.
  // The row itself is scrolled, never the page — `scrollIntoView` would also move the page down
  // to clear the sticky block the strip sits in.
  useEffect(() => {
    const box = row.current
    const on = box?.querySelector('[aria-pressed="true"]')
    if (!box || !on) return
    const b = box.getBoundingClientRect()
    const o = on.getBoundingClientRect()
    // the label stays put at the row's start and the buttons pass under it: what is free is the rest
    const label = box.firstElementChild?.getBoundingClientRect()
    const rtl = getComputedStyle(box).direction === 'rtl'
    const lo = !rtl && label ? label.right : b.left
    const hi = rtl && label ? label.left : b.right
    if (o.left < lo) box.scrollLeft -= lo - o.left + 16
    else if (o.right > hi) box.scrollLeft += o.right - hi + 16
    // again when the language changes: every width in the row does
  }, [view, lang])

  return (
    <div className="demo gutter">
      <div className="wrap" ref={row}>
        <span className="demo-lab">{t('demo')}</span>
        <div className="seg" role="group">
          {DEMO_VIEWS.map((v) => (
            <button key={v} type="button" aria-pressed={view === v} onClick={() => onGo(v)}>
              {t(LABEL[v])}
            </button>
          ))}
        </div>
      </div>
    </div>
  )
}
