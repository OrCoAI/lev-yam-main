// The contract: its key facts, the clauses (each with its own thread), the appendix link, and
// either the sign form or — once signed — the two signatures with the PDF button. Once signed the
// other sections fold to their headings (Fold). The PDF is the browser's print-to-PDF of this
// view: the print styles unfold every section and add the agreed quote as the appendix.
import { useState } from 'react'
import { dmy, hoursOf, Nis, Num } from './format'
import { useT } from './i18n'
import { Fold } from './Fold'
import { ChevIcon, DownIcon, IMG, SectionTitle } from './icons'
import { PriceSummary } from './PriceSummary'
import { printPdf, type PrintWhat } from './print'
import { SignForm } from './SignForm'
import { useLink } from './store'
import { hasNew, Thread, ThreadButton } from './Thread'
import type { Stroke } from './types'
import { Vertical } from './Vertical'

// Scribbles standing in for a signature in the demo: drawn paths, not anyone's signature.
function Scribble({ d, stroke }: { d: string; stroke: string }) {
  return (
    <svg viewBox="0 0 300 90" aria-hidden="true">
      <path d={d} fill="none" stroke={stroke} strokeWidth="3" strokeLinecap="round" />
    </svg>
  )
}

/**
 * The customer's signature, drawn from its strokes: cropped to the ink, fitted to the box, and
 * with a line that keeps its width whatever the box's size (a picture of the pad would thin out
 * when shown smaller than it was drawn).
 */
function Drawn({ strokes }: { strokes: readonly Stroke[] }) {
  const { d, box } = drawing(strokes)
  return (
    <svg viewBox={box} aria-hidden="true">
      <path d={d} fill="none" stroke="#1a3340" strokeWidth="2.6" strokeLinecap="round" strokeLinejoin="round" vectorEffect="non-scaling-stroke" />
    </svg>
  )
}

/** The strokes as one SVG path, and the view box that holds its ink with a little air around it. */
function drawing(strokes: readonly Stroke[]): { d: string; box: string } {
  const H = 100
  const W = Math.max(...strokes.map((s) => s.aspect)) * H
  const air = 6
  let d = ''
  let x0 = W
  let y0 = H
  let x1 = 0
  let y1 = 0
  for (const s of strokes) {
    // a stroke drawn in a narrower pad sits centred, as the pad itself shows it
    const left = (W - s.aspect * H) / 2
    for (let i = 0; i < s.pts.length; i += 2) {
      const x = left + s.pts[i] * s.aspect * H
      const y = s.pts[i + 1] * H
      x0 = Math.min(x0, x)
      x1 = Math.max(x1, x)
      y0 = Math.min(y0, y)
      y1 = Math.max(y1, y)
      d += `${i ? 'L' : 'M'}${x.toFixed(1)} ${y.toFixed(1)}`
    }
    // a tap is a dot
    if (s.pts.length === 2) d += 'h0.1'
  }
  return {
    d,
    box: `${x0 - air} ${y0 - air} ${Math.max(x1 - x0, 1) + 2 * air} ${Math.max(y1 - y0, 1) + 2 * air}`,
  }
}

/** Written across each signature box of the demo, so a cropped picture of its "signed contract" still says what it is. */
function DemoMark() {
  const { t } = useT()
  return (
    <span className="demo-mark" aria-hidden="true">
      {t('demoMark')}
    </span>
  )
}

/**
 * A button that saves part of the signed contract as a PDF, with the line under it that says how
 * (or, when no print window opened, what to do instead). `what` picks the print mode: the whole
 * contract, or only the agreed quote of appendix A.
 */
function PdfButton({ what, label, fileTitle }: { what: PrintWhat; label: string; fileTitle: string }) {
  const { t } = useT()
  const [noPrint, setNoPrint] = useState(false)
  return (
    <div className="pdf-signed">
      <button
        className="btn ghost sm"
        type="button"
        onClick={() => {
          setNoPrint(false)
          printPdf(what, fileTitle, setNoPrint)
        }}
      >
        <DownIcon />
        <span>{label}</span>
      </button>
      <p className="small soft" role="status">
        {t(noPrint ? 'pdfNoPrint' : 'pdfHow')}
      </p>
    </div>
  )
}

function Signatures() {
  const { t, tn } = useT()
  const { s, q, isDemo } = useLink()
  if (!s.signed) return null
  return (
    <section className="sheet" id="sec-signed">
      <div className="sheet-h">
        <SectionTitle k="signedTitle" />
        {isDemo && <span className="demo-tag">{t('demoMark')}</span>}
      </div>
      <p className="soft signed-at">
        {tn('signedAt', {
          d: <Num>{s.signed.d}</Num>,
          t: <Num>{s.signed.t}</Num>,
        })}
      </p>
      <PdfButton what="contract" label={t('pdfSigned')} fileTitle={t('pdfFile', { n: 'C-' + q.number })} />
      <div className="sigs">
        <div className="sig">
          <div className="small soft">{t('sigYou')}</div>
          {s.sigStrokes.length > 0 ? (
            <Drawn strokes={s.sigStrokes} />
          ) : (
            isDemo && <Scribble d="M20 60c30-40 40 30 70-10s30 40 60 0 50 30 110-20" stroke="#1a3340" />
          )}
          {isDemo && <DemoMark />}
          <div className="sig-name">{s.signed.name}</div>
        </div>
        <div className="sig">
          <div className="small soft">{t('sigUs')}</div>
          {isDemo && <Scribble d="M30 55c20-35 35-35 45 0s25 20 40-10 30 45 55 5 40 10 100-15" stroke="#1f6f93" />}
          {isDemo && <DemoMark />}
          <div className="sig-name">
            {t('levyam')}
            {isDemo && (
              <>
                {' '}
                <span className="soft small">· {t('demoSig')}</span>
              </>
            )}
          </div>
        </div>
      </div>
    </section>
  )
}

