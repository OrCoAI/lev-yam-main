// The bold price summary. The discount row is shown only when there is a discount (ADR 0091).
import { PayRows } from './ActionCard'
import { money, Nis, Num } from './format'
import { useT } from './i18n'
import { Wave } from './icons'
import { useLink } from './store'

export function PriceSummary() {
  const { t, lang } = useT()
  const { q, tot } = useLink()
  return (
    <section className="sheet sum">
      <div className="sum-head">
        <h2>{t('summary')}</h2>
        <Wave />
      </div>
      <div className="sum-rows">
        {q.verticals.map((v) => (
          <div key={v.key} className="sum-row">
            <span className="lab">{v[lang]}</span>
            <span className="val"><Nis n={tot.byVertical[v.key] ?? 0} /></span>
          </div>
        ))}
        {tot.discount ? (
          <>
            <div className="sum-row rule">
              <span className="lab">{t('subtotal')}</span>
              <span className="val"><Nis n={tot.subtotal} /></span>
            </div>
            <div className="sum-row disc">
              <span className="lab">{t('discount', { p: q.discountPct })}</span>
              <span className="val"><Num>−₪{money(tot.discount)}</Num></span>
            </div>
            <div className="sum-row">
              <span className="lab">{t('before')}</span>
              <span className="val"><Nis n={tot.net} /></span>
            </div>
          </>
        ) : (
          <div className="sum-row rule">
            <span className="lab">{t('before')}</span>
            <span className="val"><Nis n={tot.net} /></span>
          </div>
        )}
        <div className="sum-row">
          <span className="lab">{t('vat', { p: Math.round(q.vat * 100) })}</span>
          <span className="val"><Nis n={tot.vat} /></span>
        </div>
      </div>
      <div className="sum-total">
        <span className="lab">
          {t('total')}
          <small>{t('inclVat')}</small>
        </span>
        <span className="val"><Nis n={tot.total} /></span>
      </div>
      <div className="sum-pay">
        <h3>{t('payTitle')}</h3>
        <PayRows />
      </div>
    </section>
  )
}
