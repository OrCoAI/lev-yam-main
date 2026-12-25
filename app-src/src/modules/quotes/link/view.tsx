// What follows from the page's state alone: the step the customer is on, whether a contract
// exists yet, and the amount that is due now.
import type { ReactNode } from 'react'
import { dmy, Nis, Num } from './format'
import { useT, type DictKey } from './i18n'
import { useLink } from './store'
import type { Totals } from './totals'
import type { Payment, View } from './types'

/** The view of a signed quote: the deposit is due, the balance is left, or all of it was received. */
export const signedView = (p: Payment): View => (p.left <= 0 ? 'paid' : p.got > 0 || p.deposit <= 0 ? 'deposit' : 'signed')

/** There is a deposit to pay: as the quote says until the signing, then as the payment does (it may have been waived since). */
export const hasDeposit = (tot: Totals, p: Payment | null): boolean => (p ? p.deposit : tot.deposit) > 0

const STEPS: { view: View; label: DictKey }[] = [
  { view: 'quote', label: 'step1' },
  { view: 'contract', label: 'step2' },
  { view: 'signed', label: 'step3' },
  { view: 'deposit', label: 'step4' },
]

/** The steps of this quote (one without a deposit has no deposit step) and the one the customer is
 *  on: past the last once all is paid; an expired quote is back at the first. */
export function useSteps(): { labels: DictKey[]; now: number } {
  const { s, tot } = useLink()
  const steps = STEPS.filter((x) => x.view !== 'signed' || hasDeposit(tot, s.payment))
  return {
    labels: steps.map((x) => x.label),
    now: s.view === 'paid' ? steps.length : Math.max(0, steps.findIndex((x) => x.view === s.view)),
  }
}

/** The contract was signed; the rest is payment. */
export const isSignedView = (view: View): boolean => view === 'signed' || view === 'deposit' || view === 'paid'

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

/** The quote's payments as agreed: the deposit, if it has one, by its due date (once signing set
 *  one), and the balance on the event day. */
export function usePayLines(): PayLine[] {
  const { t, tn } = useT()
  const { s, q, tot } = useLink()
  const day = s.payment?.depositDue
  const due = day ? <> · {tn('until', { d: <Num>{day}</Num> })}</> : null
  const balance = { key: 'balance', label: `${t(tot.deposit > 0 ? 'balanceLab' : 'step4')} · ${t('onDay')}`, n: tot.balance }
  return tot.deposit > 0 ? [{ key: 'deposit', label: <>{t('depositLab', { p: q.depositPct })}{due}</>, n: tot.deposit }, balance] : [balance]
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

/** The amount that matters now: the total until the contract is signed, then the deposit, then the
 *  balance, then what was received. Once signed, the amounts are those the function's answer gives. */
export function useDue(): Due {
  const { t, tn } = useT()
  const { s, q, tot } = useLink()
  const lines = usePayLines()
  const vatWord = useVatWord()
  const p = s.payment
  const now = p?.total ?? tot.total
  const total: PayLine = { key: 'total', label: `${t(p?.update ? 'updatedTotal' : 'contractTotal')} · ${vatWord}`, n: now }
  if (p && s.view === 'paid') {
    return { label: t('sPaid'), amount: p.got, sub: vatWord, dockLabel: t('sPaid'), rows: [] }
  }
  if (p && s.view === 'deposit') {
    const d = <Num>{dmy(q.date)}</Num>
    const some = hasDeposit(tot, p) || p.got > 0
    // the amount grew after all was received: it is not what the event day was to bring
    const late = p.extra
    return {
      label: t(some ? 'balanceNow' : 'total'),
      amount: p.left,
      sub: q.date && !late ? tn('untilEvent', { d }) : null,
      dockLabel: q.date && !late ? tn(some ? 'dockBalance' : 'dockFull', { d }) : t(some ? 'balanceNow' : 'total'),
      rows: some ? [total, { key: 'got', label: t(p.got === p.deposit ? 'depositGot' : 'gotSoFar'), n: p.got }] : [],
    }
  }
  if (p && s.view === 'signed') {
    const d = <Num>{p.depositDue}</Num>
    return {
      label: t('depositNow'),
      amount: p.deposit,
      sub: p.depositDue ? tn('until', { d }) : null,
      dockLabel: p.depositDue ? tn('dockDeposit', { d }) : t('depositNow'),
      rows: [total, { key: 'balance', label: `${t('balanceLab')} · ${t('onDay')}`, n: p.left - p.deposit }],
    }
  }
  return {
    label: t('total'),
    amount: tot.total,
    sub: q.vat ? <>{vatWord} · {tn('exVat', { a: <Nis n={tot.net} /> })}</> : vatWord,
    dockLabel: t('dockTotal', { vat: vatWord }),
    rows: lines,
  }
}
