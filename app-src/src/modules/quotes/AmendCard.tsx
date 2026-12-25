// Updates the owner approves (69_quotes_amendments.sql, ADR 0100): the final participants and price of a
// signed quote — paid and closed included — or of an old one, and a deposit that is not collected. A
// manager asks and the owner approves; what the owner asks is approved as it is sent. Nothing here
// changes the quote by itself: every answer is the database's, and the screen reads the quote again.
import { useMemo, useState } from 'react'
import type { FormEvent, ReactNode } from 'react'
import { useI18n } from '../../lib/i18n'
import { amended, amendLines, followGuests, linePatch, type AmendLine } from './amend'
import AmendTable from './AmendTable'
import { decideAmendment, requestAmendment, withdrawAmendment } from './api'
import { guestsOk, type BadNumbers } from './content'
import { DbError } from './DbError'
import { FormButtons } from './EditList'
import { DiscInput } from './EditTab'
import { formatDate } from './format'
import { useQT } from './i18n'
import { Nis, Num } from './link/format'
import { whyIn } from './link/store'
import { contentTotals } from './totals'
import type { AmendKind, Amendment, Amendments, LinePatch, QuoteRow } from './types'
import { israelDay } from './useToday'

const REASON_MAX = 200
const OK_MAX = 140

interface FormProps {
  row: QuoteRow
  canApprove: boolean
  busy: boolean
  onCancel: () => void
}

function Reason({ value, onChange }: { value: string; onChange: (v: string) => void }) {
  const qt = useQT()
  return (
    <label className="qe-field">
      {qt.amReason}
      <input required maxLength={REASON_MAX} placeholder={qt.amReasonEx} value={value} onChange={(e) => onChange(e.target.value)} />
    </label>
  )
}

function Agreed({ value, onChange }: { value: string; onChange: (v: string) => void }) {
  const qt = useQT()
  return (
    <label className="qe-field">
      {qt.amOk}
      <input required maxLength={OK_MAX} placeholder={qt.amOkEx} value={value} onChange={(e) => onChange(e.target.value)} />
    </label>
  )
}

function WaiveForm({ row, signed, canApprove, busy, onCancel, onSend }: FormProps & { signed: boolean; onSend: (d: { reason: string; customerOk: string }) => void }) {
  const qt = useQT()
  const [reason, setReason] = useState('')
  const [ok, setOk] = useState('')
  return (
    <form
      className="qe-stack"
      onSubmit={(e) => {
        e.preventDefault()
        onSend({ reason: reason.trim(), customerOk: signed ? ok.trim() : '' })
      }}
    >
      <h3 className="qe-sub">{qt.amWaive}</h3>
      <p>
        {qt.amWaiveText} <b><Nis n={row.final_price ?? 0} /></b>
      </p>
      {(row.status === 'draft' || row.status === 'sent') && <p className="qe-hint">{qt.amWaiveNew}</p>}
      <Reason value={reason} onChange={setReason} />
      {signed && <Agreed value={ok} onChange={setOk} />}
      <FormButtons label={canApprove ? qt.amApply : qt.amSend} busy={busy} ok={!!reason.trim() && (!signed || !!ok.trim())} onCancel={onCancel} />
    </form>
  )
}

const NONE_BAD: BadNumbers = { qty: false, price: false, disc: false }

