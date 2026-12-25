// What the screens do with the board's answer (quotes.board, 72_quotes_board.sql). The stage and the
// next step are the database's alone; here is only where a step is done, and lists over the answers.
import { formatDate } from './format'
import type { StepFacts } from './i18n'
import { money } from './link/format'
import type { NextStep, QuoteRow, QuoteStatus, Stage, StepKey } from './types'

/** the quote screen's tabs, 'pay' for the payments on the sharing tab, 'change' for the card of updates above them, and the contract's own page */
export type Place = 'edit' | 'talk' | 'share' | 'money' | 'pay' | 'change' | 'contract'

/** the steps a quote is closed at, or opened again */
export const CLOSES: Partial<Record<StepKey, boolean>> = { close: true, expenses: true, done: false }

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
  extra: 'pay',
  refund: 'pay',
  approve_change: 'change',
  expenses: 'money',
}

/** what this user may do, as the places ask it (the database checks again) */
export interface May {
  manage: boolean
  contracts: boolean
  money: boolean
}
export const canGo = (place: Place, may: May): boolean =>
  place === 'contract' ? may.contracts : place === 'pay' ? may.manage && may.money : place === 'share' ? may.manage : place === 'money' ? may.money : true

/** How often a staff screen asks the board whether anything moved. */
export const STAFF_ASK_MS = 10_000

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

/** the list of quotes, nearest event first: what is ahead, then what has no day yet, then what passed, the latest first */
export const byNearest = (today: string) => (a: QuoteRow, b: QuoteRow): number => {
  const rank = (q: QuoteRow) => (!q.event_date ? 1 : q.event_date >= today ? 0 : 2)
  return rank(a) - rank(b) || (rank(a) === 2 ? byDay(b, a) : byDay(a, b))
}

/** whose turn and which stage: two questions, asked apart or together */
export interface Filter {
  mine: boolean
  stage: Stage | null
}

export const passes = (n: NextStep, f: Filter): boolean => (!f.mine || n.who === 'us') && (f.stage === null || n.stage === f.stage)

/** The stages that are set by recording what happened — an approval, a signature, a payment — and
 *  where that is recorded. The status menu offers them beside the ones a tap alone sets. */
export interface Door {
  stage: 'agreed' | 'signed' | 'deposit' | 'paid'
  place: Place
}
export const doorsOf = (n: NextStep, vertical: boolean, may: May): Door[] => stagesAhead(n, vertical).filter((d) => canGo(d.place, may))

function stagesAhead(n: NextStep, vertical: boolean): Door[] {
  if (!vertical || n.who === 'none') return []
  if (n.stage === 'sent' && n.version !== null) return [{ stage: 'agreed', place: 'share' }]
  if (n.stage === 'agreed') return [{ stage: 'signed', place: 'contract' }]
  if (n.stage === 'signed' && n.step === 'deposit') return [{ stage: 'deposit', place: 'pay' }]
  if (n.stage === 'signed' || n.stage === 'deposit') return [{ stage: 'paid', place: 'pay' }]
  return []
}

/** Nothing on the home moved between two answers of the board. */
export function sameBoard(a: Record<string, NextStep>, b: Record<string, NextStep>): boolean {
  const ids = Object.keys(a)
  return ids.length === Object.keys(b).length && ids.every((id) => JSON.stringify(a[id]) === JSON.stringify(b[id]))
}

/** What is Lev Yam's to do: what is late first, then where the customer has another version, then by event day. */
export const todoOf = (quotes: QuoteRow[], board: Record<string, NextStep>): QuoteRow[] => {
  const rank = (q: QuoteRow): number => (board[q.id].late ? 0 : board[q.id].gap ? 1 : 2)
  return quotes.filter((q) => board[q.id].who === 'us').sort((x, y) => rank(x) - rank(y) || byDay(x, y))
}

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
