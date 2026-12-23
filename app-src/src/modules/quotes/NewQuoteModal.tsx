import { useEffect, useState } from 'react'
import { createQuote, listLeadSources } from './api'
import { wanting } from './board'
import { useQT } from './i18n'
import type { QuotesStrings } from './i18n'
import type { LeadSource, NextStep, QuoteRow } from './types'

const EMPTY = {
  customer_name: '',
  contact_person: '',
  phone: '',
  email: '',
  event_type: '',
  event_date: '',
  guests: '',
  // the usual hours of an event, so most quotes need no typing here
  hours: '09:00–16:00',
  lead_source_id: '',
}
type FormState = typeof EMPTY

const FIELDS: { key: keyof FormState; label: keyof QuotesStrings; type?: string; required?: boolean }[] = [
  { key: 'customer_name', label: 'fCustomer', required: true },
  { key: 'contact_person', label: 'fContact' },
  { key: 'phone', label: 'fPhone', type: 'tel' },
  { key: 'email', label: 'fEmail', type: 'email' },
  { key: 'event_type', label: 'fEventType' },
  { key: 'event_date', label: 'fEventDate', type: 'date' },
  { key: 'guests', label: 'fGuests', type: 'number' },
  { key: 'hours', label: 'fHours' },
]

export default function NewQuoteModal({
  day,
  onClose,
  onCreated,
  existingQuotes,
  board,
}: {
  /** the event day it opens with, '' for none */
  day: string
  onClose: () => void
  onCreated: (id: string) => void
  existingQuotes: QuoteRow[]
  board: Record<string, NextStep>
}) {
  const qt = useQT()
  const [form, setForm] = useState<FormState>({ ...EMPTY, event_date: day })
  const [saving, setSaving] = useState(false)
  const [leads, setLeads] = useState<LeadSource[] | null>(null)

  useEffect(() => {
    // a failed read leaves the picker out; the quote can still be created without a source
    listLeadSources()
      .then(setLeads)
      .catch(() => setLeads([]))
  }, [])

  // the source is required whenever there is one to pick
  const leadMissing = leads === null || (leads.length > 0 && !form.lead_source_id)

  const submit = async () => {
    if (form.event_date) {
      const conflict = wanting(existingQuotes, board, form.event_date)[0]
      if (conflict && !confirm(qt.dateConflictConfirm(conflict.customer_name, qt.stage[board[conflict.id].stage]))) return
    }
    setSaving(true)
    try {
      const created = await createQuote(form)
      onCreated(created.id)
    } catch (e) {
      alert((e as Error).message)
    } finally {
      setSaving(false)
    }
  }

  return (
    <div className="modal-overlay" onClick={onClose}>
      <div className="modal-box" onClick={(e) => e.stopPropagation()}>
        <div className="modal-title">{qt.newQuoteTitle}</div>
        {FIELDS.map((f) => (
          <label key={f.key} className="modal-field">
            {qt[f.label] as string}
            {f.required ? ' *' : ''}
            <input
              type={f.type ?? 'text'}
              // a range in a right-to-left field would read backwards
              {...(f.key === 'hours' && { dir: 'ltr', style: { textAlign: 'end' } })}
              value={form[f.key]}
              onChange={(e) => setForm((prev) => ({ ...prev, [f.key]: e.target.value }))}
              autoFocus={f.key === 'customer_name'}
            />
          </label>
        ))}
        {leads && leads.length > 0 && (
          <label className="modal-field">
            {qt.fLead} *
            <select
              value={form.lead_source_id}
              onChange={(e) => setForm((prev) => ({ ...prev, lead_source_id: e.target.value }))}
            >
              <option value="" disabled>
                {qt.leadPick}
              </option>
              {leads.map((l) => (
                <option key={l.id} value={l.id}>
                  {l.label}
                </option>
              ))}
            </select>
          </label>
        )}
        <div className="modal-actions">
          <button
            className="btn-primary"
            disabled={!form.customer_name.trim() || leadMissing || saving}
            onClick={submit}
          >
            {saving ? qt.creating : qt.create}
          </button>
          <button className="btn-ghost" onClick={onClose}>
            {qt.cancel}
          </button>
        </div>
      </div>
    </div>
  )
}