function FinalForm({ row, canApprove, busy, onCancel, onSend }: FormProps & { onSend: (d: { reason: string; customerOk: string; guests: string | null; lines: LinePatch[] }) => void }) {
  const qt = useQT()
  const { lang } = useI18n()
  const first = useMemo(() => amendLines(row.content), [row.content])
  const [guests, setGuests] = useState(row.guests)
  const [reason, setReason] = useState('')
  const [ok, setOk] = useState('')
  // what was typed, by line; a line not in it stands as it was, its quantity following the participants
  const [typed, setTyped] = useState<Record<number, Partial<AmendLine>>>({})
  const lines = first.map((l, i) => ({ ...l, qty: followGuests(l, row.guests, guests), ...typed[i] }))
  const set = (i: number, patch: Partial<AmendLine>) => setTyped((t) => ({ ...t, [i]: { ...t[i], ...patch } }))

  const read = lines.map((l, i) => linePatch(first[i], l))
  const bad = read.map((r) => ('bad' in r ? r.bad : NONE_BAD))
  const patches = read.map((r) => ('bad' in r ? {} : r))
  const anyBad = read.some((r) => 'bad' in r)
  const guestsChanged = guests.trim() !== row.guests.trim()
  const guestsBad = guestsChanged && !guestsOk(guests)
  const patched = patches.some((p) => Object.keys(p).length > 0)
  const changed = guestsChanged || patched
  // the totals rule refuses what the database would, a discount above its line first of all
  let was = row.final_price
  let total: number | null = null
  let why = ''
  try {
    was ??= contentTotals(row.content)?.total ?? 0
    // lines that do not change leave the price as it is, even where an old quote's is not their sum
    total = patched ? (contentTotals(amended(row.content, patches))?.total ?? null) : was
  } catch (e) {
    why = whyIn(lang, (e as Error).message)
  }
  const agreed = row.status === 'approved' || row.status === 'paid'
  const more = total === null ? 0 : Math.round((total - (was ?? 0)) * 100) / 100

  const submit = (e: FormEvent) => {
    e.preventDefault()
    onSend({ reason: reason.trim(), customerOk: agreed ? ok.trim() : '', guests: guestsChanged ? guests.trim() : null, lines: patches })
  }

  return (
    <form className="qe-stack" onSubmit={submit}>
      <h3 className="qe-sub">{qt.amFinal}</h3>
      <label className="qe-field am-guests">
        {qt.amGuests}
        <input value={guests} inputMode="numeric" dir="ltr" maxLength={guestsChanged ? 4 : undefined} aria-invalid={guestsBad} onChange={(e) => setGuests(e.target.value)} />
      </label>
      {guestsBad && (
        <p className="qe-error" role="alert">
          {qt.guestsNumber}
        </p>
      )}
      <p className="qe-hint">{qt.amFollow}</p>
      {lines.map((l, i) => (
        <fieldset key={i} className="am-line">
          <legend>{l.name}</legend>
          <div className="qe-two">
            <label className="qe-field">
              {qt.lineQty}
              <input value={l.qty} required inputMode="decimal" dir="ltr" aria-invalid={bad[i].qty} onChange={(e) => set(i, { qty: e.target.value })} />
            </label>
            <label className="qe-field">
              {qt.linePrice}
              <input value={l.price} required inputMode="decimal" dir="ltr" aria-invalid={bad[i].price} onChange={(e) => set(i, { price: e.target.value })} />
            </label>
          </div>
          <DiscInput value={l.disc} kind={l.discKind} bad={bad[i].disc} onChange={(disc, discKind) => set(i, { disc, discKind })} />
        </fieldset>
      ))}
      {(anyBad || why) && (
        <p className="qe-error" role="alert">
          {anyBad ? qt.amBadLine : why}
        </p>
      )}
      {total !== null && !anyBad && (
        <div className="am-sum" aria-live="polite">
          <span>
            {qt.amTotal} · {qt.amWas} <Nis n={was ?? 0} />
          </span>
          <b>
            <Nis n={total} />
          </b>
          <small>
            {!changed ? (
              qt.amNothing
            ) : more === 0 ? (
              qt.amSame
            ) : (
              <>
                {more > 0 ? qt.amMore : qt.amLess} <Nis n={Math.abs(more)} />
              </>
            )}
          </small>
        </div>
      )}
      <Reason value={reason} onChange={setReason} />
      {agreed && <Agreed value={ok} onChange={setOk} />}
      <FormButtons
        label={canApprove ? qt.amApply : qt.amSend}
        busy={busy}
        ok={changed && !guestsBad && !anyBad && total !== null && !!reason.trim() && (!agreed || !!ok.trim())}
        onCancel={onCancel}
      />
    </form>
  )
}

/** One request, waiting or decided: what it changes, why, and how the customer agreed. */
function Told({ a, children }: { a: Amendment; children?: ReactNode }) {
  const qt = useQT()
  return (
    <div className="qe-stack am-told">
      <div className="qe-h-row">
        <h3 className="qe-sub">{a.kind === 'final' ? qt.amFinal : qt.amWaive}</h3>
        <span className="badge am-state" data-s={a.state}>
          {qt.amState[a.state]} · <Num>{formatDate(israelDay(a.decidedAt ?? a.at))}</Num>
        </span>
      </div>
      <AmendTable a={a} qt={qt} />
      <p className="qe-line-meta">
        {a.by && !a.mine && (
          <>
            {qt.amBy}: <Num>{a.by}</Num>
            <br />
          </>
        )}
        {qt.amWhy}: {a.reason}
        {a.customerOk && (
          <>
            <br />
            {qt.amAgreed}: {a.customerOk}
          </>
        )}
        {a.note && (
          <>
            <br />
            {qt.amNote}: {a.note}
          </>
        )}
      </p>
      {children}
    </div>
  )
}

