// The step tracker (ADR 0091): approve the quote → sign the agreement → deposit → full payment.
import { useT } from './i18n'
import { TickIcon } from './icons'
import { useSteps } from './view'

export function Steps() {
  const { t } = useT()
  const { labels, now } = useSteps()
  return (
    <ol className="steps" aria-label={t('stepsAria')}>
      {labels.map((k, i) => (
        <li key={k} data-s={i < now ? 'done' : i === now ? 'now' : ''} aria-current={i === now ? 'step' : undefined}>
          <span className="step-n">{i < now ? <TickIcon /> : i + 1}</span>
          <span>{t(k)}</span>
        </li>
      ))}
    </ol>
  )
}
