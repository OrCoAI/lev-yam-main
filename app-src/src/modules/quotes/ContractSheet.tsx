// A contract as a document: what the contract screen's document tab shows and its print button
// prints. The cover holds the parties, "עיקרי ההסכם", the customer's declaration and the two
// signatures, as the customer page's PDF lays them out; the clauses follow. The document is written
// in Hebrew whatever language the screen is in. A contract the old page wrote keeps the words it
// was written in (המשכיר / השוכר). Its type scales with its own width, like the quote's sheet
// (quote-editor.css); on paper it runs on for as many pages as its clauses need.
import { termFacts, type ContractDoc } from './contract'
import { Drawn } from './link/ContractDoc'
import { dmy, Num } from './link/format'
import { translate } from './link/i18n'
import type { DictKey } from './link/i18n'
import { IMG } from './link/icons'
import { SheetFoot, SheetHead } from './QuoteSheet'
import type { Stroke } from './link/types'
import type { ContractRow, SignatureRow } from './types'

const t = (key: DictKey) => translate('he', key)

/** The words the document is built of: the customer page's, or the old page's for a contract it wrote. */
const WORDS = {
  now: {
    title: t('contractTitle'),
    parties: (company: string, customer: string) => (
      <>
        בין <b>{company}</b> (להלן: ״לב ים״) ובין <b>{customer || '________'}</b> (להלן: ״הלקוח״), הוסכם כדלקמן:
      </>
    ),
    facts: t('keyFacts'),
    declaration: 'הצהרת הלקוח',
    sigCustomer: t('sigYou'),
    sigUs: t('sigUs'),
  },
  old: {
    title: 'הסכם שכירות ושימוש',
    parties: (company: string, customer: string) => (
      <>
        בין <b>{company}</b> (להלן: ״המשכיר״) ובין <b>{customer || '________'}</b> (להלן: ״השוכר״), הוסכם כדלקמן:
      </>
    ),
    facts: 'טבלת פרטים לאירוע',
    declaration: 'הצהרת השוכר',
    sigCustomer: 'חתימת השוכר',
    sigUs: 'המשכיר',
  },
}

export default function ContractSheet({
  doc,
  row,
  strokes = null,
  method = null,
  ownerSignature,
}: {
  doc: ContractDoc
  row: ContractRow
  /** the signature the customer drew on the link, when it was signed there */
  strokes?: readonly Stroke[] | null
  /** how it was signed, when that is known: off paper, the copy prints the lines as the customer
   *  read them on the link; by Lev Yam alone, nothing on it reads as the customer's word */
  method?: SignatureRow['method'] | null
  /** Lev Yam's signature as the print is to carry it, or '': a PNG data URL, checked by the caller */
  ownerSignature: string
}) {
  const w = doc.legacy ? WORDS.old : WORDS.now
  const alone = method === 'owner'
  // signed off paper: the lines as the customer read them on the link; a paper for signing by hand (and
  // an old page's contract) carries all of them, the phone and e-mail and the lines left to fill in
  const facts = (method === 'link' || alone) && !doc.legacy ? termFacts(doc.facts) : doc.facts
  const date = doc.legacy ? doc.signDate : row.generated_date ? dmy(row.generated_date) : ''
  const signedLine = row.status === 'signed' && (
    <span className="cs-signed">
      ✓ {t('sSigned')}{row.signed_date && <> ב־<Num>{dmy(row.signed_date)}</Num></>}
    </span>
  )
  return (
    <div className="qs-wrap cs-wrap">
      <article className="qs cs" lang="he" dir="rtl">
        <div className="qs-top" />
        <div className="qs-body">
          <SheetHead title={w.title} number={row.contract_number} date={date} />

          <p className="cs-parties">{w.parties(doc.company, doc.customer)}</p>

          {facts.length > 0 && (
            <section className="cs-sect">
              <h2 className="cs-h">
                <img src={IMG.keyFacts} alt="" />
                {w.facts}
              </h2>
              <table className="cs-facts">
                <tbody>
                  {facts.map((f) => (
                    <tr key={f.key}>
                      <th scope="row">{f.label}</th>
                      <td dir="auto">{f.value}</td>
                      <td className="cs-note">{f.note}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </section>
          )}

          <section className="cs-sect cs-signing">
            <h2 className="cs-h">
              <img src={IMG.sign} alt="" />
              {alone ? t('signedTitle') : w.declaration}
            </h2>
            {!alone && <p className="cs-decl">{doc.declaration}</p>}
            <div className="cs-sigs">
              <div className="cs-sig">
                <small>{w.sigCustomer}</small>
                <b>{!alone && row.status === 'signed' && row.signed_name ? row.signed_name : doc.customer}</b>
                {strokes && strokes.length > 0 && <Drawn strokes={strokes} />}
                {alone ? <span>{t('signedAlone')}</span> : signedLine}
              </div>
              <div className="cs-sig">
                <small>
                  {w.sigUs}, {doc.company}
                </small>
                <b>{doc.signer}</b>
                {ownerSignature && <img src={ownerSignature} alt="" />}
                {alone && signedLine}
              </div>
            </div>
          </section>

          <section className="cs-sect">
            <h2 className="cs-h">
              <img src={IMG.clauses} alt="" />
              {t('clauses')}
            </h2>
            {doc.clauses.map((c, i) => (
              <div key={c.id} className="cs-clause">
                <h3>
                  <span className="ce-n">
                    <Num>{i + 1}</Num>
                  </span>
                  {c.title}
                </h3>
                <p>{c.text}</p>
              </div>
            ))}
          </section>
        </div>
        <SheetFoot />
      </article>
    </div>
  )
}
