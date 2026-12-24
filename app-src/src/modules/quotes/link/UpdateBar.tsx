// The bar under the header when Lev Yam changed the quote while its page was open: a newer version
// is on the page now, or it waits because the customer is in the middle of something.
import { Num } from './format'
import { useT } from './i18n'

export type Update = { kind: 'shown'; version: number } | { kind: 'waits' }

export function UpdateBar({ news, onLoad, onClose }: { news: Update; onLoad: () => void; onClose: () => void }) {
  const { t, tn } = useT()
  const waits = news.kind === 'waits'
  return (
    <div className="news gutter" role="status">
      <div className="wrap">
        <span>{waits ? t('newsWaits') : tn('newsShown', { v: <Num>{news.version}</Num> })}</span>
        <button type="button" onClick={waits ? onLoad : onClose}>
          {t(waits ? 'newsLoad' : 'newsOk')}
        </button>
      </div>
    </div>
  )
}
