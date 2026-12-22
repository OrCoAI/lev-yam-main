// The contract: its key facts, the clauses (each with its own thread), the appendix link, and
// either the sign form or — once signed — the two signatures with the PDF button. Once signed the
// other sections fold to their headings (Fold). The PDF is not this view: PrintDoc lays the same
// contract out for paper.
import type { ReactNode } from 'react'
import { dmy, hoursOf, Nis, Num } from './format'
import { useT } from './i18n'
import { Extra } from './Extra'
import { Fold } from './Fold'
import { ChevIcon, EyeIcon, IMG, SectionTitle } from './icons'
import { PdfButton } from './PdfButton'
import { SignForm } from './SignForm'
import { useLink } from './store'
import { hasNew, Thread, ThreadButton } from './Thread'
import type { Stroke } from './types'
import { useVatWord } from './view'

// Scribbles standing in for a signature in the demo: drawn paths, not anyone's signature.
function Scribble({ d, stroke }: { d: string; stroke: string }) {
  return (
    <svg className="sig-ink" viewBox="0 0 300 90" aria-hidden="true">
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
    <svg className="sig-ink" viewBox={box} aria-hidden="true">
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
      <span>{t('demoMark')}</span>
    </span>
  )
}

/** Appendix A's body, before and after signing: what it is, then open it or save it as a PDF. */
function AgreedQuote() {
  const { t } = useT()
  const { q, act } = useLink()
  return (
    <div className="aq">
      <p className="soft">{t('appendixHint')}</p>
      <div className="aq-actions">
        <button className="btn ghost sm" type="button" onClick={() => act.setSub('quote')}>
          <EyeIcon />
          <span>{t('showQuote')}</span>
        </button>
        <PdfButton what="quote" label={t('pdfQuoteShort')} fileTitle={t('pdfQuoteFile', { n: q.number, v: q.version })} />
      </div>
    </div>
  )
}

/** The two signature boxes of a signed contract: the customer's drawn signature and Lev Yam's. `frame`: what the paper draws around each. */
export function SigBoxes({ frame }: { frame?: ReactNode }) {
  const { t } = useT()
  const { s, isDemo } = useLink()
  if (!s.signed) return null
  return (
    <div className="sigs">
      <div className="sig">
        {frame}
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
        {frame}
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
  )
}

function Signatures() {
  const { t, tn } = useT()
  const { s, q, isDemo } = useLink()
  if (!s.signed) return null
  return (
    <Fold k="signed" icon={IMG.signedTitle} title={t('signedTitle')} tools={isDemo && <span className="demo-tag">{t('demoMark')}</span>}>
      <p className="soft signed-at">
        {tn('signedOn', { d: <Num>{s.signed.d}</Num>, t: <Num>{s.signed.t}</Num> })}. {t('signedKeep')}
      </p>
      <PdfButton what="contract" label={t('pdfSigned')} fileTitle={t('pdfFile', { n: 'C-' + q.number })} />
      <SigBoxes />
    </Fold>
  )
}

export function ContractDoc() {
  const { t, tn } = useT()
  const vatWord = useVatWord()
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
              <Nis n={tot.total} /> <span className="soft small">{vatWord}</span>
            </dd>
          </div>
          <div>
            <dt>{t('pay')}</dt>
            <dd>{tn('payVal', { p: q.depositPct, d: <Num>{q.depositDue}</Num> })}</dd>
          </div>
        </dl>
      </Fold>
      <div id="extra">
        <Extra />
      </div>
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
        <Fold k="appendix" icon={IMG.agreedQuote} title={t('agreedQuote')}>
          <AgreedQuote />
        </Fold>
      ) : (
        <section className="sheet">
          <SectionTitle k="agreedQuote" />
          <AgreedQuote />
        </section>
      )}
      {!isSigned && <SignForm />}
    </>
  )
}
