// The event details: six cells. On an open quote a tap opens a change request — it is shown
// beside the current value and changes nothing until Lev Yam accept it.
import { useLayoutEffect, useRef, useState, type FormEvent, type ReactNode } from 'react'
import { Num } from './format'
import { useT } from './i18n'
import { PenIcon, SectionTitle } from './icons'
import { FACT_INPUT, factDisp, factRaw, hoursInOrder, useLink } from './store'
import { useWrite, WriteNote } from './WriteNote'
import type { FactKey, Quote } from './types'

export const FACT_KEYS = Object.keys(FACT_INPUT) as FactKey[]

/** A detail's value on the page: dates, hours and counts sit in an LTR-isolated span. */
function factNode(k: FactKey, a: string, b: string): ReactNode {
  const text = factDisp(k, a, b)
  return FACT_INPUT[k] === 'text' ? text : <Num>{text}</Num>
}

export const factVal = (q: Quote, k: FactKey): ReactNode => factNode(k, factRaw(q, k), q.hoursTo)

function FactForm({ k }: { k: FactKey }) {
  const { t } = useT()
  const { s, q, act } = useLink()
  const formRef = useRef<HTMLFormElement>(null)
  const firstRef = useRef<HTMLInputElement>(null)
  const [badHours, setBadHours] = useState(false)
  // a write, one at a time; the form closes when it lands (the state says so), and stays with its reason when not
  const { sending, result, run, clear } = useWrite()
  const type = FACT_INPUT[k]
  const r = s.requests[k]
  const va = r ? r.a : factRaw(q, k)
  const vb = r ? r.b : q.hoursTo

  // Focus inside the tap's own task (a layout effect), or a phone will not raise its keyboard. Once
  // the keyboard is up the visible part of the page is shorter: bring the form into it then.
  useLayoutEffect(() => {
    const form = formRef.current
    firstRef.current?.focus({ preventScroll: true })
    // a phone centres it (the keyboard will take the lower half); a desktop only moves it as far as it must
    const phone = window.matchMedia('(max-width: 1023px)').matches
    form?.scrollIntoView({ block: phone ? 'center' : 'nearest' })
    const vv = window.visualViewport
    if (!vv || !form || !phone) return
    const settle = () => form.scrollIntoView({ block: 'center', behavior: 'smooth' })
    vv.addEventListener('resize', settle, { once: true })
    const stop = setTimeout(() => vv.removeEventListener('resize', settle), 1500)
    return () => {
      clearTimeout(stop)
      vv.removeEventListener('resize', settle)
    }
  }, [])

  const submit = (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault()
    const data = new FormData(e.currentTarget)
    const a = String(data.get('a') ?? '')
    const b = String(data.get('b') ?? '')
    if (k === 'hours' && !hoursInOrder(a, b)) {
      setBadHours(true)
      return
    }
    if (!a.trim()) {
      // spaces only: `required` lets it through, so say it on the field
      firstRef.current?.setCustomValidity(t('needValue'))
      firstRef.current?.reportValidity()
      return
    }
    void run(() => act.submitFact(k, a, b))
  }

  return (
    <form
      className="fact-form"
      ref={formRef}
      onSubmit={submit}
      // any edit takes back what the last try complained about
      onInput={() => {
        setBadHours(false)
        clear()
        firstRef.current?.setCustomValidity('')
      }}
    >
      <label htmlFor="fe-a">
        {t('reqTitle')}: {t(k)}{' '}
        <span className="soft">
          · {t('reqNow')} {factVal(q, k)}
        </span>
      </label>
      {type === 'time' ? (
        <span className="fact-two">
          <input id="fe-a" name="a" ref={firstRef} type="time" defaultValue={va} aria-label={t('from')} required />
          <input id="fe-b" name="b" type="time" defaultValue={vb} aria-label={t('to')} required />
        </span>
      ) : type === 'number' ? (
        <input id="fe-a" name="a" ref={firstRef} type="number" defaultValue={va} min={1} max={999} inputMode="numeric" required />
      ) : (
        <input id="fe-a" name="a" ref={firstRef} type={type} defaultValue={va} maxLength={80} required />
      )}
      {badHours && <span className="small sign-hint" role="alert">{t('hoursOrder')}</span>}
      <WriteNote result={result} />
      <span className="row">
        <button className="btn blue sm" type="submit" disabled={sending}>{sending ? t('sending') : t('reqSend')}</button>
        <button className="btn ghost sm" type="button" onClick={act.cancelFact}>{t('cancelBtn')}</button>
        {r && (
          <button className="link-btn" type="button" disabled={sending} onClick={() => void run(() => act.withdrawFact(k))}>
            <span>{t('reqWithdraw')}</span>
          </button>
        )}
      </span>
    </form>
  )
}

export function Facts() {
  const { t } = useT()
  const { s, q, demoAct, isDemo, canEdit, act } = useLink()
  const pending = Object.keys(s.requests).length

  return (
    <section className="sheet">
      <div className="sheet-h">
        <SectionTitle k="details" />
        {canEdit && <span className="hint">{t('tapEdit')}</span>}
      </div>
      <div className="facts">
        {FACT_KEYS.map((k) => {
          const r = s.requests[k]
          const body = (
            <>
              <span className="fact-l">{t(k)}</span>
              <span className="fact-v">{factVal(q, k)}</span>
              {r && (
                <span className="fact-req">
                  {t('reqTag')} {FACT_INPUT[k] === 'text' ? <bdi>{r.a}</bdi> : factNode(k, r.a, r.b)} · {t('reqWait')}
                </span>
              )}
            </>
          )
          return canEdit ? (
            <button key={k} className="fact" type="button" aria-expanded={s.editing === k} onClick={() => act.toggleFact(k)}>
              {body}
              <PenIcon />
            </button>
          ) : (
            <div key={k} className="fact">{body}</div>
          )
        })}
      </div>
      {canEdit && s.editing && <FactForm key={s.editing} k={s.editing} />}
      {canEdit && pending > 0 && (
        <div className="fact-note">
          <span>{t('reqNote')}</span>
          {/* the demo has no Lev Yam on the other side, so it offers to play their part */}
          {demoAct && <button className="demo-btn" type="button" onClick={demoAct.acceptRequests}>{t('reqDemo')}</button>}
        </div>
      )}
      {canEdit && pending === 0 && s.changed && (
        <div className="fact-note">
          {/* the demo applies the change at once; a real link shows it in the next published version */}
          <span>{t(isDemo ? 'reqDone' : 'reqAccepted')}</span>
        </div>
      )}
    </section>
  )
}
