// The quote screen's first card: whose turn it is and what to do, with the button that goes there —
// and under it where the customer stands. Both from the board's answer (72_quotes_board.sql).
import { Link } from 'react-router-dom'
import { useI18n } from '../../lib/i18n'
import { customerAt, CLOSES, PLACE, stepFacts, type Place } from './board'
import { useQT } from './i18n'
import { translate } from './link/i18n'
import { TickIcon } from './link/icons'
import { linkUrl, waUrl } from './share-url'
import { StepTitle } from './StagePills'
import type { Gap, NextStep, QuoteRow } from './types'

interface Props {
  row: QuoteRow
  next: NextStep
  /** the places this user can go to from here */
  can: (place: Place) => boolean
  onGo: (place: Exclude<Place, 'contract'>) => void
  /** the customer's open link, to remind them with; null when there is none to send */
  token: string | null
  /** close the quote, or open it again; none without the permission */
  onClose?: (closed: boolean) => void
}

export default function NextCard({ row, next, can, onGo, token, onClose }: Props) {
  const qt = useQT()
  const text = qt.step[next.step]
  const place = PLACE[next.step]
  const closes = CLOSES[next.step]
  const remind = next.step === 'sign' ? qt.remindSign : qt.remindApprove
  return (
    <section className="qe-next" data-w={next.who} data-late={next.late || undefined}>
      <div>
        <span className="qe-next-l">{qt.turnCard[next.who]}</span>
        <h2>
          <StepTitle next={next} />
        </h2>
        <p>{text.sub(stepFacts(next))}</p>
      </div>
      {place && can(place) ? (
        place === 'contract' ? (
          <Link className="btn-primary" to={`/quotes/${row.id}/contract`}>
            {text.go}
          </Link>
        ) : (
          <button type="button" className="btn-primary" onClick={() => onGo(place)}>
            {text.go}
          </button>
        )
      ) : next.who === 'customer' && token ? (
        <a className="btn-ghost" href={waUrl(row.phone, remind(row.contact_person.trim(), linkUrl(token)))} target="_blank" rel="noopener noreferrer">
          {qt.remind}
        </a>
      ) : null}
      {onClose && closes !== undefined && (
        <button type="button" className={next.step === 'close' ? 'btn-primary' : 'btn-ghost'} onClick={() => onClose(closes)}>
          {closes ? qt.closeQuote : qt.reopenQuote}
        </button>
      )}
    </section>
  )
}

/** The loudest thing on the quote screen: what Lev Yam sees here is not what the customer has. */
export function GapAlert({ gap, next, onGo }: { gap: Gap; next: NextStep; onGo?: () => void }) {
  const qt = useQT()
  const text = qt.gap[gap]
  return (
    <section className="qe-gap" data-g={gap} role="alert">
      <div>
        <h2>{text.title}</h2>
        <p>{text.sub(next.version ?? 0, next.seen)}</p>
      </div>
      {onGo && (
        <button type="button" className="btn-primary" onClick={onGo}>
          {text.go}
        </button>
      )}
    </section>
  )
}

export function Track({ next, hasDeposit }: { next: NextStep; hasDeposit: boolean }) {
  const qt = useQT()
  const { lang } = useI18n()
  const { steps, now } = customerAt(next.stage, hasDeposit)
  return (
    <section className="qe-card qe-track">
      <div className="qe-hint">{next.stage === 'declined' ? qt.step.declined.title : now < 0 ? qt.trackBefore : now >= steps.length ? qt.trackAll : qt.track}</div>
      <ol>
        {steps.map((k, i) => (
          <li key={k} data-s={i < now ? 'done' : i === now ? 'now' : undefined} aria-current={i === now ? 'step' : undefined}>
            <span className="qe-track-n">{i < now ? <TickIcon /> : i + 1}</span>
            <span>{translate(lang, k)}</span>
          </li>
        ))}
      </ol>
    </section>
  )
}
