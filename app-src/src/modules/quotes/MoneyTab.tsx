// The quote screen's רווח tab, for whoever sees the books: what the event brings in per vertical,
// what was spent on it, and what is left (71_quotes_money.sql). An expense is typed here, or one
// already in finance is attached; either way its amount lives in the books alone. The customer
// never sees any of this.
import { useState } from 'react'
import { addExpense, attachExpense, listAttachable, voidExpense } from './api'
import { newLineId } from './content'
import { formatDate } from './format'
import { useI18n } from '../../lib/i18n'
import { useFT } from '../finance/i18n'
import { useQT } from './i18n'
import { Minus, Nis, Num } from './link/format'
import { IMG } from './link/icons'
import MoneyFields from './MoneyFields'
import { VERTICALS } from './types'
import type { AttachableExpense, QuoteMoney, Vertical } from './types'
import { useIsraelToday } from './useToday'
import { DbError } from './DbError'
import type { Money } from './useMoney'

/** A signed amount: a loss is −₪250 */
const Signed = ({ n }: { n: number }) => (
  <span className={n < 0 ? 'qe-neg' : 'qe-pos'}>
    {n < 0 ? <Minus n={-n} /> : <Nis n={n} />}
  </span>
)

export default function MoneyTab({ quoteId, books, canWrite }: { quoteId: string; books: Money; canWrite: boolean }) {
  const qt = useQT()
  const ft = useFT()
  const { lang } = useI18n()
  const today = useIsraelToday()
  const { money, error, busy, run } = books
  // the one form open: a new expense (with the id it is sent under, however many times), or the list of finance's free expenses (null while it is read)
  const [open, setOpen] = useState<{ v: Vertical; kind: 'add'; id: string } | { v: Vertical; kind: 'attach' } | null>(null)
  const [free, setFree] = useState<AttachableExpense[] | null>(null)
  const [freeError, setFreeError] = useState('')

  if (!money) return <section className="qe-card muted">{error ? <DbError text={error} /> : qt.loading}</section>

  const write = async (fn: () => Promise<QuoteMoney>) => {
    if (await run(fn)) setOpen(null)
  }
  const openAttach = (v: Vertical) => {
    setOpen({ v, kind: 'attach' })
    setFree(null)
    setFreeError('')
    listAttachable(quoteId).then(setFree, (e: Error) => setFreeError(e.message))
  }
  // a quote reopened after its expenses were written still shows them
  if (!money.open && money.expenses.length === 0) {
    return (
      <section className="qe-card qe-stack">
        <h2 className="qe-h">{qt.mnClosedTitle}</h2>
        <p className="qe-hint">{qt.mnClosed}</p>
      </section>
    )
  }

  const sum = (k: 'income' | 'expense') => money.profit.reduce((n, r) => n + r[k], 0)
  const rows = [
    ...money.profit.map((r) => ({ key: r.vertical as string, name: qt.vertical[r.vertical], income: r.income, expense: r.expense })),
    { key: 'total', name: qt.mnTotal, income: sum('income'), expense: sum('expense') },
  ]

  return (
    <>
      {error && <DbError text={error} />}
      <section className="qe-card qe-stack">
        <h2 className="qe-h">{qt.mnTitle}</h2>
        <table className="qe-profit">
          <thead>
            <tr>
              <th scope="col">{qt.mnVertical}</th>
              <th scope="col">{qt.mnIncome}</th>
              <th scope="col">{qt.mnExpense}</th>
              <th scope="col">{qt.tabMoney}</th>
            </tr>
          </thead>
          <tbody>
            {rows.map((r) => (
              <tr key={r.key}>
                <th scope="row">{r.name}</th>
                <td><Nis n={r.income} /></td>
                <td><Nis n={r.expense} /></td>
                <td><Signed n={r.income - r.expense} /></td>
              </tr>
            ))}
          </tbody>
        </table>
        <p className="qe-hint">
          {qt.mnBasis} {qt.mnGot} <Nis n={money.got} />.
        </p>
      </section>

      {VERTICALS.map((v) => {
        const mine = money.expenses.filter((x) => x.vertical === v)
        const kind = canWrite && open?.v === v ? open.kind : null
        return (
          <section key={v} className="qe-card qe-vert" data-v={v}>
            <div className="qe-vert-head">
              <img src={IMG[v]} alt="" />
              <h3>{qt.mnExpensesOf(qt.vertical[v])}</h3>
              <Nis n={money.profit.find((r) => r.vertical === v)?.expense ?? 0} />
            </div>
            {mine.map((x) => (
              <div key={x.id} className="qe-line qe-money-row" data-void={x.voided || undefined}>
                <div>
                  <b className="qe-line-name">{x.what}</b>
                  <p className="qe-line-meta">
                    {x.supplier && <>{x.supplier} · </>}
                    <Num>{formatDate(x.date)}</Num>
                    {x.method && <> · {ft.paymentLabels[x.method]}</>}
                    {x.attached && <> · {qt.mnAttached}</>}
                    {x.voided && <> · {qt.mnVoided}</>}
                  </p>
                </div>
                <div className="qe-row">
                  <b className="qe-amt"><Nis n={x.amount} /></b>
                  {canWrite && !x.voided && (
                    <button
                      type="button"
                      className="btn-ghost qe-sm qe-danger"
                      disabled={busy}
                      onClick={() => {
                        if (confirm(x.attached ? qt.mnDetachConfirm : qt.mnVoidConfirm)) void write(() => voidExpense(x.id))
                      }}
                    >
                      {x.attached ? qt.mnDetach : qt.mnVoid}
                    </button>
                  )}
                </div>
              </div>
            ))}
            {mine.length === 0 && <p className="qe-empty">{qt.mnNone}</p>}
            {canWrite && money.open && kind === null && (
              <div className="qe-vert-foot">
                <button type="button" className="btn-ghost qe-sm" disabled={busy} onClick={() => setOpen({ v, kind: 'add', id: newLineId() })}>
                  {qt.mnAdd}
                </button>
                <button type="button" className="btn-ghost qe-sm" disabled={busy} onClick={() => openAttach(v)}>
                  {qt.mnAttach}
                </button>
              </div>
            )}
            {kind === 'add' && open?.kind === 'add' && (
              <MoneyFields
                whatMax={80}
                today={today}
                busy={busy}
                saveLabel={qt.mnSave}
                extra={{ label: qt.mnSupplier, max: 60 }}
                onCancel={() => setOpen(null)}
                onSave={(d) => void write(() => addExpense(quoteId, open.id, v, d.what, d.amount, d.day, d.method, d.extra))}
              />
            )}
            {kind === 'attach' && (
              <div className="qe-picker">
                {freeError ? <DbError text={freeError} /> : !free ? <p className="qe-empty">{qt.loading}</p> : free.length === 0 && <p className="qe-empty">{qt.mnNoFree}</p>}
                {free?.map((f) => (
                  <button key={f.id} type="button" disabled={busy} onClick={() => void write(() => attachExpense(quoteId, v, f.id))}>
                    <b>{f.note || (lang === 'ar' ? f.ar : f.he)}</b>
                    <Nis n={f.amount} />
                    <small>
                      <Num>{formatDate(f.date)}</Num>
                      {f.note && <> · {lang === 'ar' ? f.ar : f.he}</>}
                    </small>
                  </button>
                ))}
                <div className="qe-row">
                  <button type="button" className="btn-ghost qe-sm" onClick={() => setOpen(null)}>
                    {qt.mnClose}
                  </button>
                </div>
              </div>
            )}
          </section>
        )
      })}
    </>
  )
}
