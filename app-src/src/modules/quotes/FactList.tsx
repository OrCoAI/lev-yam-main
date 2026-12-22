// The lines of "עיקרי ההסכם" the template sets, shown and — where they may be changed — edited in
// place (EditList): a line's name, its value and a note. FactFields, the value and the note, is
// also the contract screen's form for one contract's line.
import { useState } from 'react'
import type { FormEvent } from 'react'
import { LIMITS, addFact, editFact, factOk, removeFact } from './contract'
import type { TemplateFact } from './contract'
import EditList, { FormButtons } from './EditList'
import { useQT } from './i18n'

export function FactFields({
  value,
  note,
  onValue,
  onNote,
  autoFocus = false,
}: {
  value: string
  note: string
  onValue: (v: string) => void
  onNote: (v: string) => void
  autoFocus?: boolean
}) {
  const qt = useQT()
  return (
    <div className="qe-fields">
      <label className="qe-field">
        {qt.ctValue}
        <input value={value} maxLength={LIMITS.value} dir="auto" onChange={(e) => onValue(e.target.value)} autoFocus={autoFocus} />
      </label>
      <label className="qe-field">
        {qt.ctNote}
        <input value={note} maxLength={LIMITS.value} onChange={(e) => onNote(e.target.value)} />
      </label>
    </div>
  )
}

function FactForm({
  fact,
  onSave,
  onCancel,
  onDelete,
}: {
  fact?: TemplateFact
  onSave: (f: Omit<TemplateFact, 'key'>) => void
  onCancel: () => void
  onDelete?: () => void
}) {
  const qt = useQT()
  const [label, setLabel] = useState(fact?.label ?? '')
  const [value, setValue] = useState(fact?.value ?? '')
  const [note, setNote] = useState(fact?.note ?? '')
  const ok = factOk({ label, value, note })
  const submit = (e: FormEvent) => {
    e.preventDefault()
    if (ok) onSave({ label, value, note })
  }
  return (
    <form className="qe-line editing" onSubmit={submit}>
      <label className="qe-field">
        {qt.tplFactLabel}
        <input value={label} required maxLength={LIMITS.label} onChange={(e) => setLabel(e.target.value)} autoFocus />
      </label>
      <FactFields value={value} note={note} onValue={setValue} onNote={setNote} />
      {!ok && label !== '' && <p className="qe-error">{qt.tplBadFact}</p>}
      <FormButtons ok={ok} onCancel={onCancel} onDelete={onDelete} />
    </form>
  )
}

export const factKey = (f: Pick<TemplateFact, 'key'>): string => f.key

export default function FactList({
  facts,
  open,
  onOpen,
  canEdit,
  onChange,
}: {
  facts: TemplateFact[]
  open: string | null
  onOpen: (id: string | null) => void
  canEdit: boolean
  onChange: (next: TemplateFact[]) => void
}) {
  const qt = useQT()
  return (
    <EditList
      items={facts}
      idOf={factKey}
      open={open}
      onOpen={onOpen}
      canEdit={canEdit}
      max={LIMITS.facts}
      addLabel={qt.tplAddFact}
      onChange={onChange}
      row={(f) => (
        <div className="qe-line-top">
          <div>
            <div className="qe-line-name">{f.label}</div>
            {f.note && <div className="qe-line-meta">{f.note}</div>}
          </div>
          <div className="qe-line-total" dir="auto">
            {f.value || <span className="ce-blank">{qt.ctNoValue}</span>}
          </div>
        </div>
      )}
      form={({ item, done, cancel }) => (
        <FactForm
          fact={item}
          onCancel={cancel}
          onSave={(d) => done(item ? editFact(facts, item.key, d) : addFact(facts, d))}
          onDelete={
            item
              ? () => {
                  if (confirm(qt.confirmDeleteField(item.label))) done(removeFact(facts, item.key))
                }
              : undefined
          }
        />
      )}
    />
  )
}
