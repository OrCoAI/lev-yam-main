// The quote as a document: event details, the three verticals, the price summary, the terms.
import { Facts } from './Facts'
import { useT } from './i18n'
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
      <section className="sheet terms">
        <details>
          <summary>{t('terms')}</summary>
          <p>{q.terms}</p>
        </details>
        <details>
          <summary>{t('cancel')}</summary>
          <p>{q.cancel}</p>
        </details>
      </section>
    </>
  )
}
