// Signing on the link: full name, ID or company number, a drawn signature and the "I read it"
// tick under the customer's declaration. A live line under the button says what is still missing.
// On a real link the signature goes to the quote-link function with the hash of the contract's terms
// on screen; the page turns signed only when its answer says so, and says why when it refuses.
import type { FormEvent } from 'react'
import { useT } from './i18n'
import { SectionTitle } from './icons'
import { SignaturePad } from './SignaturePad'
import { inkEnough, useLink } from './store'
import { useWrite, WriteNote } from './WriteNote'

/** The customer's declaration, as the contract writes it: part of what is signed, shown over the signatures. */
export function Declaration() {
  const { t } = useT()
  const { s, q } = useLink()
  // the customer's word, so not on a contract they did not sign
  if (!q.declaration || s.signed?.method === 'owner') return null
  return (
    <div className="decl">
      <div className="small soft">{t('declTitle')}</div>
      <p dir="auto">{q.declaration}</p>
    </div>
  )
}

export function SignForm() {
  const { t } = useT()
  const { s, act } = useLink()
  const { sg, sigStrokes } = s
  const { sending, result, run, clear } = useWrite()
  // a change after a refusal: the reason goes, and the line says again what is missing
  const draft = (d: Parameters<typeof act.setSignDraft>[0]) => {
    clear()
    act.setSignDraft(d)
  }

  const missing: string[] = []
  if (!sg.name.trim()) missing.push(t('fullName'))
  if (!sg.id.trim()) missing.push(t('idNum'))
  if (!inkEnough(sigStrokes)) missing.push(t('sigLab'))
  if (!sg.read) missing.push(t('readWord'))
  const ready = missing.length === 0

  const submit = (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault()
    if (ready) void run(act.sign)
  }

  return (
    <section className="sheet" id="signCard">
      <div className="sheet-h">
        <SectionTitle k="sign" />
      </div>
      <form className="stack" onSubmit={submit}>
        <fieldset className="stack plain" disabled={sending}>
          <div className="fields">
            <div className="field">
              <label htmlFor="sgName">{t('fullName')}</label>
              <input id="sgName" autoComplete="name" maxLength={80} required value={sg.name} onChange={(e) => draft({ name: e.target.value })} />
            </div>
            <div className="field">
              <label htmlFor="sgId">{t('idNum')}</label>
              <input id="sgId" inputMode="numeric" autoComplete="off" maxLength={20} required value={sg.id} onChange={(e) => draft({ id: e.target.value })} />
            </div>
          </div>
          <SignaturePad
            strokes={sigStrokes}
            onChange={(st) => {
              clear()
              act.setSignature(st)
            }}
            label={t('sigLab')}
            hint={t('drawHere')}
            clearLabel={t('clear')}
          />
          <Declaration />
          <label className="check" htmlFor="sgRead">
            <input type="checkbox" id="sgRead" required checked={sg.read} onChange={(e) => draft({ read: e.target.checked })} />
            <span>{t('read')}</span>
          </label>
          <button className="btn sign wide" type="submit" disabled={!ready || sending}>
            {sending ? t('signing') : t('signGo')}
          </button>
        </fieldset>
        {result !== null ? (
          <WriteNote result={result} />
        ) : (
          <p className={ready ? 'small sign-hint ready' : 'small sign-hint'} aria-live="polite">
            {ready ? t('ready') : `${t('missing')} ${missing.join(' · ')}`}
          </p>
        )}
        <p className="small soft">{t('privacy')}</p>
      </form>
    </section>
  )
}