export default function AmendCard({
  row,
  amend,
  asking,
  onAsk,
  old,
  signed,
  canManage,
  canApprove,
  ready,
  onChanged,
}: {
  row: QuoteRow
  amend: Amendments
  /** the form that is open */
  asking: AmendKind | null
  onAsk: (kind: AmendKind | null) => void
  /** an old quote: it has no other way to change */
  old: boolean
  signed: boolean
  canManage: boolean
  canApprove: boolean
  /** what is on the screen is what the database holds */
  ready: boolean
  /** the database took it: its answer, with the quote to be read again */
  onChanged: (now: Amendments) => void
}) {
  const qt = useQT()
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const [declining, setDeclining] = useState<string | null>(null)
  const pending = amend.list.find((a) => a.state === 'pending')
  const past = amend.list.filter((a) => a.state !== 'pending')
  const can = { final: canManage && amend.final === null && !pending, waive_deposit: canManage && amend.waive === null && !pending }
  const open = asking && can[asking] ? asking : null
  // before the signing an update has nothing to offer, and the waiver is asked beside the deposit itself
  if (!pending && !open && past.length === 0 && amend.final !== null) return null

  const send = async (fn: () => Promise<Amendments>) => {
    setBusy(true)
    setError('')
    try {
      onChanged(await fn())
      onAsk(null)
      setDeclining(null)
    } catch (e) {
      setError((e as Error).message)
    } finally {
      setBusy(false)
    }
  }
  const form = { row, canApprove, busy: busy || !ready, onCancel: () => onAsk(null) }

  return (
    <section className="qe-card qe-stack am" id="qe-amend">
      <h2 className="qe-h">{qt.amTitle}</h2>
      {error && <DbError text={error} />}
      {pending ? (
        <Told a={pending}>
          {canApprove ? (
            declining === null ? (
              <div className="qe-row">
                <button type="button" className="btn-primary qe-sm" disabled={busy || !ready} onClick={() => void send(() => decideAmendment(pending.id, true))}>
                  {qt.amApprove}
                </button>
                <button type="button" className="btn-ghost qe-sm qe-danger" disabled={busy} onClick={() => setDeclining('')}>
                  {qt.amDecline}
                </button>
              </div>
            ) : (
              <form
                className="qe-stack"
                onSubmit={(e) => {
                  e.preventDefault()
                  void send(() => decideAmendment(pending.id, false, declining.trim()))
                }}
              >
                <label className="qe-field">
                  {qt.amDeclineWhy}
                  <input maxLength={REASON_MAX} value={declining} onChange={(e) => setDeclining(e.target.value)} autoFocus />
                </label>
                <FormButtons label={qt.amDecline} busy={busy} ok onCancel={() => setDeclining(null)} />
              </form>
            )
          ) : (
            canManage && pending.mine && (
              <div className="qe-row">
                <button type="button" className="btn-ghost qe-sm" disabled={busy} onClick={() => void send(() => withdrawAmendment(pending.id))}>
                  {qt.amWithdraw}
                </button>
              </div>
            )
          )}
        </Told>
      ) : open === 'final' ? (
        <FinalForm key={row.updated_at} {...form} onSend={(d) => void send(() => requestAmendment(row, 'final', d.reason, d))} />
      ) : open === 'waive_deposit' ? (
        <WaiveForm {...form} signed={signed} onSend={(d) => void send(() => requestAmendment(row, 'waive_deposit', d.reason, d))} />
      ) : (
        <>
          {can.final && (
            <p className="qe-hint">
              {old ? qt.amIntroOld : qt.amIntro} {!canApprove && qt.amOwner}
            </p>
          )}
          {(can.final || can.waive_deposit) && (
            <div className="qe-row">
              {can.final && (
                <button type="button" className="btn-primary qe-sm" disabled={!ready} onClick={() => onAsk('final')}>
                  {qt.amFinal}
                </button>
              )}
              {can.waive_deposit && (
                <button type="button" className="btn-ghost qe-sm" disabled={!ready} onClick={() => onAsk('waive_deposit')}>
                  {qt.amWaive}
                </button>
              )}
            </div>
          )}
        </>
      )}
      {past.length > 0 && (
        <details className="am-past">
          <summary>{qt.amHistory(past.length)}</summary>
          {past.map((a) => (
            <Told key={a.id} a={a} />
          ))}
        </details>
      )}
    </section>
  )
}
