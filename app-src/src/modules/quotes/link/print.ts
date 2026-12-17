// Printing the link page to a PDF without the link's key in it.
//
// On a real link the URL fragment is the link's key, and browsers write the page URL into the PDF's
// margin, so a forwarded PDF would forward the quote. The print styles blank the margin boxes, but
// only Chromium honours that; so for the length of any print — the page's PDF buttons, Ctrl/Cmd+P or
// the browser's menu — the fragment leaves the address and comes back afterwards.

import { translate } from './i18n'
import type { Lang } from './types'

/** What a print puts in the PDF: the whole contract, only the agreed quote, or the open quote as it stands (offer). */
export type PrintWhat = 'contract' | 'quote' | 'offer'

/** The restore of the print in progress, if any: a new print ends the previous one before starting. */
let pendingRestore: (() => void) | null = null

/** What a finished print leaves until the customer's next tap or key: the print mode, a listener for a late beforeprint. */
const leftovers = new Set<() => void>()

function clearLeftovers() {
  for (const f of leftovers) f()
  leftovers.clear()
  window.removeEventListener('pointerdown', clearLeftovers, true)
  window.removeEventListener('keydown', clearLeftovers, true)
}

function leave(f: () => void) {
  if (!leftovers.size) {
    window.addEventListener('pointerdown', clearLeftovers, true)
    window.addEventListener('keydown', clearLeftovers, true)
  }
  leftovers.add(f)
}

/** The status line of the button that printed last, so a new print clears its message. */
let lastNoPrint: ((v: boolean) => void) | null = null

/** Any print the page did not start itself (Ctrl/Cmd+P, the browser's menu) still takes the key out of the address. */
export function guardPrints(): () => void {
  const onAny = () => {
    if (!pendingRestore) hold().begin()
  }
  window.addEventListener('beforeprint', onAny)
  return () => window.removeEventListener('beforeprint', onAny)
}

/**
 * Print this view so the customer can save it as a PDF. The print mode is set on <html> as
 * `data-print`, and link.css decides from it what the PDF holds.
 * - The file name a browser offers comes from the page title, so for the print the title names the
 *   contract (its number only, never the customer) and then returns to the generic one, in the
 *   page's language at that moment (the customer may switch language while the sheet is open).
 * - Phones print asynchronously, some browsers never send afterprint, iOS can send it while the sheet
 *   is still open, and some in-app browsers never print at all. Once beforeprint came, the title and
 *   address are put back on afterprint, on the print media query turning off, or on the first sign the
 *   page is in front again (a tap, a key, focus, the tab becoming visible). The print mode stays until the
 *   next tap or key (it only acts inside @media print), so a sheet that lays the pages out again after
 *   an early afterprint still prints the same thing, and Ctrl/Cmd+P afterwards prints the whole contract.
 * - If no beforeprint came within a second while the page is still in front, the print did not happen:
 *   the caller is told. A beforeprint that still comes later puts the print state back and clears the message.
 */
export function printPdf(what: PrintWhat, fileTitle: string, setNoPrint: (v: boolean) => void) {
  pendingRestore?.() // first, so what it leaves behind is cleared next and never reaches this print
  clearLeftovers()
  lastNoPrint?.(false) // the other button's "no print" message, if it shows one
  lastNoPrint = setNoPrint
  let held: Held
  try {
    held = hold(what, fileTitle)
    window.print()
  } catch {
    pendingRestore?.()
    setNoPrint(true)
    return
  }
  if (pendingRestore !== held.restore) return // a blocking print already finished and put everything back
  held.timer = window.setTimeout(() => {
    if (held.printing) return
    // a sheet may be open without having said so: wait for the page to come back instead
    if (document.visibilityState === 'hidden' || !document.hasFocus() || window.matchMedia('print').matches) return held.begin()
    held.restore()
    setNoPrint(true)
    const late = () => {
      clearLeftovers()
      hold(what, fileTitle).begin()
      setNoPrint(false)
    }
    window.addEventListener('beforeprint', late)
    leave(() => window.removeEventListener('beforeprint', late))
  }, 1000)
}

type Held = { printing: boolean; timer: number; begin: () => void; restore: () => void }

/** Put the page in its print state (the PDF buttons also set the mode and the file name) and arm what takes it out again. */
function hold(what?: PrintWhat, fileTitle?: string): Held {
  pendingRestore?.()
  const back = location.pathname + location.search + location.hash
  const printMq = window.matchMedia('print')
  const onMq = (e: MediaQueryListEvent) => {
    if (!e.matches) restore()
  }
  const onVisible = () => {
    if (document.visibilityState === 'visible') restore()
  }
  const begin = () => {
    if (held.printing) return
    held.printing = true
    printMq.addEventListener('change', onMq)
    window.addEventListener('pointerdown', restore, true)
    window.addEventListener('keydown', restore, true)
    window.addEventListener('focus', restore)
    document.addEventListener('visibilitychange', onVisible)
  }
  const restore = () => {
    if (pendingRestore !== restore) return
    pendingRestore = null
    window.removeEventListener('beforeprint', begin)
    window.removeEventListener('afterprint', restore)
    printMq.removeEventListener('change', onMq)
    window.removeEventListener('pointerdown', restore, true)
    window.removeEventListener('keydown', restore, true)
    window.removeEventListener('focus', restore)
    document.removeEventListener('visibilitychange', onVisible)
    window.clearTimeout(held.timer)
    const lang: Lang = document.documentElement.lang === 'ar' ? 'ar' : 'he'
    document.title = translate(lang, 'docTitle')
    if (!location.hash) history.replaceState(history.state, '', back)
    if (what) leave(() => delete document.documentElement.dataset.print)
  }
  const held: Held = { printing: false, timer: 0, begin, restore }
  pendingRestore = restore
  window.addEventListener('beforeprint', begin)
  window.addEventListener('afterprint', restore)
  if (what && fileTitle) {
    document.title = fileTitle
    document.documentElement.dataset.print = what
  }
  history.replaceState(history.state, '', location.pathname + location.search)
  return held
}
