// How the quote screen shows an event detail: as the quote holds it (the edit tab), and as a
// customer's change request states it (the edit tab's tag and the conversation tab).
import type { ReactNode } from 'react'
import { factDraft, joinHours, type FactKey } from './content'
import { formatDate } from './format'
import { Num } from './link/format'
import type { LeadSource, QuoteRow, RequestField } from './types'

/** A detail as the quote holds it now. */
export function factValue(k: FactKey, row: QuoteRow, leads: readonly LeadSource[] = []): ReactNode {
  const { a } = factDraft(k, row)
  if (k === 'lead') return leads.find((l) => l.id === a)?.label || '—'
  if (k === 'date') return a ? <Num>{formatDate(a)}</Num> : '—'
  // hours kept as they were written: an older value may be free text
  if (k === 'hours') return row.hours ? <Num>{row.hours}</Num> : '—'
  if (k === 'phone' || k === 'guests') return a ? <Num>{a}</Num> : '—'
  return a || '—'
}

/** A detail as a change request states it; for hours a is the start and b the end. */
export function requestValue(field: RequestField, a: string, b: string): ReactNode {
  if (field === 'date') return <Num>{a ? formatDate(a) : '—'}</Num>
  if (field === 'hours') return <Num>{joinHours(a, b) || '—'}</Num>
  if (field === 'guests') return <Num>{a || '—'}</Num>
  return <bdi>{a || '—'}</bdi>
}
