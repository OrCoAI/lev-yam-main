// An old quote's A4 sheet, read-only. Quotes built before the vertical editor keep their flat
// body (types.ts QuoteContent) and the sheet they were designed on — the same .lq-* markup and
// print mechanics (a4-fit: scaleY(--lq-print-scale)) the old quote page had. Nothing here
// edits: the sheet is `inert`, so its fields look as they always did and take no input.
// Document content is Hebrew (customer-facing).
import { useLayoutEffect, useMemo, useRef } from 'react'
import { ILS, formatDate } from './format'
import { Off, WA_DISPLAY } from './link/format'
import { toNumber } from './link/totals'
import { contentTotals, flatLineNet } from './totals'
import type { QuoteContent, QuoteRow } from './types'
import './quote-doc.css'

const BRAND = '/app/brand/'

/** What a flat body lacks is shown as nothing: an old quote is displayed as it was saved. */
const EMPTY: QuoteContent = {
  greeting: '',
  items: [],
  included: [],
  agenda: [],
  vatRate: 0.18,
  discountPct: '10',
  depositPct: '30',
  cancellation: '',
  terms: '',
  tweaks: { showVat: true, showDiscount: false, leftSection: 'included', showTerms: true },
}

const A4_HEIGHT = (297 / 25.4) * 96

const ZIGZAG = (() => {
  let p = 'M0 13'
  for (let x = 24, up = true; x <= 1200; x += 24, up = !up) p += ` L${x} ${up ? 3 : 13}`
  return p
})()

function Text({ value, className }: { value: string; className?: string }) {
  const ref = useRef<HTMLTextAreaElement>(null)
  useLayoutEffect(() => {
    const el = ref.current
    if (!el) return
    el.style.height = 'auto'
    el.style.height = el.scrollHeight + 'px'
  }, [value])
  return <textarea ref={ref} rows={1} className={className} value={value} readOnly />
}

const Field = ({ label, value }: { label: string; value: string }) => (
  <label className="lq-field">
    <span className="lq-field-label">{label}</span>
    <input dir="auto" value={value} readOnly />
  </label>
)

const Tick = () => (
  <svg className="lq-tick" viewBox="0 0 20 20" fill="none" aria-hidden="true">
    <path d="M4 10.5l3.5 3.5L16 6" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" />
  </svg>
)

const Heading = ({ icon, children }: { icon: string; children: string }) => (
  <h3 className="lq-h">
    <img className="lq-h-icon" src={BRAND + icon} alt="" />
    {children}
  </h3>
)

/** the quote's columns the old sheet prints: a quote row, or the copy a contract keeps as its appendix */
type FlatQuote = Pick<
  QuoteRow,
  'content' | 'quote_number' | 'issue_date' | 'customer_name' | 'contact_person' | 'phone' | 'email' | 'event_type' | 'guests' | 'event_date' | 'hours'
>

