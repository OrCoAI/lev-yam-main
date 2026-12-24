// The table of quotes, one tap from the calendar: every column of the quote, its next step, and the
// quick actions — status, notes, contract, preparations, archive and delete.
import { useEffect, useLayoutEffect, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import { Link, useNavigate } from 'react-router-dom'
import { generateContract, getContractByQuote } from './api'
import { doorsOf, stageOfStatus, type Door, type May } from './board'
import { isVertical, statusesFor, type StatusFacts } from './content'
import { eventDayChip, formatDate, ILS } from './format'
import { useQT } from './i18n'
import { GapPill, NewPill, StepLine } from './StagePills'
import { showsVat } from './totals'
import type { ContractHead, NextStep, QuoteRow, QuoteStatus, Stage } from './types'

const IcDoc = () => (
  <svg width="13" height="13" viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    <path d="M5.5 2.5h6L15 6v11.5h-9.5z" />
    <path d="M11.5 2.5V6H15" />
  </svg>
)
const IcArchive = () => (
  <svg width="15" height="15" viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    <rect x="3" y="3.5" width="14" height="4" rx="1" />
    <path d="M4.5 7.5V15a1.5 1.5 0 0 0 1.5 1.5h8a1.5 1.5 0 0 0 1.5-1.5V7.5M8 10.8h4" />
  </svg>
)
const IcRestore = () => (
  <svg width="15" height="15" viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    <path d="M6.5 8.5 3.5 11l3 2.5" />
    <path d="M3.5 11h8a4.5 4.5 0 1 0-1-8.9" />
  </svg>
)
const IcTrash = () => (
  <svg width="15" height="15" viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    <path d="M3.5 5.5h13M8 5.5V3.5h4v2M5.5 5.5l.8 11h7.4l.8-11M8.3 8.5v5M11.7 8.5v5" />
  </svg>
)
const Caret = () => (
  <svg className="q-caret" width="9" height="9" viewBox="0 0 10 10" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    <path d="M2 3.5 5 6.5 8 3.5" />
  </svg>
)

interface MenuOption {
  key: QuoteStatus
  label: string
}

/** Status picker: the same tinted pills as in the table, laid out as a small
 *  floating palette. Rendered in a portal on document.body so no ancestor can
 *  clip or reposition it; on touch widths it becomes a bottom sheet. */
function StatusMenu({
  open,
  title,
  anchorRef,
  options,
  doors,
  onPick,
  onDoor,
  onClose,
}: {
  open: boolean
  title: string
  anchorRef: React.RefObject<HTMLElement | null>
  options: MenuOption[]
  /** the stages set by recording what happened, where that is done */
  doors: Door[]
  onPick: (key: QuoteStatus) => void
  onDoor: (door: Door) => void
  onClose: () => void
}) {
  const qt = useQT()
  const [pos, setPos] = useState<{ top: number; left: number } | null>(null)
  const panelRef = useRef<HTMLDivElement>(null)
  const isSheet = open && window.matchMedia('(max-width: 760px)').matches

  useLayoutEffect(() => {
    if (!open || isSheet || !anchorRef.current) {
      setPos(null)
      return
    }
    const r = anchorRef.current.getBoundingClientRect()
    const panelW = Math.min(320, window.innerWidth - 16)
    const left = Math.min(Math.max(8, r.left + r.width / 2 - panelW / 2), window.innerWidth - panelW - 8)
    const below = r.bottom + 8 + 96 <= window.innerHeight
    setPos({ left, top: below ? r.bottom + 8 : Math.max(8, r.top - 104) })
  }, [open, isSheet, anchorRef])

  useEffect(() => {
    if (!open || isSheet) return
    const handler = (e: MouseEvent) => {
      const t = e.target as Node
      if (anchorRef.current?.contains(t) || panelRef.current?.contains(t)) return
      onClose()
    }
    document.addEventListener('mousedown', handler)
    return () => document.removeEventListener('mousedown', handler)
  }, [open, isSheet, anchorRef, onClose])

  if (!open) return null

  const chips = (
    <div className="q-pop-chips">
      {options.map((o) => (
        <button
          key={o.key}
          className="q-pill"
          data-s={stageOfStatus(o.key)}
          onClick={() => {
            onPick(o.key)
            onClose()
          }}
        >
          {o.label}
        </button>
      ))}
      {doors.map((d) => (
        <button
          key={d.stage}
          className="q-pill q-pill-door"
          data-s={d.stage}
          onClick={() => {
            onDoor(d)
            onClose()
          }}
        >
          {qt.door[d.stage]} ‹
        </button>
      ))}
    </div>
  )

  if (isSheet) {
    return createPortal(
      <div className="q-sheet-backdrop" onClick={onClose}>
        <div className="q-sheet" onClick={(e) => e.stopPropagation()}>
          <div className="q-sheet-handle" />
          <div className="q-sheet-title">{title}</div>
          {chips}
        </div>
      </div>,
      document.body,
    )
  }

  if (!pos) return null
  return createPortal(
    <div ref={panelRef} className="q-pop" style={{ top: pos.top, left: pos.left }}>
      {chips}
    </div>,
    document.body,
  )
}

/** The stage, and a tap on it changes the stored status. */
function StatusBadge({
  quote,
  stage,
  has,
  doors,
  canEdit,
  onUpdate,
  onDoor,
}: {
  quote: QuoteRow
  stage: Stage
  has: StatusFacts
  doors: Door[]
  canEdit: boolean
  onUpdate: (id: string, s: QuoteStatus) => void
  onDoor: (door: Door) => void
}) {
  const qt = useQT()
  const [open, setOpen] = useState(false)
  const ref = useRef<HTMLSpanElement>(null)
  const statuses = statusesFor(quote, has)
  const editable = canEdit && statuses.length + doors.length > 1

  return (
    <span ref={ref} className="q-badge-anchor">
      <button className="q-pill" data-s={stage} disabled={!editable} onClick={() => setOpen(!open)}>
        {qt.stage[stage]}
        {editable && <Caret />}
      </button>
      <StatusMenu
        open={open}
        title={qt.thProgress}
        anchorRef={ref}
        options={statuses.filter((s) => s !== quote.status).map((s) => ({
          key: s,
          label: qt.stage[stageOfStatus(s)],
        }))}
        doors={doors}
        onPick={(s) => onUpdate(quote.id, s)}
        onDoor={onDoor}
        onClose={() => setOpen(false)}
      />
    </span>
  )
}

/** Contract chip: opens the contract document; status changes live there. */
function ContractCell({
  quote,
  contract,
  canContracts,
  onGenerate,
}: {
  quote: QuoteRow
  contract?: ContractHead
  canContracts: boolean
  onGenerate: (quoteId: string) => void
}) {
  const qt = useQT()

  if (!contract) {
    if (quote.status === 'approved' && canContracts) {
      return (
        <button className="q-chip q-chip-new" onClick={() => onGenerate(quote.id)}>
          <IcDoc /> {qt.createContract}
        </button>
      )
    }
    return null
  }

  return (
    <Link
      to={`/quotes/${quote.id}/contract`}
      className="q-chip"
      data-cs={contract.status}
      title={contract.contract_number}
      onClick={(e) => e.stopPropagation()}
    >
      <IcDoc />
      {qt.contractWord} · {qt.contractStatus[contract.status]}
    </Link>
  )
}

export interface RowActions {
  status: (id: string, s: QuoteStatus) => void
  /** true once stored */
  notes: (id: string, notes: string) => Promise<boolean>
  archive: (q: QuoteRow) => void
  remove: (q: QuoteRow) => void
  prep: (id: string) => void
}

/** The row's note. The list reads itself again, so the note may change under the field: only what was
 *  typed here is written, and one that could not be stored stays in the field. */
function NoteInput({ notes, canEdit, onSave }: { notes: string; canEdit: boolean; onSave: (notes: string) => Promise<boolean> }) {
  const qt = useQT()
  // what is typed, and the note it was typed over; null: the field shows the note
  const [draft, setDraft] = useState<{ text: string; over: string } | null>(null)
  // one save at a time, in the order they were typed; how many are on their way, and the last text known stored
  const line = useRef<Promise<unknown>>(Promise.resolve())
  const sending = useRef(0)
  const good = useRef(notes)
  return (
    <input
      className="q-note"
      value={draft?.text ?? notes}
      placeholder={qt.notePlaceholder}
      disabled={!canEdit}
      onChange={(e) => {
        const text = e.target.value
        if (!draft) good.current = notes
        setDraft((d) => ({ text, over: d?.over ?? notes }))
      }}
      onBlur={() => {
        if (!draft) return
        const { text, over } = draft
        if (text === over) {
          // nothing typed over the note: the field shows it again, as it is now — unless this text is
          // still on its way, and then the field keeps it until it is stored
          if (sending.current === 0) setDraft(null)
          return
        }
        // from here on, what is typed is typed over this one
        setDraft({ text, over: text })
        sending.current++
        line.current = line.current
          .then(() => onSave(text))
          .then((stored) => {
            sending.current--
            if (stored) good.current = text
            // typed again meanwhile: that stays, to be stored in its turn; not stored: typed over the
            // last text that was, so the same text is tried again
            setDraft((d) => (!d ? d : stored ? (d.text === text ? null : d) : d.over === text ? { ...d, over: good.current } : d))
          })
      }}
      onKeyDown={(e) => {
        if (e.key === 'Enter') e.currentTarget.blur()
      }}
    />
  )
}

export default function QuotesTable({
  quotes,
  contracts,
  board,
  dimArchived,
  may,
  on,
}: {
  quotes: QuoteRow[]
  /** by quote id */
  contracts: Record<string, ContractHead>
  board: Record<string, NextStep>
  /** archived quotes sit among others here */
  dimArchived: boolean
  may: May
  on: RowActions
}) {
  const qt = useQT()
  const { manage: canManage, contracts: canContracts } = may
  const navigate = useNavigate()
  const [sort, setSort] = useState<{ key: 'date' | 'price'; dir: 1 | -1 } | null>(null)
  const toggleSort = (key: 'date' | 'price') =>
    setSort((cur) => (cur?.key === key ? { key, dir: cur.dir === 1 ? -1 : 1 } : { key, dir: 1 }))
  const sortArrow = (key: 'date' | 'price') => (sort?.key === key ? (sort.dir === 1 ? ' ▲' : ' ▼') : '')
  const priceOf = (q: QuoteRow) => q.final_price ?? q.subtotal ?? 0
  const rows = sort
    ? [...quotes].sort((a, b) =>
        sort.key === 'date' ? sort.dir * (a.event_date ?? '').localeCompare(b.event_date ?? '') : sort.dir * (priceOf(a) - priceOf(b)),
      )
    : quotes

  return (
    <div className="q-tablecard">
      <table className="q-table">
        <thead>
          <tr>
            <th className="q-th-customer">{qt.thCustomer}</th>
            <th className="q-th-center q-th-sortable" onClick={() => toggleSort('date')}>
              {qt.thEvent}
              {sortArrow('date')}
            </th>
            <th className="q-th-price q-th-center q-th-sortable" onClick={() => toggleSort('price')}>
              {qt.thPrice}
              {sortArrow('price')}
            </th>
            <th className="q-th-center">{qt.thProgress}</th>
            <th className="q-th-center">{qt.thDocs}</th>
            <th className="q-th-notes">{qt.thNotes}</th>
            <th className="q-th-center" aria-hidden="true"></th>
          </tr>
        </thead>
        <tbody>
          {rows.map((q) => {
            const subtotal = q.subtotal ?? 0
            const total = q.final_price ?? subtotal
            const contract = contracts[q.id]
            const next = board[q.id]
            const day = eventDayChip(q.event_date, qt)
            const custBits = [q.contact_person, q.guests && `${q.guests} ${qt.guestsSuffix}`].filter(Boolean)
            const showStrike =
              (q.discount_pct ?? 0) > 0 && subtotal > 0 && q.final_price != null && subtotal !== q.final_price
            // the VAT switch as the totals rule and the contract read it — a quote saved with
            // it off must not claim its total includes VAT
            const showVat = q.final_price != null && q.final_price > 0 && showsVat(q.content)
            const done = q.prep_checklist.filter((it) => it.done).length
            const clTotal = q.prep_checklist.length
            return (
              <tr
                key={q.id}
                className={
                  'q-row' +
                  (q.archived && dimArchived ? ' q-row-archived' : '') +
                  (next.late ? ' q-row-late' : '')
                }
                onClick={() => navigate(`/quotes/${q.id}`)}
              >
                <td className="q-cell-customer">
                  <div className="q-main">{q.customer_name || '—'}</div>
                  <div className="q-sub">
                    {custBits.length > 0 && (
                      <>
                        {custBits.join(' · ')}
                        <span className="q-sep">·</span>
                      </>
                    )}
                    <span className="q-num">{q.quote_number}</span>
                  </div>
                </td>
                <td className="q-cell-event">
                  <div className="q-event-line">
                    {q.event_date ? (
                      <span className="q-date-val">{formatDate(q.event_date)}</span>
                    ) : (
                      <span className="q-date-val q-none">{qt.noDate}</span>
                    )}
                    {day && <span className={'q-day ' + day.kind}>{day.text}</span>}
                  </div>
                  {(q.event_type || q.hours) && (
                    <div className="q-sub">
                      {q.event_type}
                      {q.event_type && q.hours && <span className="q-sep">·</span>}
                      {/* bdi: the LTR time range must not get reordered by the RTL line */}
                      {q.hours && <bdi className="q-hours">{q.hours}</bdi>}
                    </div>
                  )}
                </td>
                <td className="q-cell-price">
                  <div className="q-main q-price">{total ? ILS(total) : '—'}</div>
                  {(showStrike || showVat) && (
                    <div className="q-sub">
                      {showStrike && <span className="q-strike">{ILS(subtotal)}</span>}
                      {showVat && <span>{qt.vatIncluded}</span>}
                    </div>
                  )}
                </td>
                <td className="q-cell-status" onClick={(e) => e.stopPropagation()}>
                  <StatusBadge
                    has={{ signed: contracts[q.id]?.status === 'signed', published: next.version !== null, agreed: next.agreed }}
                    quote={q}
                    stage={next.stage}
                    doors={doorsOf(next, isVertical(q.content), may)}
                    canEdit={canManage}
                    onUpdate={on.status}
                    onDoor={(d) => (d.place === 'contract' ? navigate(`/quotes/${q.id}/contract`) : navigate(`/quotes/${q.id}`, { state: { place: d.place } }))}
                  />
                  <NewPill next={next} />
                  <GapPill next={next} />
                  <StepLine next={next} />
                </td>
                <td className="q-cell-docs" onClick={(e) => e.stopPropagation()}>
                  <div className="q-chip-row">
                    <ContractCell
                      quote={q}
                      contract={contract}
                      canContracts={canContracts}
                      onGenerate={(quoteId) =>
                        generateContract(quoteId)
                          .then(() => navigate(`/quotes/${quoteId}/contract`))
                          .catch(async (e: Error) => {
                            alert(e.message)
                            // refused because it was made already (another tab): open the one there is
                            if (await getContractByQuote(quoteId).catch(() => null)) navigate(`/quotes/${quoteId}/contract`)
                          })
                      }
                    />
                    {next.on && (
                      <button
                        className={'q-chip q-chip-prep' + (clTotal > 0 && done === clTotal ? ' done' : '')}
                        onClick={() => on.prep(q.id)}
                      >
                        {qt.prepBtn}
                        <span className="q-count">{clTotal ? `${done}/${clTotal}` : '✓'}</span>
                      </button>
                    )}
                  </div>
                </td>
                <td className="q-cell-notes" onClick={(e) => e.stopPropagation()}>
                  <NoteInput notes={q.notes} canEdit={canManage} onSave={(notes) => on.notes(q.id, notes)} />
                </td>
                <td className="q-cell-actions" onClick={(e) => e.stopPropagation()}>
                  {canManage && (
                    <span className="q-rowact">
                      <button
                        className="q-iconbtn"
                        title={q.archived ? qt.restoreTitle : qt.archiveTitle}
                        onClick={() => on.archive(q)}
                      >
                        {q.archived ? <IcRestore /> : <IcArchive />}
                      </button>
                      {!q.archived && (
                        <button
                          className="q-iconbtn q-iconbtn-danger"
                          title={qt.deleteTitle}
                          onClick={() => on.remove(q)}
                        >
                          <IcTrash />
                        </button>
                      )}
                    </span>
                  )}
                </td>
              </tr>
            )
          })}
        </tbody>
      </table>
    </div>
  )
}
