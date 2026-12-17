// Signing on the link: full name, ID or company number, a drawn signature and the "I read it"
// tick. A live line under the button says what is still missing. Nothing is sent anywhere.
import type { FormEvent } from 'react'
import { useT } from './i18n'
import { SectionTitle } from './icons'
import { SignaturePad } from './SignaturePad'
import { useLink } from './store'

export function SignForm() {
  const { t } = useT()
  const { s, act } = useLink()
  const { sg, sigData, sigStrokes } = s

  const missing: string[] = []
  if (!sg.name.trim()) missing.push(t('fullName'))
  if (!sg.id.trim()) missing.push(t('idNum'))
  if (!sigData || sigStrokes.length === 0) missing.push(t('sigLab'))
  if (!sg.read) missing.push(t('readWord'))
  const ready = missing.length === 0

  const submit = (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault()
    if (ready) act.sign()
  }

  return (
    <section className="sheet" id="signCard">
      <div className="sheet-h">
        <SectionTitle k="sign" />
      </div>
      <form className="stack" onSubmit={submit}>
        <div className="fields">
          <div className="field">
            <label htmlFor="sgName">{t('fullName')}</label>
            <input id="sgName" autoComplete="name" maxLength={80} required value={sg.name} onChange={(e) => act.setSignDraft({ name: e.target.value })} />
          </div>
          <div className="field">
            <label htmlFor="sgId">{t('idNum')}</label>
            <input id="sgId" inputMode="numeric" autoComplete="off" maxLength={20} required value={sg.id} onChange={(e) => act.setSignDraft({ id: e.target.value })} />
          </div>
        </div>
        <SignaturePad strokes={sigStrokes} onChange={act.setSignature} label={t('sigLab')} hint={t('drawHere')} clearLabel={t('clear')} />
        <label className="check" htmlFor="sgRead">
          <input type="checkbox" id="sgRead" required checked={sg.read} onChange={(e) => act.setSignDraft({ read: e.target.checked })} />
          <span>{t('read')}</span>
        </label>
        <button className="btn sign wide" type="submit" disabled={!ready}>{t('signGo')}</button>
        <p className={ready ? 'small sign-hint ready' : 'small sign-hint'} aria-live="polite">
          {ready ? t('ready') : `${t('missing')} ${missing.join(' · ')}`}
        </p>
        <p className="small soft">{t('privacy')}</p>
      </form>
    </section>
  )
}
