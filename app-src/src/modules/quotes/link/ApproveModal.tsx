// The approval sheet: the amounts being approved, the version, and the typed name it needs.
// A native modal <dialog>: while it is open the page behind is inert (no Tab, no click, no
// screen-reader reach), Esc or a tap on the backdrop closes it, and focus goes back to the
// button that opened it. The page behind does not scroll while it is open.
import { useLayoutEffect, useRef, type FormEvent } from 'react'
import { PayRow, PayRows } from './ActionCard'
import { useT } from './i18n'
import { useLink } from './store'
import { useVatWord } from './view'
import { useWrite, WriteNote } from './WriteNote'

export function ApproveModal() {
  const { t } = useT()
  const vatWord = useVatWord()
  const { s, q, tot, act } = useLink()
  const dialogRef = useRef<HTMLDialogElement>(null)
  const nameRef = useRef<HTMLInputElement>(null)
  // where the press began: a drag that starts in the card (selecting the name) and ends on the backdrop is not a tap on it
  const pressedBackdrop = useRef(false)
  const close = act.closeApprove
  // the sheet closes when the approval lands (the state says so), and stays with its reason when not
  const { sending, result, run, clear } = useWrite()

  // a layout effect, so the dialog is closed (and focus handed back) before React removes it
  useLayoutEffect(() => {
    const dialog = dialogRef.current
    if (!dialog) return
    const opener = document.activeElement
    dialog.showModal()
    nameRef.current?.focus()
    document.body.classList.add('locked')
    return () => {
      document.body.classList.remove('locked')
      dialog.close()
      if (opener instanceof HTMLElement && opener.isConnected) opener.focus()
    }
  }, [])

  const submit = (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault()
    const input = nameRef.current
    const name = (input?.value ?? '').trim()
    if (name) {
      void run(() => act.approve(name))
      return
    }
    // spaces only: `required` lets it through, so say it on the field
    input?.setCustomValidity(t('needName'))
    input?.reportValidity()
  }

  return (
    <dialog
      ref={dialogRef}
      className="modal"
      aria-labelledby="apTitle"
      // Esc: the page's state closes the sheet, the browser does not get to close it on its own
      onCancel={(e) => {
        e.preventDefault()
        close()
      }}
      onPointerDown={(e) => {
        pressedBackdrop.current = e.target === e.currentTarget
      }}
      onClick={(e) => {
        if (e.target === e.currentTarget && pressedBackdrop.current) close()
        pressedBackdrop.current = false
      }}
    >
      <form className="modal-card" onSubmit={submit}>
        <h2 id="apTitle">{t('approveCta')}</h2>
        <div className="ap-sum">
          <PayRow label={`${t('total')} · ${vatWord}`} n={tot.total} />
          <PayRows />
        </div>
        <p className="small soft">{t('approveHelp', { v: q.version })}</p>
        <div className="field">
          <label htmlFor="apName">{t('fullName')}</label>
          <input
            id="apName"
            ref={nameRef}
            required maxLength={80} defaultValue={s.custName} autoComplete="name" onInput={(e) => {
              e.currentTarget.setCustomValidity('')
              clear()
            }}
          />
        </div>
        <WriteNote result={result} />
        <button className="btn cta wide" type="submit" disabled={sending}>{t('approveGo')}</button>
        <button className="btn ghost wide" type="button" onClick={close}>{t('approveBack')}</button>
        <p className="small soft">{t(s.agreement.us ? 'approveNext' : 'approveNextWait')}</p>
      </form>
    </dialog>
  )
}
