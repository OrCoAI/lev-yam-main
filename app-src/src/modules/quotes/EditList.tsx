// A list shown and — where it may be changed — edited in place: an item opens into a form, moves
// up or down, and a new one is added at the end, up to a limit. The clauses of a contract or of
// the template (ClauseList), and the template's lines (FactList). What a change means (a save, a
// draft) is the caller's: this only hands on the list.
import { Fragment } from 'react'
import type { ReactNode } from 'react'
import { swapAdjacent } from './format'
import { useQT } from './i18n'
import { PenIcon } from './link/icons'

/** the open form's id while a new item is being added: no item id has a '+' */
const NEW = '+new'

/** The form that is open, of those the page asked for: an item that is gone (built again, taken
 *  back by a failed save) has no form, and the list is not left waiting for one. */
export function liveOpen<T>(open: string | null, items: readonly T[], idOf: (item: T) => string): string | null {
  return open === NEW || (open !== null && items.some((it) => idOf(it) === open)) ? open : null
}

export interface ItemForm<T> {
  /** absent: a new item */
  item?: T
  index: number
  /** the list with this item's change in it: handed on, and the form closes */
  done: (next: T[]) => void
  cancel: () => void
}

export default function EditList<T>({
  items,
  idOf,
  open: asked,
  onOpen: setOpen,
  canEdit,
  max,
  addLabel,
  onChange,
  rowClass = 'qe-line',
  rowId,
  row,
  form,
}: {
  items: T[]
  idOf: (item: T) => string
  /** the item open in a form (the page holds it, so it can wait while one is open), or null */
  open: string | null
  onOpen: (id: string | null) => void
  canEdit: boolean
  max: number
  addLabel: string
  onChange: (next: T[]) => void
  rowClass?: string
  /** the row's own id on the page, for a jump to it */
  rowId?: (item: T) => string
  row: (item: T, index: number) => ReactNode
  form: (f: ItemForm<T>) => ReactNode
}) {
  const qt = useQT()
  const open = liveOpen(asked, items, idOf)
  const done = (next: T[]) => {
    onChange(next)
    setOpen(null)
  }
  const cancel = () => setOpen(null)
  // while a form is open the rest of the list stands still: a move, another form or "+ add" would close it and drop what was typed
  const still = open === null
  return (
    <div className="ce-clauses">
      {items.map((item, i) =>
        canEdit && open === idOf(item) ? (
          <Fragment key={idOf(item)}>{form({ item, index: i, done, cancel })}</Fragment>
        ) : (
          <div key={idOf(item)} id={rowId?.(item)} className={rowClass}>
            {row(item, i)}
            {canEdit && still && (
              <div className="qe-line-foot">
                <span className="qe-row">
                  <button type="button" className="qe-cbtn" aria-label={qt.moveUp} disabled={i === 0} onClick={() => done(swapAdjacent(items, i, i - 1))}>
                    ↑
                  </button>
                  <button
                    type="button"
                    className="qe-cbtn"
                    aria-label={qt.moveDown}
                    disabled={i === items.length - 1}
                    onClick={() => done(swapAdjacent(items, i, i + 1))}
                  >
                    ↓
                  </button>
                </span>
                <button type="button" className="qe-cbtn" onClick={() => setOpen(idOf(item))}>
                  <PenIcon />
                  <span>{qt.edit}</span>
                </button>
              </div>
            )}
          </div>
        ),
      )}
      {canEdit &&
        (open === NEW
          ? form({ index: items.length, done, cancel })
          : still && items.length < max && (
              <div className="qe-vert-foot">
                <button type="button" className="btn-ghost qe-sm" onClick={() => setOpen(NEW)}>
                  + {addLabel}
                </button>
              </div>
            ))}
    </div>
  )
}

/** A form's buttons: save (while what is typed would be stored), cancel, and delete where allowed. */
export function FormButtons({ ok, label, busy = false, onCancel, onDelete }: { ok: boolean; label?: string; busy?: boolean; onCancel: () => void; onDelete?: () => void }) {
  const qt = useQT()
  return (
    <div className="qe-row">
      <button type="submit" className="btn-primary qe-sm" disabled={!ok || busy}>
        {label ?? qt.save}
      </button>
      <button type="button" className="btn-ghost qe-sm" disabled={busy} onClick={onCancel}>
        {qt.cancel}
      </button>
      {onDelete && (
        <button type="button" className="btn-ghost qe-sm qe-danger" onClick={onDelete}>
          {qt.remove}
        </button>
      )}
    </div>
  )
}
