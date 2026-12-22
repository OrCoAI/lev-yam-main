// The paper: what a PDF of this page holds. It is laid out for A4 on its own and never shown on
// screen, so the page can fold, hide and reorder for a phone while the PDF stays one designed
// document. One of three, by where the customer is and which button was pressed (print.ts):
// the open quote; the contract with the agreed quote after it; the agreed quote alone.
import { memo, type ReactNode } from 'react'
import { SigBoxes } from './ContractDoc'
import { FACT_KEYS, factVal } from './Facts'
import { dmy, hoursOf, Nis, Num, termsOf, WA_DISPLAY } from './format'
import { useT } from './i18n'
import { IMG, LOGO, LOGO_PAPER, Wave } from './icons'
import { PriceSummary } from './PriceSummary'
import { useLink } from './store'
import { Vertical } from './Vertical'
import { hasContract, usePayLines, useVatWord } from './view'

/** The facts under a quote's title. The customer and the kind of event are the title itself, so they are not said twice. */
const COVER_FACTS = FACT_KEYS.filter((k) => k !== 'customer' && k !== 'type')

// A document's first page has to hold on whatever paper and margins the browser prints with. Only
// Chromium prints the page link.css asks for (A4, its margins) and tells the page its height (100vh
// is the page's area): there the first page keeps its full size and spreads what is left of the page
// between its blocks. Every other browser (Safari on a phone above all) may print on Letter or add
// its own margins, header and footer, and is not told: there the first page is compact, about
// 200mm (210mm with a long title or customer), and still fits Safari's print on Letter with half an
// inch of margins added to ours. (`userAgentData` exists on https pages only: on
// plain http, a LAN address in testing, Chromium gets the compact page too.)
const FULL = 'userAgentData' in navigator

// A zigzag's teeth are counted from its length on paper, so a tooth is as long on every side of
// every stamp. The lengths are link.css's, in mm: change one there, change it here.
const TOOTH_MM = 3.5
const teethIn = (mm: number): number => Math.round(mm / TOOTH_MM)
/** A4 less the page's side margins (@page) */
const PAGE_W = teethIn(180)
/** the title stamp (.pd-title), and the lower one of a contract's first page (.short) */
const TITLE_H = teethIn(FULL ? 72 : 52)
const TITLE_SHORT_H = teethIn(FULL ? 64 : 46)
/** a signature box (.pd .sig): half the page less the gap between the two */
const SIG_W = teethIn(87)
const SIG_H = teethIn(FULL ? 40 : 35)

type Pt = readonly [x: number, y: number]

/** how far a tooth reaches to each side of its line, in teeth */
const REACH = 0.3

/** `n` teeth from `[x, y]`: `[sx, sy]` is one tooth along the line, `[ox, oy]` the side its first point leans to. */
const teeth = (n: number, [x, y]: Pt, [sx, sy]: Pt, [ox, oy]: Pt): string => {
  const at = (along: number, across: number): string => `L${+(x + sx * along + ox * across).toFixed(2)} ${+(y + sy * along + oy * across).toFixed(2)}`
  return Array.from({ length: n }, (_, i) => at(i + 0.25, REACH) + at(i + 0.75, -REACH)).join('')
}

// A zigzag is drawn as a path and stretched to its box: a drawn path stays a sharp line in a PDF at
// any zoom, where a tiled picture of one (a background, a border image) is printed as a blur.
const STROKE = { strokeWidth: 1.5, strokeLinejoin: 'round', vectorEffect: 'non-scaling-stroke' } as const

/** The zigzag rule, across the page. Drawn once: the paper renders again on every change of the page. */
const Zig = memo(function Zig() {
  const n = PAGE_W
  return (
    <svg className="pd-zig" viewBox={`0 0 ${n} 1`} preserveAspectRatio="none" aria-hidden="true">
      <path d={`M0 .5${teeth(n, [0, 0.5], [1, 0], [0, -1])}L${n} .5`} {...STROKE} />
    </svg>
  )
})