export default function FlatSheet({ row }: { row: FlatQuote }) {
  const d = useMemo<QuoteContent>(() => {
    const content = row.content as Partial<QuoteContent>
    return { ...EMPTY, ...content, tweaks: { ...EMPTY.tweaks, ...content.tweaks } }
  }, [row.content])
  const totals = useMemo(() => contentTotals(d), [d])
  const tweaks = d.tweaks

  // ── The sheet scales down to the column it sits in, and print stretches or squeezes it to
  //    exactly one A4 page (a4-fit: scaleY(--lq-print-scale)) ──────────────────────────────
  const fitRef = useRef<HTMLDivElement>(null)
  const scalerRef = useRef<HTMLDivElement>(null)
  const sheetRef = useRef<HTMLDivElement>(null)

  useLayoutEffect(() => {
    const fitEl = fitRef.current
    const scaler = scalerRef.current
    const sheet = sheetRef.current
    const room = fitEl?.parentElement
    if (!fitEl || !scaler || !sheet || !room) return
    let last = ''
    const fit = () => {
      const w = sheet.offsetWidth
      const h = sheet.offsetHeight
      const s = Math.min(1, room.clientWidth / w)
      // setting the box's height below resizes the room, which calls this again: nothing to do then
      const now = `${w} ${h} ${s}`
      if (now === last) return
      last = now
      scaler.style.transform = `scale(${s})`
      fitEl.style.width = `${w * s}px`
      fitEl.style.height = `${h * s}px`
      document.documentElement.style.setProperty('--lq-print-scale', h > 0 ? (A4_HEIGHT / h).toFixed(6) : '1')
    }
    fit()
    const ro = new ResizeObserver(fit)
    ro.observe(sheet)
    ro.observe(room)
    return () => {
      ro.disconnect()
      document.documentElement.style.removeProperty('--lq-print-scale')
    }
  }, [])

  return (
    <div className="lq-room">
      <div className="lq-fit" ref={fitRef}>
        <div className="lq-scaler" ref={scalerRef}>
          <div className="lq-sheet" ref={sheetRef} inert>
            <div className="lq-topbar" />
            <header className="lq-header">
              <div className="lq-header-row">
                <div className="lq-brand-col">
                  <div className="lq-brand">
                    <div className="lq-logo-square">
                      <img src={BRAND + 'logo-full.png'} alt="לב ים" />
                    </div>
                    <div className="lq-brand-text">
                      <div className="lq-brand-name">לב ים</div>
                      <div className="lq-brand-tag">המקום שבו הלב פוגש את הים</div>
                    </div>
                  </div>
                  <div className="lq-header-note">
                    <Text value={d.greeting} />
                  </div>
                </div>
                <div className="lq-title-block">
                  <h1 className="lq-doc-title">הצעת מחיר</h1>
                  <div className="lq-meta">
                    <div className="lq-meta-row">
                      <span className="lq-meta-label">מספר הצעה</span>
                      <span className="lq-pill lq-pill--blue">{row.quote_number}</span>
                    </div>
                    <div className="lq-meta-row">
                      <span className="lq-meta-label">תאריך הפקה</span>
                      <span className="lq-pill lq-pill--blue">{formatDate(row.issue_date)}</span>
                    </div>
                  </div>
                </div>
              </div>
              <div className="lq-zigzag">
                <svg viewBox="0 0 1200 16" preserveAspectRatio="none" aria-hidden="true">
                  <path d={ZIGZAG} fill="none" strokeWidth="2.5" strokeLinecap="round" strokeLinejoin="round" vectorEffect="non-scaling-stroke" />
                </svg>
              </div>
            </header>

            <main className="lq-body">
              <section className="lq-client-sect">
                <Heading icon="house-blue.png">פרטי הלקוח</Heading>
                <div className="lq-client">
                  <Field label="שם הלקוח / חברה" value={row.customer_name} />
                  <Field label="איש קשר" value={row.contact_person} />
                  <Field label="טלפון" value={row.phone} />
                  <Field label='דוא"ל' value={row.email} />
                  <Field label="סוג האירוע" value={row.event_type} />
                  <Field label="מספר משתתפים" value={row.guests} />
                  <Field label="תאריך האירוע" value={formatDate(row.event_date)} />
                  <Field label="שעות" value={row.hours} />
                </div>
              </section>

              <section>
                <Heading icon="sun-orange.png">פירוט השירותים</Heading>
                <table className="lq-table">
                  <thead>
                    <tr>
                      <th>תיאור השירות</th>
                      <th className="lq-th-qty">כמות</th>
                      <th className="lq-th-price">מחיר ליחידה</th>
                      <th className="lq-th-total">סה"כ</th>
                    </tr>
                  </thead>
                  <tbody>
                    {d.items.map((it) => (
                      <tr key={it.id}>
                        <td className="lq-td-desc">
                          <Text className="lq-desc" value={it.desc} />
                          {it.disc && (
                            <small className="line-off">
                              הנחה <Off d={it.disc} />
                            </small>
                          )}
                        </td>
                        <td className="lq-col-amt">
                          <input className="lq-num" value={it.qty} readOnly />
                        </td>
                        <td className="lq-col-amt">
                          <input className="lq-num" value={it.price} readOnly />
                        </td>
                        <td className="lq-col-amt lq-col-tot">{ILS(toNumber(flatLineNet(it)))}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </section>

              <div className={tweaks.leftSection === 'off' ? 'lq-twocol lq-twocol--one' : 'lq-twocol'}>
                {tweaks.leftSection === 'included' ? (
                  <section>
                    <Heading icon="heart-quad-green.png">מה כלול בהצעה</Heading>
                    <ul className="lq-included">
                      {d.included.map((x, i) => (
                        <li key={i}>
                          <Tick />
                          <input value={x} readOnly />
                        </li>
                      ))}
                    </ul>
                  </section>
                ) : tweaks.leftSection === 'agenda' ? (
                  <section className="lq-agenda-sect">
                    <Heading icon="heart-quad-green.png">אג׳נדה</Heading>
                    <div className="lq-agenda-wrap">
                      {d.agenda.map((x, i) => (
                        <div className="lq-agenda-row" key={i}>
                          <input className="lq-agenda-time" value={x.time} readOnly />
                          <div className="lq-agenda-sep" />
                          <input className="lq-agenda-activity" value={x.activity} readOnly />
                        </div>
                      ))}
                    </div>
                  </section>
                ) : null}

                <section>
                  <Heading icon="halfcircle-blue.png">סיכום מחיר</Heading>
                  <div className="lq-summary">
                    <div className="lq-sum-row">
                      <span className="lab">סכום ביניים</span>
                      <span className="val">{ILS(totals?.subtotal)}</span>
                    </div>
                    {tweaks.showDiscount && (
                      <div className="lq-sum-row lq-sum-discount">
                        <span className="lab">הנחה ({d.discountPct}%)</span>
                        <span className="val">−{ILS(totals?.discount)}</span>
                      </div>
                    )}
                    {tweaks.showVat && (
                      <div className="lq-sum-row">
                        <span className="lab">מע"מ ({Math.round(d.vatRate * 100)}%)</span>
                        <span className="val">{ILS(totals?.vat)}</span>
                      </div>
                    )}
                    <div className="lq-sum-total">
                      <span className="lab">סה"כ לתשלום</span>
                      <span className="val">{ILS(totals?.total)}</span>
                    </div>
                    <div className="lq-sum-deposit">
                      <span className="lab">מקדמה ({d.depositPct}%)</span>
                      <span className="val">{ILS(totals?.deposit)}</span>
                    </div>
                  </div>
                </section>
              </div>

              {tweaks.showTerms && (
                <div className="lq-fine">
                  <div className="lq-fine-block">
                    <Heading icon="palm-blue.png">תנאים כלליים</Heading>
                    <Text value={d.terms} />
                  </div>
                  <div className="lq-fine-block">
                    <Heading icon="palm-orange.png">מדיניות ביטול</Heading>
                    <Text value={d.cancellation} />
                  </div>
                </div>
              )}
            </main>

            <footer className="lq-footer">
              <div className="lq-footer-brand">
                <div className="lq-footer-circle">
                  <img src={BRAND + 'logo-mark.png'} alt="לב ים" />
                </div>
                <span className="lq-footer-name">לב ים</span>
                <span className="lq-footer-tag">המקום שבו הלב פוגש את הים</span>
              </div>
              <div className="lq-footer-contact">
                <bdi>כפר הדייגים, ג׳יסר א-זרקא</bdi>
                <span className="lq-footer-dot">·</span>
                <bdi>{WA_DISPLAY}</bdi>
                <span className="lq-footer-dot">·</span>
                <bdi>info@levyam.com</bdi>
                <span className="lq-footer-dot">·</span>
                <bdi>www.levyam.com</bdi>
              </div>
            </footer>
          </div>
        </div>
      </div>
    </div>
  )
}
