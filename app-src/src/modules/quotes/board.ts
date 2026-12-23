// What the screens do with the board's answer (quotes.board, 72_quotes_board.sql). The stage and the
// next step are the database's alone; here is only where a step is done, and lists over the answers.
import { formatDate } from './format'
import type { StepFacts } from './i18n'
import { money } from './link/format'
import type { NextStep, QuoteRow, QuoteStatus, Stage, StepKey } from './types'

/** the quote screen's tabs, 'pay' for the payments on the sharing tab, and the contract's own page */
export type Place = 'edit' | 'talk' | 'share' | 'money' | 'pay' | 'contract'

export const PLACE: Partial<Record<StepKey, Place>> = {
  build: 'edit',
  date_change: 'edit',
  publish: 'share',
  publish_update: 'share',
  link: 'share',
  send: 'share',
  approve: 'share',
  approve_last: 'share',
  extend: 'share',
  answer: 'talk',
  contract: 'contract',
  contract_fix: 'contract',
  sign_now: 'contract',
  deposit: 'pay',
  balance: 'pay',
  expenses: 'money',
}

/** A stored status in the stages' words. */
export const stageOfStatus = (s: QuoteStatus): Stage => (s === 'approved' ? 'agreed' : s)

// a date or a sum inside a right-to-left line keeps its own direction
const own = (s: string) => `\u2068${s}\u2069`

export const stepFacts = (n: NextStep): StepFacts => ({
  n: n.unseen,
  day: n.day ? own(formatDate(n.day)) : '',
  amount: n.amount === null ? '' : own(`₪${money(n.amount)}`),
  version: own(String(n.version ?? '')),
})

/** by event day, a quote with no date last */
export const byDay = (a: QuoteRow, b: QuoteRow): number => (a.event_date ?? '9').localeCompare(b.event_date ?? '9')

export type Filter = 'us' | Stage | null

export const passes = (n: NextStep, f: Filter): boolean => f === null || (f === 'us' ? n.who === 'us' : n.stage === f)

/** What is Lev Yam's to do: what is late first, then by event day. */
export const todoOf = (quotes: QuoteRow[], board: Record<string, NextStep>): QuoteRow[] =>
  quotes
    .filter((q) => board[q.id].who === 'us')
    .sort((a, b) => Number(board[b.id].late) - Number(board[a.id].late) || byDay(a, b))

/** The customer's steps (ADR 0091), by their names on the customer's page, and the one they are at:
 *  -1 before the quote reached them, past the last once all is paid. */
export function customerAt(stage: Stage, hasDeposit: boolean): { steps: ('step1' | 'step2' | 'step3' | 'step4')[]; now: number } {
  const steps = hasDeposit ? (['step1', 'step2', 'step3', 'step4'] as const) : (['step1', 'step2', 'step4'] as const)
  const at: Partial<Record<Stage, number>> = { sent: 0, expired: 0, agreed: 1, signed: 2, deposit: steps.length - 1, paid: steps.length }
  return { steps: [...steps], now: at[stage] ?? -1 }
}

/** The quotes that still want a day: not declined, not expired. */
export const wanting = (quotes: QuoteRow[], board: Record<string, NextStep>, day: string): QuoteRow[] =>
  quotes.filter((q) => q.event_date === day && !['declined', 'expired'].includes(board[q.id].stage))