/** A stamp's edge: one closed zigzag, the stamp's cream inside it. `across` and `down` are its teeth. */
const Frame = memo(function Frame({ across, down }: { across: number; down: number }) {
  const [l, t, r, b] = [REACH, REACH, across + REACH, down + REACH]
  const d = `M${l} ${t}${teeth(across, [l, t], [1, 0], [0, -1])}L${r} ${t}${teeth(down, [r, t], [0, 1], [1, 0])}L${r} ${b}${teeth(across, [r, b], [-1, 0], [0, 1])}L${l} ${b}${teeth(down, [l, b], [0, -1], [-1, 0])}Z`
  return (
    <svg className="pd-zz" viewBox={`0 0 ${r + REACH} ${b + REACH}`} preserveAspectRatio="none" aria-hidden="true">
      <path d={d} {...STROKE} />
    </svg>
  )
})

/** The letterhead: the logo, the venue's line, and which document this is (its numbers and dates). */
function Letterhead({ ids }: { ids: [label: string, value: string | number][] }) {
  const { t } = useT()
  const { isDemo } = useLink()
  return (
    <>
      <header className="pd-head">
        <img className="pd-logo" src={LOGO_PAPER} alt="" />
        <p className="pd-tag">{t('tag')}</p>
        {/* a demo's paper says so on its first page, as the demo's screen does in its strip */}
        {isDemo && <span className="demo-tag">{t('demoMark')}</span>}
        <dl className="pd-ids">
          {ids.map(([label, value]) => (
            <div key={label}>
              <dt>{label}</dt>
              <dd>
                <Num>{value}</Num>
              </dd>
            </div>
          ))}
        </dl>
      </header>
      <Zig />
    </>
  )
}

/** The title, framed like the brand's stamp. `short`: a lower stamp, for a first page that holds more under it. */
function TitleStamp({ eyebrow, title, sub, short = false }: { eyebrow: ReactNode; title: string; sub: string; short?: boolean }) {
  return (
    <div className={short ? 'pd-title short' : 'pd-title'}>
      <Frame across={PAGE_W} down={short ? TITLE_SHORT_H : TITLE_H} />
      <p className="pd-eyebrow">{eyebrow}</p>
      <h1>{title}</h1>
      <p className="pd-for">{sub}</p>
      <Wave />
    </div>
  )
}

/** A section's heading band: its number in the document, its title, its icons. */
function Band({ title, icons, note }: { title: string; icons: string[]; note?: ReactNode }) {
  return (
    <div className="pd-band">
      <span className="pd-n" />
      <h2>{title}</h2>
      {note && <span className="pd-note">{note}</span>}
      <span className="pd-icons">
        {icons.map((src) => (
          <img key={src} src={src} alt="" />
        ))}
      </span>
    </div>
  )
}

function Tile({ label, wide = false, children }: { label: string; wide?: boolean; children: ReactNode }) {
  return (
    <div className={wide ? 'pd-tile wide' : 'pd-tile'}>
      <dt>{label}</dt>
      <dd>{children}</dd>
    </div>
  )
}

function Details() {
  const { t } = useT()
  const { q } = useLink()
  return (
    <section>
      <Band title={t('details')} icons={[IMG.details]} />
      <dl className="pd-tiles">
        {COVER_FACTS.map((k) => (
          <Tile key={k} label={t(k)}>
            {factVal(q, k)}
          </Tile>
        ))}
      </dl>
    </section>
  )
}

/** What the quote holds, a card per vertical: its icon, its name, what it comes to. */
function Included() {
  const { lang } = useT()
  const { q, tot } = useLink()
  return (
    <div className="pd-inc">
      {q.verticals.map((v) => (
        <div key={v.key} data-v={v.key}>
          <img src={IMG[v.key]} alt="" />
          <span>{v[lang]}</span>
          <b>
            <Nis n={tot.byVertical[v.key] ?? 0} />
          </b>
        </div>
      ))}
    </div>
  )
}

