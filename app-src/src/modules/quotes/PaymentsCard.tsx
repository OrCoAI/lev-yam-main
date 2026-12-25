// The payments of a signed quote (71_quotes_money.sql), at the top of the שיתוף tab: what was
// received and what is left, and a row per payment. A payment is recorded once, with the amount
// that came in; a deposit other than the planned one moves the difference to the balance, and the
// balance is recorded only in full. After an approved update (69_quotes_amendments.sql) there may be
// more to collect, or money to give back: each is recorded in full too, below the first two. An old
// quote marked paid by hand starts from what it was paid for, and has only those. Taking a recording back is a reversal in the books. The
// quote's own status follows ('paid' once nothing is left), so every write reads it again.
import { useState } from 'react'
import type { ReactNode } from 'react'
import { correctPayment, recordPayment, voidPayment } from './api'
import { formatDate } from './format'
import { useFT } from '../finance/i18n'
import { useQT } from './i18n'
import { Minus, Nis, Num } from './link/format'
import MoneyFields from './MoneyFields'
import type { PaymentKind, QuoteMoney, QuoteRow } from './types'
import { useIsraelToday } from './useToday'
import { DbError } from './DbError'
import type { Money } from './useMoney'

interface Props {
  row: QuoteRow
  books: Money
  canWrite: boolean
  /** nothing on the screen is waiting to be saved: a recording reads the quote again */
  ready: boolean
  onChanged: () => Promise<unknown>
}

