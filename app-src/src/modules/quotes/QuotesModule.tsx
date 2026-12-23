// The quotes home: what Lev Yam has to do now, then the calendar — or, one tap away, the table.
// Every quote's stage, next step and turn come with the data (quotes.board); a change here reads the
// changed quote's again. What is on the screen lives in the address, so "back" from a quote returns to it.
import { useCallback, useEffect, useMemo, useState } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router-dom'
import { PERM, useCan } from '../../lib/permissions'
import { autoExpire, deleteQuote, getBoard, loadAll, setQuoteArchived, setQuoteNotes, setQuoteStatus, type AllData } from './api'
import { byDay, passes, todoOf, wanting, type Filter } from './board'
import Calendar from './Calendar'
import ChecklistModal from './ChecklistModal'
import { formatDate, ILS } from './format'
import { homePlace } from './home-place'
import { useQT } from './i18n'
import { Num } from './link/format'
import NewQuoteModal from './NewQuoteModal'
import { QuoteLine, TodoCard } from './QuoteLines'
import QuotesTable, { type RowActions } from './QuotesTable'
import SettingsModal from './SettingsModal'
import { STAGES, type ContractHead, type QuoteRow, type Stage } from './types'
import { useIsraelToday } from './useToday'
import { useWhenBack } from './useWhenBack'
import './quotes.css'

type Segment = 'live' | 'happy' | 'archive' | 'all'
const SEGMENTS: Segment[] = ['live', 'happy', 'archive', 'all']
const UPCOMING = 6

const oneOf = <T extends string>(v: string | null, of: readonly T[]): T | null => (of as readonly (string | null)[]).includes(v) ? (v as T) : null

