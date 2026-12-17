// The four-step tracker (ADR 0091): approve the quote → sign the agreement → deposit → full payment.
import { useT, type DictKey } from './i18n'
import { TickIcon } from './icons'
import { useLink } from './store'
import { currentStep } from './view'

const STEP_KEYS: DictKey[] = ['step1', 'step2', 'step3', 'step4']

export function Steps() {
  const { t } = useT()
  const { s } = useLink()
  const now = currentStep(s.view)
  return (
    <ol className="steps" aria-label={t('stepsAria')}>
      {STEP_KEYS.map((k, i) => (
        <li key={k} data-s={i < now ? 'done' : i === now ? 'now' : ''} aria-current={i === now ? 'step' : undefined}>
          <span className="step-n">{i < now ? <TickIcon /> : i + 1}</span>
          <span>{t(k)}</span>
        </li>
      ))}
    </ol>
  )
}