export default function PaymentsCard({ row, books, canWrite, ready, onChanged }: Props) {
  const qt = useQT()
  const ft = useFT()
  const today = useIsraelToday()
  const { money, error, run } = books
  const busy = books.busy || !ready
  // the one form open: the kind being recorded, or the id of the payment being put right
  const [open, setOpen] = useState<string | null>(null)

  if (!money) return <section className="qe-card muted">{error ? <DbError text={error} /> : qt.loading}</section>

  /** the payment recorded, or taken back; the form closes once the database took it */
  const write = async (fn: () => Promise<QuoteMoney>) => {
    if (await run(fn)) setOpen(null)
    await onChanged()
  }
  const has = (kind: PaymentKind) => money.payments.some((p) => p.kind === kind)
  const planned: PaymentKind[] = money.before !== null ? [] : money.deposit > 0 || has('deposit') ? ['deposit', 'balance'] : ['balance']
  // what an update left after everything was received: more to collect, or money to give back
  const after: PaymentKind | null = money.left < 0 ? 'refund' : money.left > 0 && (money.before !== null || has('balance')) ? 'extra' : null
  const labelOf: Record<PaymentKind, string> = {
    deposit: qt.pyDeposit,
    balance: planned.length > 1 ? qt.pyBalance : qt.pyFull,
    extra: qt.pyExtra,
    refund: qt.pyRefund,
  }
  const last = money.payments[money.payments.length - 1]
  const pct = money.total > 0 ? Math.min(100, (money.got / money.total) * 100) : 100
  const form = { today, busy, extra: { label: qt.pyRef, max: 40 }, onCancel: () => setOpen(null) }

  /** a payment that was recorded */
  const recorded = (paid: QuoteMoney['payments'][number]) => {
    const isDeposit = paid.kind === 'deposit'
    const back = paid.kind === 'refund'
    const label = labelOf[paid.kind]
    // taken back in the opposite order: only the last one recorded can be touched
    const held = paid.id !== last?.id
    // all but a deposit are recorded in full, so they can be put right only while nothing else is owed
    const fixable = money.open && (money.left === 0 || (isDeposit && money.left > 0))
    if (open === paid.id && canWrite && fixable && !held) {
      return (
        <MoneyFields
          key={paid.id}
          {...form}
          fixed={!isDeposit}
          title={<>{qt.pyFix} · {label}</>}
          amount={Math.abs(paid.amount)}
          was={{ day: paid.date, method: paid.method, extra: paid.reference }}
          max={money.left + Math.abs(paid.amount)}
          saveLabel={qt.pyFixSave}
          onSave={(d) => void write(() => correctPayment(paid.id, d.amount, d.day, d.method, d.extra))}
        />
      )
    }
    return (
      <div key={paid.id} className="qe-money-row">
        <div>
          <b>{label}</b>
          <p className="qe-line-meta">
            {back ? qt.pyReturnedOn : qt.pyGotOn}<Num>{formatDate(paid.date)}</Num> · {ft.paymentLabels[paid.method]}
            {paid.reference && <> · {paid.reference}</>}
          </p>
          {isDeposit && !money.updated && paid.amount !== money.deposit && (
            <p className="qe-line-meta qe-warn">
              {qt.pyInstead} <Nis n={money.deposit} />. {qt.pyMoved}
            </p>
          )}
        </div>
        <div className="qe-row">
          <b>{back ? <Minus n={-paid.amount} /> : <Nis n={paid.amount} />}</b>
          <span className="qe-ap-ok">{back ? qt.pyReturned : qt.pyReceived}</span>
          {canWrite && (
            <>
              {fixable && (
                <button type="button" className="btn-ghost qe-sm" disabled={busy || held} onClick={() => setOpen(paid.id)}>
                  {qt.pyFix}
                </button>
              )}
              <button
                type="button"
                className="btn-ghost qe-sm qe-danger"
                disabled={busy || held}
                onClick={() => {
                  if (confirm(back ? qt.pyVoidRefundConfirm : qt.pyVoidConfirm)) void write(() => voidPayment(paid.id))
                }}
              >
                {qt.pyVoid}
              </button>
            </>
          )}
        </div>
      </div>
    )
  }

  /** a payment still to be recorded: `why` it is owed, and the form behind its button */
  const owing = (kind: PaymentKind, owed: number, why: ReactNode, waits = false) => {
    const back = kind === 'refund'
    if (open === kind && money.open && canWrite) {
      return (
        <MoneyFields
          key={kind}
          {...form}
          fixed={kind !== 'deposit'}
          title={<>{labelOf[kind]} · {back ? qt.pyToReturn : qt.pyToCollect} <Nis n={owed} /></>}
          amount={owed}
          max={Math.abs(money.left)}
          confirmLabel={back ? qt.pyRefundChecked : qt.pyChecked}
          saveLabel={back ? qt.pyRefundSave : qt.pySave}
          onSave={(d) => void write(() => recordPayment(row.id, kind, d.amount, d.day, d.method, d.extra))}
        />
      )
    }
    return (
      <div key={kind} className="qe-money-row">
        <div>
          <b>{labelOf[kind]}</b>
          <p className="qe-line-meta">{why}</p>
        </div>
        <div className="qe-row">
          <b><Nis n={owed} /></b>
          {!back && <span className="qe-hint">{qt.pyNotYet}</span>}
          {canWrite && money.open && (
            <button type="button" className="btn-primary qe-sm" disabled={busy || waits} onClick={() => setOpen(kind)}>
              {back ? qt.pyRefundRecord : qt.pyRecord}
            </button>
          )}
        </div>
      </div>
    )
  }

  return (
    <section className="qe-card qe-stack">
      <h2 className="qe-h">{qt.pyTitle}</h2>
      {error && <DbError text={error} />}
      <progress className="qe-bar" max={100} value={pct} aria-label={qt.pyTitle} />
      <dl className="qe-three">
        <div><dt>{qt.pyTotal}</dt><dd><Nis n={money.total} /></dd></div>
        <div><dt>{qt.pyGot}</dt><dd className="qe-pos"><Nis n={money.got} /></dd></div>
        <div><dt>{money.left < 0 ? qt.pyToReturn : qt.pyLeft}</dt><dd className={money.left === 0 ? 'qe-pos' : 'qe-neg'}><Nis n={Math.abs(money.left)} /></dd></div>
      </dl>
      {money.before !== null && (
        <div className="qe-money-row">
          <div>
            <b>{qt.pyBefore}</b>
            <p className="qe-line-meta">{qt.pyBeforeHint}</p>
          </div>
          <b><Nis n={money.before} /></b>
        </div>
      )}
      {planned.map((kind) => {
        const paid = money.payments.find((p) => p.kind === kind)
        if (paid) return recorded(paid)
        const isDeposit = kind === 'deposit'
        // the balance waits for the deposit; until then it is what the deposit would leave
        const waits = !isDeposit && money.deposit > 0 && money.payments.length === 0
        const owed = isDeposit ? money.deposit : waits ? money.left - money.deposit : money.left
        // nothing to collect: a quote that comes to 0, or a deposit that covered it all
        if (owed <= 0) return null
        const due = isDeposit ? money.depositDue : row.event_date
        return owing(
          kind,
          owed,
          waits ? (
            qt.pyAfterDeposit
          ) : (
            <>
              {isDeposit ? qt.pyDepositDue : qt.pyBalanceDue}
              {due && <> · {qt.pyBy} <Num>{formatDate(due)}</Num></>}
              {due && due < today && <b className="qe-neg"> · {qt.pyLate}</b>}
            </>
          ),
          waits,
        )
      })}
      {money.payments.filter((p) => !planned.includes(p.kind)).map(recorded)}
      {after && owing(after, Math.abs(money.left), after === 'refund' ? qt.pyRefundDue : qt.pyExtraDue)}
      <p className="qe-hint">
        {qt.pyHint}
        {canWrite && money.payments.length > 1 && <> {qt.pyHeld}</>}
      </p>
    </section>
  )
}
