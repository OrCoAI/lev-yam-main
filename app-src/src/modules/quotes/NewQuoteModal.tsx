import { useEffect, useState } from 'react'
import { createQuote, listLeadSources } from './api'
import { wanting } from './board'
import { useQT } from './i18n'
import type { QuotesStrings } from './i18n'
import type { LeadSource, NextStep, QuoteRow } from './types'

// What opens a quote: who, when, how many, what, and from where. The rest is filled on the quote itself.
const EMPTY = {
  customer_name: '',
  event_type: '',
  event_date: '',
  guests: '',
  lead_source_id: '',
}
type FormState = typeof EMPTY
// not asked here: filled on the quote, the hours starting from an event's usual ones
const LATER = { contact_person: '', phone: '', email: '', hours: '09:00–16:00' }

const FIELDS: { key: keyof FormState; label: keyof QuotesStrings; type?: string; required?: boolean }[] = [
  { key: 'customer_name', label: 'fCustomer', required: true },
  { key: 'event_date', label: 'fEventDate', type: 'date' },
  { key: 'guests', label: 'fGuests', type: 'number' },
  { key: 'event_type', label: 'fEventType' },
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
      const created = await createQuote({ ...form, ...LATER })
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
