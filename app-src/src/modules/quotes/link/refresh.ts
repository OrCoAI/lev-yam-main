// The page reads its link again by itself (QuoteLinkApp): what of the page stays, and when an answer
// waits for the customer instead of being put over what they are doing.
import { isSignedView } from './view'
import type { LinkState } from './types'

/** An answer marks "new" from the customer's last visit, which this page's own load was: a message
 *  already on the page stays as it was, read or not yet. */
export const keepNew = (was: LinkState['threads'], now: LinkState['threads']): LinkState['threads'] => {
  const seen = new Map(Object.values(was).flatMap((list) => list.map((m) => [m.seq, m.isNew] as const)))
  // without a prototype, like the answer's own (read.ts)
  return Object.assign(Object.create(null) as LinkState['threads'], Object.fromEntries(Object.entries(now).map(([id, list]) => [id, list.map((m) => ({ ...m, isNew: seen.get(m.seq) ?? m.isNew }))])))
}

/** Both show the same document: the same version, on the same step, with the same contract. */
export const sameDoc = (a: LinkState, b: LinkState): boolean =>
  a.view === b.view && a.quote.version === b.quote.version && a.quote.contractHash === b.quote.contractHash

/** What the answer puts on a page that is already open. The name given, the open form and the open
 *  thread stay, so what was typed is still there to send. Of the same document everything stays as
 *  the customer left it — folds, a signature half drawn. Of another, the signer's name and ID stay
 *  unless it is signed by now; what is signed is read and signed anew. */
export function carry(prev: LinkState, now: LinkState): LinkState {
  const next = { ...now, custName: prev.custName, editing: prev.editing, open: prev.open, threads: keepNew(prev.threads, now.threads) }
  if (sameDoc(prev, now))
    return { ...next, sub: prev.sub, shown: prev.shown, unfolded: prev.unfolded, approving: prev.approving, sg: prev.sg, sigStrokes: prev.sigStrokes }
  return { ...next, sg: isSignedView(now.view) ? now.sg : { ...prev.sg, read: false } }
}

/** The customer is in the middle of something another document would take away: a detail's form, the
 *  approval, a signature — `typed`: text in a message not sent yet. Each counts only where its form is
 *  on the page: an ID carried over to a newer quote is kept for later, and holds nothing back. */
export const inTheMiddle = (s: LinkState, typed: boolean): boolean =>
  typed || (s.view === 'quote' && (s.editing !== null || s.approving)) || (s.view === 'contract' && (s.sg.id.trim() !== '' || s.sigStrokes.length > 0))
