// The month, the module's home: a dot per quote on a phone, its name on a wider screen, in its
// stage's colour (● before a name: Lev Yam's turn). A tap on a day lists its quotes beside it.
import { dbDate } from './format'
import { useQT } from './i18n'
import type { NextStep, QuoteRow } from './types'

/** names a day's cell has room for */
const NAMES = 3

export default function Calendar({
  today,
  month,
  day,
  quotes,
  board,
  onMonth,
  onDay,
}: {
  /** YYYY-MM-DD */
  today: string
  /** YYYY-MM */
  month: string
  day: string | null
  quotes: QuoteRow[]
  board: Record<string, NextStep>
  onMonth: (month: string) => void
  onDay: (day: string | null) => void
}) {
  const qt = useQT()
  const [y, m] = month.split('-').map(Number)
  const byDate = new Map<string | null, QuoteRow[]>()
  for (const q of quotes) byDate.set(q.event_date, [...(byDate.get(q.event_date) ?? []), q])
  const go = (by: number) => onMonth(dbDate(new Date(y, m - 1 + by, 1)).slice(0, 7))
  const blanks = new Date(y, m - 1, 1).getDay() // 0 = Sunday
  const days = new Date(y, m, 0).getDate()

  return (
    <section className="q-card">
      <div className="cal-header">
        <h2 className="cal-title">
          {qt.months[m - 1]} <span className="q-num">{y}</span>
        </h2>
        <div className="cal-nav">
          <button type="button" onClick={() => go(-1)} aria-label={qt.prevMonth}>
            ›
          </button>
          <button type="button" onClick={() => onMonth(today.slice(0, 7))}>
            {qt.today}
          </button>
          <button type="button" onClick={() => go(1)} aria-label={qt.nextMonth}>
            ‹
          </button>
        </div>
      </div>
      <div className="cal-grid">
        {qt.dow.map((d) => (
          <span key={d} className="cal-dow">
            {d}
          </span>
        ))}
        {Array.from({ length: blanks }, (_, i) => (
          <span key={`b${i}`} />
        ))}
        {Array.from({ length: days }, (_, i) => {
          const date = dbDate(new Date(y, m - 1, i + 1))
          const here = byDate.get(date) ?? []
          return (
            <button
              key={date}
              type="button"
              className={date === today ? 'cal-day cal-today' : 'cal-day'}
              aria-pressed={day === date}
              aria-current={date === today ? 'date' : undefined}
              aria-label={qt.dayAria(`${i + 1} ${qt.months[m - 1]}`, here.length)}
              onClick={() => onDay(day === date ? null : date)}
            >
              <span className="cal-num">{i + 1}</span>
              <span className="cal-dots">
                {here.map((q) => (
                  <span key={q.id} className="s-dot" data-s={board[q.id].stage} />
                ))}
              </span>
              <span className="cal-names">
                {here.slice(0, NAMES).map((q) => (
                  <span key={q.id} className="q-pill cal-name" data-s={board[q.id].stage}>
                    {board[q.id].who === 'us' && '● '}
                    {q.customer_name}
                  </span>
                ))}
                {here.length > NAMES && <small>+{here.length - NAMES}</small>}
              </span>
            </button>
          )
        })}
      </div>
    </section>
  )
}