/** The agreed quote: printed after the contract as its appendix, or alone as the quote PDF; never shown on screen. */
function PrintAppendix() {
  const { t } = useT()
  const { q } = useLink()
  return (
    <div className="print-only print-appendix">
      <h2 className="t">{t('appendix', { v: q.version })}</h2>
      {q.verticals.map((v) => (
        <Vertical key={v.key} vertical={v} />
      ))}
      <PriceSummary />
      <section className="sheet">
        <h3>{t('terms')}</h3>
        <p>{q.terms}</p>
        <h3>{t('cancel')}</h3>
        <p>{q.cancel}</p>
      </section>
    </div>
  )
}

export function ContractDoc() {
  const { t, tn } = useT()
  const { s, q, tot, isSigned, act } = useLink()
  // Clauses start folded so the contract reads as a list of headings; a clause with an open
  // thread is always shown, whatever the reader folded. What is unfolded is kept in the page's
  // state, so it is still there after a look at the appendix.
  const allShown = q.clauses.every((c) => s.shown.includes(c.id))
  return (
    <>
      {isSigned && <Signatures />}
      <Fold k="keyFacts" icon={IMG.keyFacts} title={t('keyFacts')}>
        <dl className="kv">
          <div>
            <dt>{t('type')}</dt>
            <dd>{q.type}</dd>
          </div>
          <div>
            <dt>{t('date')}</dt>
            <dd>
              <Num>{dmy(q.date)}</Num> · <Num>{hoursOf(q)}</Num>
            </dd>
          </div>
          <div>
            <dt>{t('guests')}</dt>
            <dd>
              <Num>{q.guests}</Num>
            </dd>
          </div>
          <div>
            <dt>{t('price')}</dt>
            <dd>
              <Nis n={tot.total} /> <span className="soft small">{t('inclVat')}</span>
            </dd>
          </div>
          <div>
            <dt>{t('pay')}</dt>
            <dd>{tn('payVal', { p: q.depositPct, d: <Num>{q.depositDue}</Num> })}</dd>
          </div>
        </dl>
      </Fold>
      <Fold
        k="clauses"
        icon={IMG.clauses}
        title={t('clauses')}
        tools={
          <button className="link-btn" type="button" onClick={() => act.showClauses(!allShown)}>
            {t(allShown ? 'foldAll' : 'showAll')}
          </button>
        }
      >
        {!isSigned && <p className="hint clause-hint">{t('clauseHint')}</p>}
        {q.clauses.map((c, i) => {
          const isOpen = s.shown.includes(c.id) || s.open === c.id
          const notes = s.threads[c.id] ?? []
          return (
            <div key={c.id} className={isOpen ? 'clause on' : 'clause'} id={`ln-${c.id}`}>
              <button className="clause-h" type="button" aria-expanded={isOpen} aria-controls={`cl-${c.id}`} onClick={() => act.toggleClause(c.id)}>
                <span className="clause-n">
                  <Num>{i + 1}</Num>
                </span>
                <span className="clause-t">{c.t}</span>
                {notes.length > 0 && !isOpen && <span className={hasNew(notes) ? 'dot new' : 'dot'} />}
                <ChevIcon />
              </button>
              <div className="clause-b" id={`cl-${c.id}`} hidden={!isOpen}>
                <p>{c.p}</p>
                <ThreadButton id={c.id} />
                {s.open === c.id && <Thread id={c.id} placeholder={t('write')} />}
              </div>
            </div>
          )
        })}
      </Fold>
      {isSigned ? (
        <Fold k="appendix" title={t('appendix', { v: q.version })}>
          <div className="between">
            <p className="small soft">{t('appendixHint')}</p>
            <button className="btn ghost sm" type="button" onClick={() => act.setSub('quote')}>
              {t('showQuote')}
            </button>
          </div>
          <PdfButton what="quote" label={t('pdfQuote')} fileTitle={t('pdfQuoteFile', { n: q.number, v: q.version })} />
        </Fold>
      ) : (
        <section className="sheet between">
          <div>
            <b>{t('appendix', { v: q.version })}</b>
            <p className="small soft">{t('appendixHint')}</p>
          </div>
          <button className="btn ghost sm" type="button" onClick={() => act.setSub('quote')}>
            {t('showQuote')}
          </button>
        </section>
      )}
      {isSigned && <PrintAppendix />}
      {!isSigned && <SignForm />}
    </>
  )
}