/* ── small inline icons (stroke = currentColor, work in both directions) ── */
const IcGear = () => (
  <svg width="16" height="16" viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    <circle cx="10" cy="10" r="2.6" />
    <path d="M10 3.2v2M10 14.8v2M3.2 10h2M14.8 10h2M5.2 5.2l1.4 1.4M13.4 13.4l1.4 1.4M14.8 5.2l-1.4 1.4M6.6 13.4l-1.4 1.4" />
  </svg>
)
const IcList = () => (
  <svg width="15" height="15" viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    <path d="M7.5 5h9M7.5 10h9M7.5 15h9" />
    <circle cx="3.8" cy="5" r="0.9" fill="currentColor" />
    <circle cx="3.8" cy="10" r="0.9" fill="currentColor" />
    <circle cx="3.8" cy="15" r="0.9" fill="currentColor" />
  </svg>
)
export default function QuotesModule() {
  const qt = useQT()
  const navigate = useNavigate()
  const canManage = useCan(PERM.quotesManage)
  const canContracts = useCan(PERM.quotesContracts)
  const canSettings = useCan(PERM.quotesSettings)
  const today = useIsraelToday()

  const [data, setData] = useState<AllData | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [search, setSearch] = useState('')
  // the new-quote form: closed (null), or the event day it opens with
  const [newDay, setNewDay] = useState<string | null>(null)
  const [showSettings, setShowSettings] = useState(false)
  const [checklistId, setChecklistId] = useState<string | null>(null)

  const [params, setParams] = useSearchParams()
  const put = (patch: Record<string, string | null>) =>
    setParams(
      (p) => {
        for (const [k, v] of Object.entries(patch)) {
          if (v) p.set(k, v)
          else p.delete(k)
        }
        return p
      },
      { replace: true },
    )
  const table = params.get('view') === 'table'
  const filter: Filter = oneOf(params.get('stage'), ['us' as const, ...STAGES])
  const segment = oneOf(params.get('seg'), SEGMENTS) ?? 'live'
  const dayParam = params.get('day') ?? ''
  const day = /^\d{4}-\d\d-\d\d$/.test(dayParam) ? dayParam : null
  const monthParam = params.get('month') ?? ''
  const month = /^\d{4}-(0[1-9]|1[0-2])$/.test(monthParam) ? monthParam : (day ?? today).slice(0, 7)

  const load = useCallback(() => {
    loadAll()
      .then((d) => {
        setData(d)
        setError(null)
      })
      .catch((e: Error) => setError(e.message))
  }, [])
  useEffect(() => {
    // sweep once per mount and per day, then fetch — not on every mutation. A new day moves steps by itself.
    void autoExpire().then(load)
  }, [load, today])
  useWhenBack(error !== null, load)
  const place = params.toString()
  useEffect(() => {
    homePlace.search = place && `?${place}`
  }, [place])

  const contracts = useMemo(() => Object.fromEntries((data?.contracts ?? []).map((c) => [c.quote_id, c])) as Record<string, ContractHead>, [data?.contracts])

  // a refresh that failed leaves what was read before on the screen
  if (error && !data) return <div className="error">{qt.errorLoad} {error}</div>
  if (!data) return <div className="muted">{qt.loading}</div>
  const { quotes, board } = data

  const patch = (id: string, p: Partial<QuoteRow>) =>
    setData((d) => d && { ...d, quotes: d.quotes.map((q) => (q.id === id ? { ...q, ...p } : q)) })
  // The write either succeeded with exactly this value or threw (api.ts asserts the affected-row
  // count), so the row is patched here; its next step is the database's to say again.
  const change = (p: Promise<unknown>, id: string, fields: Partial<QuoteRow>) =>
    p
      .then(() => getBoard(id))
      .then((b) =>
        setData((d) => d && { ...d, quotes: d.quotes.map((q) => (q.id === id ? { ...q, ...fields } : q)), board: { ...d.board, ...b } }),
      )
      .catch((e: Error) => {
        alert(e.message)
        load()
      })
  const on: RowActions = {
    status: (id, status) => void change(setQuoteStatus(id, status), id, { status }),
    archive: (q) => void change(setQuoteArchived(q.id, !q.archived), q.id, { archived: !q.archived }),
    notes: (id, notes) => void setQuoteNotes(id, notes).then(() => patch(id, { notes }), (e: Error) => alert(e.message)),
    remove: (q) => {
      if (!confirm(`${qt.deleteConfirm} ${q.quote_number}?`)) return
      deleteQuote(q.id).then(
        () => setData((d) => d && { ...d, quotes: d.quotes.filter((x) => x.id !== q.id) }),
        (e: Error) => alert(e.message),
      )
    },
    prep: setChecklistId,
  }

  const active = quotes.filter((q) => !q.archived)
  const todo = todoOf(active, board)
  // a paid quote is still work until its expenses are in; then it is a satisfied customer's
  const bySegment: Record<Segment, QuoteRow[]> = {
    live: active.filter((q) => board[q.id].who !== 'done'),
    happy: active.filter((q) => board[q.id].stage === 'paid'),
    archive: quotes.filter((q) => q.archived),
    all: quotes,
  }
  const term = table ? search.trim().toLowerCase() : ''
  const base = (table ? bySegment[segment] : active).filter(
    (q) => !term || [q.customer_name, q.contact_person, q.phone, q.email, q.event_type, q.quote_number].some((v) => v.toLowerCase().includes(term)),
  )
  const shown = base.filter((q) => passes(board[q.id], filter))
  const count = (f: Filter) => base.filter((q) => passes(board[q.id], f)).length

  const sum = (table ? bySegment[segment] : [])
    .filter((q) => q.status === (segment === 'happy' ? 'paid' : 'approved'))
    .reduce((n, q) => n + (q.final_price ?? q.subtotal ?? 0), 0)

  const segmentName: Record<Segment, string> = { live: qt.segLive, happy: qt.segHappy, archive: qt.segArchive, all: qt.segAll }
  const emptyText = () => {
    if (term) return qt.emptySearch
    if (filter) return `${qt.emptyLive} ${qt.emptyInStatus} ${filter === 'us' ? qt.turn.us : qt.stage[filter]}`
    return { live: qt.emptyLive, happy: qt.emptyHappy, archive: qt.emptyArchive, all: qt.emptyLive }[segment]
  }
  const setFilter = (f: Filter) => put({ stage: f })
  const chip = (f: Filter, label: string) => {
    const n = count(f)
    return (
      <button
        key={f ?? 'all'}
        type="button"
        className={f === 'us' ? 'q-filter q-filter-us' : 'q-filter'}
        aria-pressed={filter === f}
        disabled={n === 0 && filter !== f}
        onClick={() => setFilter(filter === f ? null : f)}
      >
        {f && f !== 'us' && <span className="s-dot" data-s={f} />}
        {label}
        <span className="q-count">{n}</span>
      </button>
    )
  }
  const seg = (pressed: boolean, label: string, onClick: () => void, n?: number) => (
    <button key={label} type="button" className="q-seg-btn" aria-pressed={pressed} onClick={onClick}>
      {label}
      {n ? <span className="q-seg-n">{n}</span> : null}
    </button>
  )

  const ofDay = day ? shown.filter((q) => q.event_date === day) : []
  const sharing = day ? wanting(active, board, day).length : 0
  const upcoming = shown
    .filter((q) => q.event_date && q.event_date >= today && (filter || board[q.id].who !== 'none'))
    .sort(byDay)
    .slice(0, UPCOMING)
  const undated = shown.filter((q) => !q.event_date).length
  const checklistQuote = quotes.find((q) => q.id === checklistId)

  return (
    <div className="qdash">
      <header className="q-head">
        <h1 className="q-title">{qt.title}</h1>
        <div className="q-head-actions">
          <Link className="q-btn" to="/quotes/lists" title={qt.listsBtn} aria-label={qt.listsBtn}>
            <IcList />
            <span>{qt.listsBtn}</span>
          </Link>
          {canSettings && (
            <button type="button" className="q-btn q-btn-icon" title={qt.settingsTitle} aria-label={qt.settingsTitle} onClick={() => setShowSettings(true)}>
              <IcGear />
            </button>
          )}
          {canManage && (
            <button type="button" className="btn-primary q-btn-new" onClick={() => setNewDay('')}>
              {qt.newQuote}
            </button>
          )}
        </div>
      </header>

      <TodoCard todo={todo} board={board} />

      <div className="q-toolbar">
        <div className="q-seg" role="group" aria-label={qt.viewAria}>
          {seg(!table, qt.calendarBtn, () => put({ view: null }))}
          {seg(table, qt.viewTable, () => put({ view: 'table' }))}
        </div>
        {table && (
          <div className="q-seg" role="group" aria-label={qt.title}>
            {SEGMENTS.map((k) => seg(segment === k, segmentName[k], () => put({ seg: k === 'live' ? null : k, stage: null }), k === 'all' ? 0 : bySegment[k].length))}
          </div>
        )}
      </div>

      <div className="q-filters-m">
        <div className="q-seg" role="group" aria-label={qt.filterAria}>
          {seg(filter === null, qt.segAll, () => setFilter(null), count(null))}
          {seg(filter === 'us', qt.turn.us, () => setFilter('us'), count('us'))}
        </div>
        <select
          aria-label={qt.filterAria}
          data-on={(filter && filter !== 'us') || undefined}
          value={filter === 'us' ? '' : (filter ?? '')}
          onChange={(e) => setFilter((e.target.value || null) as Stage | null)}
        >
          <option value="">{qt.allStages}</option>
          {STAGES.map((s) => (
            <option key={s} value={s}>
              {qt.stage[s]} ({count(s)})
            </option>
          ))}
        </select>
      </div>
      <div className="q-filters" role="group" aria-label={qt.filterAria}>
        {chip(null, qt.segAll)}
        {chip('us', qt.turn.us)}
        {STAGES.map((s) => chip(s, qt.stage[s]))}
      </div>

      {table ? (
        <>
          <div className="q-toolbar">
            <input
              type="search"
              className="q-search-input"
              placeholder={qt.searchPlaceholder}
              aria-label={qt.searchPlaceholder}
              value={search}
              onChange={(e) => setSearch(e.target.value)}
            />
            {sum > 0 && (
              <div className="q-kpi">
                <span className="q-kpi-label">{segment === 'happy' ? qt.revenuePaid : qt.revenueApproved}</span>
                <span className="q-kpi-val">{ILS(sum)}</span>
              </div>
            )}
          </div>
          {shown.length === 0 ? (
            <div className="q-empty">
              <img src="/app/brand/halfcircle-blue.png" alt="" />
              <p>{emptyText()}</p>
            </div>
          ) : (
            <QuotesTable
              quotes={shown}
              contracts={contracts}
              board={board}
              dimArchived={segment !== 'archive'}
              canManage={canManage}
              canContracts={canContracts}
              on={on}
            />
          )}
        </>
      ) : (
        <div className="q-home2">
          <Calendar
            today={today}
            month={month}
            day={day}
            quotes={shown}
            board={board}
            onMonth={(m) => put({ month: m, day: null })}
            onDay={(d) => put({ month, day: d })}
          />
          <section className="q-card">
            {day ? (
              <>
                <div className="q-day-head">
                  <h2>
                    {qt.dayPrefix} <Num>{formatDate(day)}</Num>
                  </h2>
                  {canManage && (
                    <button type="button" className="q-btn" onClick={() => setNewDay(day)}>
                      {qt.newOnDay}
                    </button>
                  )}
                </div>
                {sharing > 1 && <p className="q-day-note">{qt.dayShared(sharing)}</p>}
                {ofDay.length === 0 && <p className="q-none-line">{qt.dayEmpty}</p>}
              </>
            ) : (
              <>
                <h2>{qt.upcoming}</h2>
                {upcoming.length === 0 && <p className="q-none-line">{qt.upcomingEmpty}</p>}
              </>
            )}
            {(day ? ofDay : upcoming).map((q) => (
              <QuoteLine key={q.id} q={q} next={board[q.id]} />
            ))}
            {!day && undated > 0 && (
              <button type="button" className="q-more" onClick={() => put({ view: 'table' })}>
                {qt.undated(undated)}
              </button>
            )}
          </section>
        </div>
      )}

      {newDay !== null && (
        <NewQuoteModal
          day={newDay}
          existingQuotes={active}
          board={board}
          onClose={() => setNewDay(null)}
          onCreated={(id) => {
            setNewDay(null)
            navigate(`/quotes/${id}`)
          }}
        />
      )}
      {showSettings && <SettingsModal onClose={() => setShowSettings(false)} />}
      {checklistQuote && (
        <ChecklistModal
          quote={checklistQuote}
          readOnly={!canManage}
          onClose={() => setChecklistId(null)}
          onChanged={(items) => patch(checklistQuote.id, { prep_checklist: items })}
        />
      )}
    </div>
  )
}
