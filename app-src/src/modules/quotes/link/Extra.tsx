// Questions and messages: the four newest across all threads, a general question, WhatsApp.
// Once signed the section folds (Fold). The PDF buttons live in the documents (QuoteDoc, ContractDoc).
import { WaLink } from './format'
import { useT } from './i18n'
import { Fold } from './Fold'
import { IMG } from './icons'
import { useLink } from './store'
import { authorOf, Thread } from './Thread'
import { hasContract } from './view'

export function Extra() {
  const { t } = useT()
  const { s, q, canWrite, label, act } = useLink()
  const feed = Object.entries(s.threads)
    .flatMap(([id, list]) => list.map((m, i) => ({ id, m, key: `${id}-${i}` })))
    .sort((x, y) => y.m.seq - x.m.seq)
    .slice(0, 4)
  return (
    <Fold k="talk" early={hasContract(s.view)} icon={IMG.talk} title={t('talk')}>
      <div className="feed">
        {feed.length ? (
          feed.map(({ id, m, key }) => (
            <button key={key} type="button" onClick={() => act.gotoThread(id)}>
              <span className="where">
                {label(id)}
                {m.isNew && <span className="tag">{t('isNew')}</span>}
              </span>
              <span className="what">
                {authorOf(m, t)}: {m.text}
              </span>
            </button>
          ))
        ) : (
          <p className="small soft">{t('talkEmpty')}</p>
        )}
      </div>
      <div className="help">
        {canWrite && (
          <button className="btn ghost sm" type="button" aria-expanded={s.open === 'general'} onClick={() => act.toggleThread('general')}>
            {t('general')}
          </button>
        )}
        <WaLink className="btn ghost sm" text={t(hasContract(s.view) ? 'waAskContract' : 'waAskQuote', { n: q.number })}>
          {t('wa')}
        </WaLink>
      </div>
      {s.open === 'general' && <Thread id="general" placeholder={t('generalWrite')} />}
    </Fold>
  )
}
