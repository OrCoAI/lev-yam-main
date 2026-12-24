/** Where a jump between the quote screen's tabs lands: on the conversation a thread's anchor, the
 *  requests, or whatever waits for an answer (null); on the edit tab a line's id. A new object each
 *  time, so the same place can be asked for again. */
export interface Focus {
  to: string | null
}

/** Bring a card into view and mark it for a moment, so a jump from another screen shows what it was to. */
export function reveal(id: string): void {
  const el = document.getElementById(id)
  if (!el) return
  el.scrollIntoView({ block: 'center' })
  el.animate([{ boxShadow: '0 0 0 3px var(--orange)' }, { boxShadow: '0 0 0 3px transparent' }], { duration: 2400, easing: 'ease-in' })
}
