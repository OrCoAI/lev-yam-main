// The quote as a document: event details, the three verticals, the price summary, the terms.
import { Extra } from './Extra'
import { Facts } from './Facts'
import { termsOf } from './format'
import { useT } from './i18n'
import { PdfButton } from './PdfButton'
import { PriceSummary } from './PriceSummary'
import { useLink } from './store'
import { Vertical } from './Vertical'

export function QuoteDoc() {
  const { t } = useT()
  const { q, canWrite } = useLink()
  return (
    <>
      <Facts />
      <div className="group-h">
        <h2 className="t">{t('breakdown')}</h2>
        {canWrite && <span className="hint">{t('lineHint')}</span>}
      </div>
      {q.verticals.map((v) => (
        <Vertical key={v.key} vertical={v} />
      ))}
      <PriceSummary />
      <PdfButton what="quote" label={t('pdfOffer')} fileTitle={t('pdfQuoteFile', { n: q.number, v: q.version })} />
      <div id="extra">
        <Extra />
      </div>
      <section className="sheet terms">
        <details>
          <summary>{t('terms')}</summary>
          <p>{termsOf(q)}</p>
        </details>
        <details>
          <summary>{t('cancel')}</summary>
          <p>{q.cancel}</p>
        </details>
      </section>
    </>
  )
}
