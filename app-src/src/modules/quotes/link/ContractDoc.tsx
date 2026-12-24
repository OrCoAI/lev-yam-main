// The contract: its key facts, the clauses (each with its own thread), the appendix link, and
// either the sign form or — once signed — the two signatures with the PDF button. Once signed the
// other sections fold to their headings (Fold). The PDF is not this view: PrintDoc lays the same
// contract out for paper.
import { useMemo, type ReactNode } from 'react'
import { FactText, Num } from './format'
import { useT } from './i18n'
import { Extra } from './Extra'
import { Fold } from './Fold'
import { ChevIcon, EyeIcon, IMG, SectionTitle } from './icons'
import { PdfButton } from './PdfButton'
import { Declaration, SignForm } from './SignForm'
import { clauseAnchor, useLink } from './store'
import { hasNew, Thread, ThreadButton } from './Thread'
import type { Stroke } from './types'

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
export function Drawn({ strokes }: { strokes: readonly Stroke[] }) {
  const { d, box } = useMemo(() => drawing(strokes), [strokes])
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

/** The two signature boxes of a signed contract: the customer's signature as drawn on the link (or a
 *  word that it was signed on paper) and Lev Yam's, added when the customer signed — both as the
 *  function's answer carries them. `frame`: what the paper draws around each. */
export function SigBoxes({ frame }: { frame?: ReactNode }) {
  const { t } = useT()
  const { s, q, isDemo } = useLink()
  const signed = s.signed
  if (!signed) return null
  return (
    <div className="sigs">
      <div className="sig">
        {frame}
        <div className="small soft">{t('sigYou')}</div>
        {signed.strokes && signed.strokes.length > 0 ? (
          <Drawn strokes={signed.strokes} />
        ) : signed.method !== 'link' ? (
          <div className="sig-paper soft small">{t(signed.method === 'paper' ? 'signedPaper' : 'signedAlone')}</div>
        ) : (
          isDemo && <Scribble d="M20 60c30-40 40 30 70-10s30 40 60 0 50 30 110-20" stroke="#1a3340" />
        )}
        {isDemo && <DemoMark />}
        <div className="sig-name">{signed.method === 'owner' ? q.parties.customer : signed.name}</div>
      </div>
      <div className="sig">
        {frame}
        <div className="small soft">{t('sigUs')}</div>
        {/* a PNG data URL, checked when the answer was read (read.ts) — never an address */}
        {signed.us && <img className="sig-ink sig-img" src={signed.us} alt="" />}
        {isDemo && <Scribble d="M30 55c20-35 35-35 45 0s25 20 40-10 30 45 55 5 40 10 100-15" stroke="#1f6f93" />}
        {isDemo && <DemoMark />}
        <div className="sig-name">
          {t('levyam')}
          {!isDemo && q.parties.signer && <span className="soft small"> · {q.parties.signer}</span>}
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

/** The parties as the contract names them, before its clauses. */
export function PartiesLine({ className }: { className: string }) {
  const { tn } = useT()
  const { q } = useLink()
  const { company, customer } = q.parties
  if (!company) return null
  return <p className={className}>{tn('partiesFull', { co: <b>{company}</b>, c: <b>{customer || '________'}</b> })}</p>
}

/** When the contract was signed — the day, and the time when the signing recorded one — and how, when not on this page. */
export function SignedOn() {
  const { t, tn } = useT()
  const { s } = useLink()
  if (!s.signed) return null
  const { d, t: time, method } = s.signed
  return (
    <>
      {tn(time ? 'signedOn' : 'signedOnDay', { d: <Num>{d}</Num>, t: <Num>{time}</Num> })}
      {method !== 'link' && <> · {t(method === 'paper' ? 'signedPaper' : 'signedAlone')}</>}
    </>
  )
}

function Signatures() {
  const { t } = useT()
  const { s, q, isDemo } = useLink()
  if (!s.signed) return null
  return (
    <Fold k="signed" icon={IMG.signedTitle} title={t('signedTitle')} tools={isDemo && <span className="demo-tag">{t('demoMark')}</span>}>
      <p className="soft signed-at">
        <SignedOn />. {t('signedKeep')}
      </p>
      <PdfButton what="contract" label={t('pdfSigned')} fileTitle={t('pdfFile', { n: 'C-' + q.number })} />
      <Declaration />
      <SigBoxes />
    </Fold>
  )
}

export function ContractDoc() {
  const { t } = useT()
  const { s, q, isSigned, act } = useLink()
  // Clauses start folded so the contract reads as a list of headings; a clause with an open
  // thread is always shown, whatever the reader folded. What is unfolded is kept in the page's
  // state, so it is still there after a look at the appendix.
  const allShown = q.clauses.every((c) => s.shown.includes(c.id))
  return (
    <>
      {isSigned && <Signatures />}
      <Fold k="keyFacts" icon={IMG.keyFacts} title={t('keyFacts')}>
        {/* the contract's own lines, in its language: the database built them from the agreed version */}
        <dl className="kv">
          {q.keyFacts.map((f, i) => (
            <div key={i}>
              <dt>{f.label}</dt>
              <dd>
                <FactText v={f.value} />
                {f.note && <span className="soft small"> · {f.note}</span>}
              </dd>
            </div>
          ))}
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
        <PartiesLine className="parties" />
        {q.clauses.map((c, i) => {
          const anchor = clauseAnchor(c.id)
          const isOpen = s.shown.includes(c.id) || s.open === anchor
          const notes = s.threads[anchor] ?? []
          return (
            <div key={c.id} className={isOpen ? 'clause on' : 'clause'} id={`ln-${anchor}`}>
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
                <ThreadButton id={anchor} />
                {s.open === anchor && <Thread id={anchor} placeholder={t('write')} />}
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
