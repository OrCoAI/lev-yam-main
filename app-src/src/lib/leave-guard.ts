// One question before a change that was not saved is lost: on every way out of a screen — the
// platform's own links, the browser's Back button, signing out, closing or reloading the page.
// A screen says what it holds with useLeaveGuard; the shell asks through mayLeave before it signs out.
import { useEffect } from 'react'
import { useBlocker } from 'react-router-dom'
import { useI18n } from './i18n'

type Risk = 'none' | 'sending' | 'unsaved'

let risk: Risk = 'none'

/** The question. A browser told to show no more dialogs answers no at once, without asking: leaving
 *  then goes ahead, or the links and the sign-out button would be dead, with nothing to say why. */
function agrees(text: string): boolean {
  const asked = performance.now()
  return window.confirm(text) || performance.now() - asked < 30
}

/** One call per screen: the router holds back a navigation for one guard only, so a screen with two
 *  things to lose passes them together.
 *  `unsaved`: the screen holds a change that is not stored — any way out asks first.
 *  `sending`: a write is on its way — it outlives another screen, not the page or the session. */
export function useLeaveGuard(unsaved: boolean, sending = false): void {
  const { t } = useI18n()
  const text = t('layout.leaveUnsaved')
  const now: Risk = unsaved ? 'unsaved' : sending ? 'sending' : 'none'

  useEffect(() => {
    if (now === 'none') return
    risk = now
    const warn = (e: BeforeUnloadEvent) => e.preventDefault()
    window.addEventListener('beforeunload', warn)
    return () => {
      risk = 'none'
      window.removeEventListener('beforeunload', warn)
    }
  }, [now])

  // read at the moment of leaving; a new filter or tab in the same place is not leaving
  const blocker = useBlocker(
    ({ currentLocation, nextLocation }) => risk === 'unsaved' && currentLocation.pathname !== nextLocation.pathname,
  )
  useEffect(() => {
    if (blocker.state !== 'blocked') return
    if (agrees(text)) blocker.proceed()
    else blocker.reset()
  }, [blocker, text])
}

/** Asks if something would be lost with the session. Yes is the answer for the navigation that follows too. */
export function mayLeave(text: string): boolean {
  if (risk !== 'none' && !agrees(text)) return false
  risk = 'none'
  return true
}