/** The bottom line, on the quote's cover: the total, until when an open quote holds (or when it ran out), and the two payments. */
function TotalCallout({ agreed }: { agreed: boolean }) {
  const { t, tn } = useT()
  const { s, q, tot } = useLink()
  const pay = usePayLines()
  const vatWord = useVatWord()
  return (
    <div className="pd-total">
      <div>
        <div>
          <b>{t('total')}</b>
          <p>
            {vatWord}
            {!agreed && q.validUntil && <> · {tn(s.view === 'expired' ? 'nowExpiredT' : 'validLine', { d: <Num>{q.validUntil}</Num> })}</>}
          </p>
        </div>
        <strong>
          <Nis n={tot.total} />
        </strong>
      </div>
      <dl>
        {pay.map((row) => (
          <div key={row.key}>
            <dt>{row.label}</dt>
            <dd>
              <Nis n={row.n} />
            </dd>
          </div>
        ))}
      </dl>
    </div>
  )
}

/** The space between two blocks of a first page: the page's spare height, shared out (FULL), or a fixed gap. */
const Gap = () => <i className="pd-gap" aria-hidden="true" />

/** The quote's first page: whose event, when, what it holds and what it comes to. */
function QuoteCover({ agreed }: { agreed: boolean }) {
  const { t } = useT()
  const { s, q } = useLink()
  return (
    <div className="pd-cover">
      <Letterhead ids={[[t('quote'), q.number], [t('version'), q.version], agreed ? [t('contract'), `C-${q.number}`] : [t('updatedOn'), q.updated]]} />
      <TitleStamp
        eyebrow={
          <>
            {t(agreed ? 'agreedQuote' : 'quote')}
            {s.view === 'expired' && <span className="pd-chip">{t('sExpired')}</span>}
          </>
        }
        title={q.type}
        sub={q.customer}
      />
      <Gap />
      <Details />
      <Gap />
      <Included />
      <TotalCallout agreed={agreed} />
    </div>
  )
}

function KeyFacts() {
  const { t, tn } = useT()
  const vatWord = useVatWord()
  const { q, tot } = useLink()
  return (
    <section>
      <Band title={t('keyFacts')} icons={[IMG.keyFacts]} />
      <dl className="pd-tiles">
        <Tile label={t('type')}>{q.type}</Tile>
        <Tile label={t('date')}>
          <Num>{dmy(q.date)}</Num>
        </Tile>
        <Tile label={t('hours')}>
          <Num>{hoursOf(q)}</Num>
        </Tile>
        <Tile label={t('guests')}>
          <Num>{q.guests}</Num>
        </Tile>
        <Tile label={t('price')}>
          <Nis n={tot.total} /> <small>{vatWord}</small>
        </Tile>
        <Tile label={t('pay')} wide>
          {tn('payVal', { p: q.depositPct, d: <Num>{q.depositDue}</Num> })}
        </Tile>
      </dl>
    </section>
  )
}

/**
 * The signatures: as they were drawn once signed, and until then two empty boxes to sign on paper.
 * Signed is the page's own `isSigned`, as on screen: a signing the page no longer shows is not printed.
 */
function Signatures() {
  const { t, tn } = useT()
  const { s, isSigned } = useLink()
  const frame = <Frame across={SIG_W} down={SIG_H} />
  return (
    <section>
      {isSigned && s.signed ? (
        <>
          <Band title={t('signedTitle')} icons={[IMG.signedTitle]} note={tn('signedOn', { d: <Num>{s.signed.d}</Num>, t: <Num>{s.signed.t}</Num> })} />
          <SigBoxes frame={frame} />
        </>
      ) : (
        <>
          <Band title={t('sign')} icons={[IMG.sign]} />
          <div className="sigs">
            {(['sigYou', 'sigUs'] as const).map((k) => (
              <div key={k} className="sig blank">
                {frame}
                <div className="small soft">{t(k)}</div>
              </div>
            ))}
          </div>
        </>
      )}
    </section>
  )
}

