// What a link that opens nothing shows: no data, one way to reach Lev Yam. A plain link — the
// page carries no analytics (ADR 0083). The same card says the quote is on its way, or that it
// could not be read (offline, too many asks): those offer to try again.
import { WaLink } from './format'
import { useT } from './i18n'

/** closed: unknown, switched off, replaced or over · loading: asking for it · failed: no readable answer */
export type CardKind = 'closed' | 'loading' | 'failed'

export function ClosedCard({ kind = 'closed', onRetry }: { kind?: CardKind; onRetry?: () => void }) {
  const { t } = useT()
  if (kind === 'loading') {
    return (
      <section className="now closed" aria-busy="true">
        <div className="now-top">
          <p>{t('loadingQuote')}</p>
        </div>
      </section>
    )
  }
  const failed = kind === 'failed'
  return (
    <section className="now closed" data-tone="warm">
      <div className="now-top">
        <h1>{t(failed ? 'failT' : 'closedT')}</h1>
        <p>{t(failed ? 'failB' : 'closedB')}</p>
      </div>
      <div className="now-body">
        {failed && onRetry && (
          <button className="btn cta wide" type="button" onClick={onRetry}>
            {t('retry')}
          </button>
        )}
        <WaLink className={failed ? 'btn ghost wide' : 'btn cta wide'} text={t(failed ? 'waAskQuoteLink' : 'waClosed')}>
          {t('wa')}
        </WaLink>
      </div>
    </section>
  )
}
