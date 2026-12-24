// The form of one amount of money: how much, when, how, and what goes with it. A payment
// received (PaymentsCard) and an expense (MoneyTab) are both written through it.
import { useState } from 'react'
import type { FormEvent, ReactNode } from 'react'
import type { FinancePaymentMethod } from '../../types'
import { PAYMENT_METHODS } from '../finance/categories'
import { useFT } from '../finance/i18n'
import { useQT } from './i18n'

interface MoneyDraft {
  /** what it is for (an expense); '' where the form does not ask */
  what: string
  amount: number
  day: string
  method: FinancePaymentMethod
  /** a payment's reference, an expense's supplier; '' for none */
  extra: string
}

interface Props {
  title?: ReactNode
  /** asks what the money is for, up to this many characters */
  whatMax?: number
  /** the amount expected, filled in; none for an expense */
  amount?: number
  /** a record being put right: what it says now */
  was?: { day: string; method: FinancePaymentMethod; extra: string }
  /** the amount is a fact, not a choice: a balance is recorded only in full */
  fixed?: boolean
  max?: number
  today: string
  busy: boolean
  /** a box that must be ticked first */
  confirmLabel?: string
  saveLabel: string
  extra: { label: string; max: number }
  onSave: (d: MoneyDraft) => void
  onCancel: () => void
}

export default function MoneyFields({ title, whatMax, amount, was, fixed, max, today, busy, confirmLabel, saveLabel, extra, onSave, onCancel }: Props) {
  const qt = useQT()
  const ft = useFT()
  const [d, setD] = useState({ what: '', amount: amount === undefined ? '' : String(amount), day: was?.day ?? today, method: (was?.method ?? '') as FinancePaymentMethod | '', extra: was?.extra ?? '' })
  const set = (patch: Partial<typeof d>) => setD((was) => ({ ...was, ...patch }))

  const submit = (e: FormEvent) => {
    e.preventDefault()
    if (d.method) onSave({ what: d.what.trim(), amount: fixed ? (amount ?? 0) : Number(d.amount), day: d.day, method: d.method, extra: d.extra.trim() })
  }

  return (
    <form className="qe-money-form" onSubmit={submit}>
      {title && <b>{title}</b>}
      <div className="qe-fields">
        {whatMax !== undefined && (
          <label className="qe-field">
            {qt.mnWhat}
            <input required maxLength={whatMax} value={d.what} onChange={(e) => set({ what: e.target.value })} />
          </label>
        )}
        <label className="qe-field">
          {fixed ? qt.mnAmountFixed : qt.mnAmount}
          <input
            type="number"
            dir="ltr"
            inputMode="decimal"
            required
            min="0.01"
            step="0.01"
            max={max}
            readOnly={fixed}
            // a fixed amount follows what is owed, also when it changed meanwhile
            value={fixed ? amount : d.amount}
            onChange={(e) => set({ amount: e.target.value })}
          />
        </label>
        <label className="qe-field">
          {qt.mnDay}
          <input type="date" dir="ltr" required max={today} value={d.day} onChange={(e) => set({ day: e.target.value })} />
        </label>
        <label className="qe-field">
          {qt.mnMethod}
          <select required value={d.method} onChange={(e) => set({ method: e.target.value as FinancePaymentMethod })}>
            <option value="">{qt.mnMethodPick}</option>
            {PAYMENT_METHODS.map((m) => (
              <option key={m} value={m}>
                {ft.paymentLabels[m]}
              </option>
            ))}
          </select>
        </label>
        <label className="qe-field">
          {extra.label}
          <input maxLength={extra.max} value={d.extra} onChange={(e) => set({ extra: e.target.value })} />
        </label>
      </div>
      {confirmLabel && (
        <label className="qe-check">
          <input type="checkbox" required />
          {confirmLabel}
        </label>
      )}
      <div className="qe-row">
        <button type="submit" className="btn-primary qe-sm" disabled={busy}>
          {saveLabel}
        </button>
        <button type="button" className="btn-ghost qe-sm" disabled={busy} onClick={onCancel}>
          {qt.cancel}
        </button>
      </div>
    </form>
  )
}