function Clauses() {
  const { t } = useT()
  const { q } = useLink()
  return (
    <section className="pd-new">
      <Band title={t('clauses')} icons={[IMG.clauses]} />
      {q.clauses.map((c, i) => (
        <div key={c.id} className="pd-clause">
          <h3>
            <span className="clause-n">
              <Num>{i + 1}</Num>
            </span>
            {c.t}
          </h3>
          <p>{c.p}</p>
        </div>
      ))}
    </section>
  )
}

/** The quote's lines by vertical. `agreed`: it is the quote a contract was made from, and says which version. */
function Breakdown({ agreed }: { agreed: boolean }) {
  const { t } = useT()
  const { q } = useLink()
  return (
    <section className="pd-new">
      <Band
        title={t(agreed ? 'agreedQuote' : 'breakdown')}
        icons={q.verticals.map((v) => IMG[v.key])}
        note={
          agreed && (
            <>
              {t('quote')} <Num>{q.number}</Num> · {t('version')} <Num>{q.version}</Num>
            </>
          )
        }
      />
      {q.verticals.map((v) => (
        <Vertical key={v.key} vertical={v} paper />
      ))}
    </section>
  )
}

/** The price summary with the quote's terms under it: the fine print belongs with the price. */
function SummaryAndTerms() {
  const { t } = useT()
  const { q } = useLink()
  return (
    <section className="pd-new">
      <Band title={t('summary')} icons={[IMG.summary]} />
      <PriceSummary />
      <div className="pd-terms">
        <div>
          <h3>{t('terms')}</h3>
          <p>{termsOf(q)}</p>
        </div>
        <div>
          <h3>{t('cancel')}</h3>
          <p>{q.cancel}</p>
        </div>
      </div>
    </section>
  )
}

/** The paper's last lines: who it is from and how to reach them. */
function Closing() {
  const { t } = useT()
  return (
    <footer className="pd-end">
      <Zig />
      <div>
        <img src={LOGO} alt="" />
        <p>
          <b>{t('levyam')}</b>
          {t('tag')}
        </p>
        <p>
          WhatsApp <Num>{WA_DISPLAY}</Num>
          <span>info@levyam.com</span>
          <span>levyam.com</span>
        </p>
      </div>
    </footer>
  )
}

/** The contract's own pages: its cover (the parties, the key facts, the signatures), then the clauses. */
function ContractPages() {
  const { t } = useT()
  const { q, isSigned } = useLink()
  return (
    <>
      <div className="pd-cover">
        <Letterhead ids={[[t('contract'), `C-${q.number}`], [t('quote'), q.number], [t('version'), q.version]]} />
        <TitleStamp
          eyebrow={
            <>
              {t('contract')} <Num>C-{q.number}</Num>
              {isSigned && <span className="pd-chip">{t('sSigned')}</span>}
            </>
          }
          title={t('contractTitle')}
          sub={t('parties', { c: q.customer })}
          short
        />
        <Gap />
        <KeyFacts />
        <Gap />
        <Signatures />
      </div>
      <Clauses />
    </>
  )
}

// Until a contract exists the paper is the quote. Once it does, the paper is the contract with the
// agreed quote after it, and the agreed quote alone (its own button, or a print while the customer
// is looking at it) opens with the quote's own cover and leaves the contract's pages out: link.css
// decides which, from html[data-print] and `data-sub`.
export function PrintDoc() {
  const { s } = useLink()
  const agreed = hasContract(s.view)
  return (
    <div className={FULL ? 'pd full' : 'pd'} data-sub={agreed ? s.sub : undefined}>
      {agreed && (
        <div className="pd-of-contract">
          <ContractPages />
        </div>
      )}
      <div className="pd-of-quote">
        <QuoteCover agreed={agreed} />
      </div>
      <Breakdown agreed={agreed} />
      <SummaryAndTerms />
      <Closing />
    </div>
  )
}
