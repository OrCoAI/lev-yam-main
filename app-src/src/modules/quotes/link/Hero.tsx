// The title block, straight on the page: which document this is, for whom, and when.
import { dmy, hoursOf, Num } from './format'
import { useT } from './i18n'
import { BackIcon, Wave } from './icons'
import { useLink } from './store'
import { hasContract } from './view'

function HeroFacts() {
  const { t, lang } = useT()
  const { q } = useLink()
  const day = new Date(`${q.date}T12:00:00`)
  // a date that does not parse gets the plain "date" label instead of a weekday
  const weekday = Number.isNaN(day.getTime()) ? '' : day.toLocaleDateString(lang === 'he' ? 'he-IL' : 'ar', { weekday: 'long' })
  return (
    <dl className="hero-facts">
      <div>
        <dt>{weekday || t('date')}</dt>
        <dd><Num>{dmy(q.date)}</Num></dd>
      </div>
      <div>
        <dt>{t('hours')}</dt>
        <dd><Num>{hoursOf(q)}</Num></dd>
      </div>
      <div>
        <dt>{t('guests')}</dt>
        <dd><Num>{q.guests}</Num></dd>
      </div>
    </dl>
  )
}

export function Hero() {
  const { t, tn } = useT()
  const { s, q, isSigned, isContractDoc, act } = useLink()

  if (isContractDoc) {
    return (
      <div className="hero">
        <p className="meta">
          {t('contract')} <Num>C-{q.number}</Num>
          {isSigned && <> · <span className="tag ok">{t('sSigned')}</span></>}
        </p>
        <h1>{t('contractTitle')}</h1>
        <p className="hero-for">{tn('parties', { c: q.customer })}</p>
        <Wave />
        <HeroFacts />
      </div>
    )
  }

  const appendix = hasContract(s.view)
  return (
    <div className="hero">
      {appendix && (
        <button className="link-btn" type="button" onClick={() => act.setSub('contract')}>
          <BackIcon />
          <span>{t('backContract')}</span>
        </button>
      )}
      <p className="meta">
        {appendix ? (
          t('appendix', { v: q.version })
        ) : (
          <>
            {t('quote')} <Num>{q.number}</Num> · {t('version')} <Num>{q.version}</Num> · {t('updatedOn')} <Num>{q.updated}</Num>
          </>
        )}
      </p>
      <h1>{q.type}</h1>
      <p className="hero-for">{q.customer}</p>
      <Wave />
      <HeroFacts />
      {s.view === 'quote' && (
        <>
          {/* a function, so a `$&` in a name is the name and not a replacement pattern */}
          <p className="greet">{q.greeting.replace('{name}', () => q.contact)}</p>
          {q.changeNote && (
            <p className="changed">
              <span className="tag">{t('changedTag', { v: q.version })}</span>
              <span>{q.changeNote}</span>
            </p>
          )}
        </>
      )}
    </div>
  )
}
