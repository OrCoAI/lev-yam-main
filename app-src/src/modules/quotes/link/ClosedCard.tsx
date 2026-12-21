// What an unknown, switched-off or replaced link shows: no data, one way to reach Lev Yam.
// A plain link — the page carries no analytics (ADR 0083).
import { WaLink } from './format'
import { useT } from './i18n'

export function ClosedCard() {
  const { t } = useT()
  return (
    <section className="now closed" data-tone="warm">
      <div className="now-top">
        <h1>{t('closedT')}</h1>
        <p>{t('closedB')}</p>
      </div>
      <div className="now-body">
        <WaLink className="btn cta wide" text={t('waClosed')}>
          {t('wa')}
        </WaLink>
      </div>
    </section>
  )
}
