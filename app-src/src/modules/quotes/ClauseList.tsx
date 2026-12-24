// The clauses of a contract or of the template, shown and — where they may be changed — edited in
// place (EditList): a clause opens into a form (title, text, delete), moves up or down, and a new
// one is added at the end. The last clause cannot be deleted: a contract has at least one.
import { useState } from 'react'
import type { FormEvent } from 'react'
import { LIMITS, addClause, clauseOk, editClause, removeClause } from './contract'
import type { Clause } from './contract'
import EditList, { FormButtons } from './EditList'
import { useQT } from './i18n'
import { Num } from './link/format'

function ClauseForm({
  clause,
  onSave,
  onCancel,
  onDelete,
}: {
  clause?: Clause
  onSave: (c: Pick<Clause, 'title' | 'text'>) => void
  onCancel: () => void
  /** absent: a new clause, or the last one */
  onDelete?: () => void
}) {
  const qt = useQT()
  const [title, setTitle] = useState(clause?.title ?? '')
  const [text, setText] = useState(clause?.text ?? '')
  const ok = clauseOk({ title, text })
  const submit = (e: FormEvent) => {
    e.preventDefault()
    if (ok) onSave({ title, text })
  }
  return (
    <form className="qe-line editing" onSubmit={submit}>
      <label className="qe-field">
        {qt.ctClauseTitle}
        <input value={title} required maxLength={LIMITS.title} onChange={(e) => setTitle(e.target.value)} autoFocus />
      </label>
      <label className="qe-field">
        {qt.ctClauseText}
        <textarea value={text} required maxLength={LIMITS.text} rows={8} onChange={(e) => setText(e.target.value)} />
      </label>
      {!ok && (title !== '' || text !== '') && <p className="qe-error">{qt.ctBadClause}</p>}
      <FormButtons ok={ok} onCancel={onCancel} onDelete={onDelete} />
    </form>
  )
}

export const clauseId = (c: Clause): string => c.id

export default function ClauseList({
  clauses,
  open,
  onOpen,
  canEdit,
  onChange,
}: {
  clauses: Clause[]
  open: string | null
  onOpen: (id: string | null) => void
  canEdit: boolean
  onChange: (next: Clause[]) => void
}) {
  const qt = useQT()
  return (
    <EditList
      items={clauses}
      idOf={clauseId}
      open={open}
      onOpen={onOpen}
      canEdit={canEdit}
      max={LIMITS.clauses}
      addLabel={qt.ctAddClause}
      onChange={onChange}
      rowClass="qe-line ce-clause"
      rowId={(c) => `ce-${c.id}`}
      row={(c, i) => (
        <>
          <h3 className="ce-clause-h">
            <span className="ce-n">
              <Num>{i + 1}</Num>
            </span>
            {c.title}
          </h3>
          <p className="ce-clause-p">{c.text}</p>
        </>
      )}
      form={({ item, index, done, cancel }) => (
        <ClauseForm
          clause={item}
          onCancel={cancel}
          onSave={(d) => done(item ? editClause(clauses, item.id, d) : addClause(clauses, d))}
          onDelete={
            item && clauses.length > 1
              ? () => {
                  if (confirm(qt.confirmDeleteClause(index + 1))) done(removeClause(clauses, item.id))
                }
              : undefined
          }
        />
      )}
    />
  )
}
