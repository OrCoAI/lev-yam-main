// The payments of a signed quote (71_quotes_money.sql), at the top of the שיתוף tab: what was
// received and what is left, and a row per payment. A payment is recorded once, with the amount
// that came in; a deposit other than the planned one moves the difference to the balance, and the
// balance is recorded only in full. Taking a recording back is a reversal in the books. The
// quote's own status follows ('paid' once nothing is left), so every write reads it again.
import { useState } from 'react'
import { correctPayment, recordPayment, voidPayment } from './api'
import { formatDate } from './format'
import { useFT } from '../finance/i18n'
import { useQT } from './i18n'
import { Nis, Num } from './link/format'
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
  const kinds: PaymentKind[] = money.deposit > 0 ? ['deposit', 'balance'] : ['balance']
  const pct = money.total > 0 ? Math.min(100, (money.got / money.total) * 100) : 100

  return (
    <section className="qe-card qe-stack">
      <h2 className="qe-h">{qt.pyTitle}</h2>
      {error && <DbError text={error} />}
      <progress className="qe-bar" max={100} value={pct} aria-label={qt.pyTitle} />
      <dl className="qe-three">
        <div><dt>{qt.pyTotal}</dt><dd><Nis n={money.total} /></dd></div>
        <div><dt>{qt.pyGot}</dt><dd className="qe-pos"><Nis n={money.got} /></dd></div>
        <div><dt>{qt.pyLeft}</dt><dd className={money.left > 0 ? 'qe-neg' : 'qe-pos'}><Nis n={money.left} /></dd></div>
      </dl>
      {kinds.map((kind) => {
        const paid = money.payments.find((p) => p.kind === kind)
        const isDeposit = kind === 'deposit'
        const label = isDeposit ? qt.pyDeposit : money.deposit > 0 ? qt.pyBalance : qt.pyFull
        const due = isDeposit ? money.depositDue : row.event_date
        // the balance waits for the deposit; until then it is what the deposit would leave
        const waits = !isDeposit && money.deposit > 0 && money.payments.length === 0
        const owed = isDeposit ? money.deposit : waits ? money.left - money.deposit : money.left
        // a balance is recorded only in full
        const form = { fixed: !isDeposit, today, busy, extra: { label: qt.pyRef, max: 40 }, onCancel: () => setOpen(null) }
        // the balance is taken back before the deposit it follows
        const held = isDeposit && money.payments.length > 1
        if (paid && open === paid.id && canWrite && money.open && !held) {
          return (
            <MoneyFields
              key={paid.id}
              {...form}
              title={<>{qt.pyFix} · {label}</>}
              amount={paid.amount}
              was={{ day: paid.date, method: paid.method, extra: paid.reference }}
              max={money.left + paid.amount}
              saveLabel={qt.pyFixSave}
              onSave={(d) => void write(() => correctPayment(paid.id, d.amount, d.day, d.method, d.extra))}
            />
          )
        }
        if (paid) {
          return (
            <div key={kind} className="qe-money-row">
              <div>
                <b>{label}</b>
                <p className="qe-line-meta">
                  {qt.pyGotOn}<Num>{formatDate(paid.date)}</Num> · {ft.paymentLabels[paid.method]}
                  {paid.reference && <> · {paid.reference}</>}
                </p>
                {isDeposit && paid.amount !== money.deposit && (
                  <p className="qe-line-meta qe-warn">
                    {qt.pyInstead} <Nis n={money.deposit} />. {qt.pyMoved}
                  </p>
                )}
                {canWrite && held && <p className="qe-line-meta">{qt.pyHeld}</p>}
              </div>
              <div className="qe-row">
                <b><Nis n={paid.amount} /></b>
                <span className="qe-ap-ok">{qt.pyReceived}</span>
                {canWrite && (
                  <>
                    {money.open && (
                      <button type="button" className="btn-ghost qe-sm" disabled={busy || held} onClick={() => setOpen(paid.id)}>
                        {qt.pyFix}
                      </button>
                    )}
                    <button
                      type="button"
                      className="btn-ghost qe-sm qe-danger"
                      disabled={busy || held}
                      onClick={() => {
                        if (confirm(qt.pyVoidConfirm)) void write(() => voidPayment(paid.id))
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
        // nothing to collect: a quote that comes to 0, or a deposit that covered it all
        if (owed <= 0) return null
        if (open === kind && money.open) {
          return (
            <MoneyFields
              key={kind}
              {...form}
              title={<>{label} · {qt.pyToCollect} <Nis n={owed} /></>}
              amount={owed}
              max={money.left}
              confirmLabel={qt.pyChecked}
              saveLabel={qt.pySave}
              onSave={(d) => void write(() => recordPayment(row.id, kind, d.amount, d.day, d.method, d.extra))}
            />
          )
        }
        return (
          <div key={kind} className="qe-money-row">
            <div>
              <b>{label}</b>
              <p className="qe-line-meta">
                {waits ? (
                  qt.pyAfterDeposit
                ) : (
                  <>
                    {isDeposit ? qt.pyDepositDue : qt.pyBalanceDue}
                    {due && <> · {qt.pyBy} <Num>{formatDate(due)}</Num></>}
                    {due && due < today && <b className="qe-neg"> · {qt.pyLate}</b>}
                  </>
                )}
              </p>
            </div>
            <div className="qe-row">
              <b><Nis n={owed} /></b>
              <span className="qe-hint">{qt.pyNotYet}</span>
              {canWrite && money.open && (
                <button type="button" className="btn-primary qe-sm" disabled={busy || waits} onClick={() => setOpen(kind)}>
                  {qt.pyRecord}
                </button>
              )}
            </div>
          </div>
        )
      })}
      <p className="qe-hint">{qt.pyHint}</p>
    </section>
  )
}
