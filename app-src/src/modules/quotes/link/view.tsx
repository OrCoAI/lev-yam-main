// What follows from the page's state alone: the step the customer is on, whether a contract
// exists yet, and the amount that is due now.
import type { ReactNode } from 'react'
import { dmy, Nis, Num } from './format'
import { useT } from './i18n'
import { useLink } from './store'
import type { View } from './types'

/** Index of the step the customer is on. An expired quote is back at step one. */
export const currentStep = (view: View): number =>
  view === 'deposit' ? 3 : view === 'signed' ? 2 : view === 'contract' ? 1 : 0

/** The contract was signed: the deposit is due, or it was received. */
export const isSignedView = (view: View): boolean => view === 'signed' || view === 'deposit'

/** The quote was approved, so a contract exists (to sign, or signed) and the quote is its appendix. */
export const hasContract = (view: View): boolean => view === 'contract' || isSignedView(view)

interface PayLine {
  key: string
  label: ReactNode
  n: number
}

/** "includes VAT", or "VAT not included" on a quote that adds none. */
export function useVatWord(): string {
  const { t } = useT()
  return t(useLink().q.vat ? 'inclVat' : 'noVat')
}

/** The two payments of a quote: the deposit by its due date (once signing set one), the balance on the event day. */
export function usePayLines(): [deposit: PayLine, balance: PayLine] {
  const { t, tn } = useT()
  const { q, tot } = useLink()
  const due = q.depositDue ? <> · {tn('until', { d: <Num>{q.depositDue}</Num> })}</> : null
  return [
    { key: 'deposit', label: <>{t('depositLab', { p: q.depositPct })}{due}</>, n: tot.deposit },
    { key: 'balance', label: `${t('balanceLab')} · ${t('onDay')}`, n: tot.balance },
  ]
}

interface Due {
  label: string
  amount: number
  /** the line under the amount: what it includes, or by when */
  sub: ReactNode
  /** the same amount's one-line label in the phone dock */
  dockLabel: ReactNode
  /** the two rows that put the amount in context */
  rows: PayLine[]
}

/** The amount that matters now: the total until the contract is signed, then the deposit, then the balance. */
export function useDue(): Due {
  const { t, tn } = useT()
  const { s, q, tot } = useLink()
  const [deposit, balance] = usePayLines()
  const vatWord = useVatWord()
  const total: PayLine = { key: 'total', label: `${t('contractTotal')} · ${vatWord}`, n: tot.total }
  if (s.view === 'deposit') {
    const d = <Num>{dmy(q.date)}</Num>
    return {
      label: t('balanceNow'),
      amount: tot.balance,
      sub: tn('untilEvent', { d }),
      dockLabel: tn('dockBalance', { d }),
      rows: [total, { key: 'got', label: t('depositGot'), n: tot.deposit }],
    }
  }
  if (s.view === 'signed') {
    // the due date comes with the money's planning; until the page knows it, none is shown
    const d = <Num>{q.depositDue}</Num>
    return {
      label: t('depositNow'),
      amount: tot.deposit,
      sub: q.depositDue ? tn('until', { d }) : null,
      dockLabel: q.depositDue ? tn('dockDeposit', { d }) : t('depositNow'),
      rows: [total, balance],
    }
  }
  return {
    label: t('total'),
    amount: tot.total,
    sub: q.vat ? <>{vatWord} · {tn('exVat', { a: <Nis n={tot.net} /> })}</> : vatWord,
    dockLabel: t('dockTotal', { vat: vatWord }),
    rows: [deposit, balance],
  }
}
