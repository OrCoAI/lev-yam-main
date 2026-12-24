// The home's lists: what Lev Yam has to do now, and the quotes of a day (or the events coming up).
import { useState } from 'react'
import { Link } from 'react-router-dom'
import { formatDate } from './format'
import { useQT } from './i18n'
import { Nis, Num } from './link/format'
import { GapPill, NewPill, StagePill, StepLine, StepTitle } from './StagePills'
import type { NextStep, QuoteRow } from './types'

type Board = Record<string, NextStep>

/** as many as fit above the calendar on a phone; the rest open on a tap */
const TODO_FIRST = 4

export function TodoCard({ todo, board }: { todo: QuoteRow[]; board: Board }) {
  const qt = useQT()
  const [open, setOpen] = useState(true)
  const [all, setAll] = useState(false)
  const shown = all ? todo : todo.slice(0, TODO_FIRST)
  return (
    <section className="q-card q-todo">
      <h2>
        <button type="button" className="q-todo-t" aria-expanded={open} onClick={() => setOpen(!open)}>
          <span>{qt.todoTitle}</span>
          {todo.length > 0 && <span className="q-turn">{todo.length}</span>}
          <span className="q-todo-chev">
            {open ? qt.todoClose : qt.todoOpen} <span aria-hidden="true">{open ? '▴' : '▾'}</span>
          </span>
        </button>
      </h2>
      {open &&
        (todo.length === 0 ? (
          <p className="q-none-line">{qt.todoEmpty}</p>
        ) : (
          <div className="q-todo-list">
            {shown.map((q) => (
              // a message to answer opens on the conversation it is in
              <Link key={q.id} className="q-todo-row" to={`/quotes/${q.id}`} state={board[q.id].step === 'answer' ? { place: 'talk' } : undefined}>
                <b>
                  <StepTitle next={board[q.id]} /> <GapPill next={board[q.id]} />
                </b>
                <small>
                  {q.customer_name}
                  {q.event_type && ` · ${q.event_type}`} · {q.event_date ? <Num>{formatDate(q.event_date)}</Num> : qt.noDate}
                </small>
                <span className="q-todo-go">{qt.openIt} ‹</span>
              </Link>
            ))}
          </div>
        ))}
      {open && shown.length < todo.length && (
        <button type="button" className="q-more" onClick={() => setAll(true)}>
          {qt.todoMore(todo.length - shown.length)}
        </button>
      )}
    </section>
  )
}

export function QuoteLine({ q, next }: { q: QuoteRow; next: NextStep }) {
  const qt = useQT()
  return (
    <Link className="q-line" to={`/quotes/${q.id}`}>
      <span className="q-line-main">
        <b>{q.customer_name || '—'}</b>
        <StagePill stage={next.stage} />
        <NewPill next={next} />
        <GapPill next={next} />
      </span>
      <span className="q-line-sub">
        <Num>{q.quote_number}</Num>
        {q.event_type && ` · ${q.event_type}`}
        {q.event_date && (
          <>
            {' · '}
            <Num>{formatDate(q.event_date)}</Num>
          </>
        )}
        {q.guests && ` · ${q.guests} ${qt.guestsSuffix}`}
      </span>
      <span className="q-line-amt">{q.final_price ? <Nis n={q.final_price} /> : '—'}</span>
      <StepLine next={next} />
    </Link>
  )
}
