// The page's one way out: the quote-link Edge Function of this tier's Supabase project
// (supabase/functions/quote-link). The build writes that one origin into the page's
// Content-Security-Policy (vite.quote.config.ts), so the browser refuses any other address.
// No cookie, no referrer, no cache, no redirect; the token travels in the body, never in a URL,
// and is never written into an error.
import type { Loaded } from './load'
import { readLink } from './read'

const ENDPOINT = `${import.meta.env.VITE_SUPABASE_URL ?? ''}/functions/v1/quote-link`

const call = (body: Record<string, unknown>, signal?: AbortSignal): Promise<Response> =>
  fetch(ENDPOINT, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
    credentials: 'omit',
    cache: 'no-store',
    referrerPolicy: 'no-referrer',
    redirect: 'error',
    signal,
  })

/** open: the published version · closed: the link opens nothing (unknown, off, replaced, over) ·
 *  failed: no answer that could be read (offline, too many asks, a fault) — worth trying again */
type LinkAnswer = { kind: 'open'; loaded: Loaded } | { kind: 'closed' } | { kind: 'failed' }

/** how long the page waits for an answer before it offers to try again (a stalled connection
 *  — a captive portal, a handover between networks — would otherwise never end) */
const WAIT_MS = 15_000

export async function fetchLink(token: string, signal: AbortSignal): Promise<LinkAnswer> {
  // the caller's signal or the wait running out, whichever comes first (AbortSignal.any is too
  // new for the phones a customer may have)
  const stop = new AbortController()
  const quit = () => stop.abort()
  const timer = setTimeout(quit, WAIT_MS)
  signal.addEventListener('abort', quit)
  try {
    const res = await call({ action: 'view', token }, stop.signal)
    if (res.status === 404) return { kind: 'closed' }
    if (!res.ok) return { kind: 'failed' }
    const loaded = readLink(await res.json())
    return loaded ? { kind: 'open', loaded } : { kind: 'failed' }
  } catch {
    return { kind: 'failed' }
  } finally {
    clearTimeout(timer)
    signal.removeEventListener('abort', quit)
  }
}

/** Tells Lev Yam the customer's page shows this version. Nothing waits on it, and a failure is silent. */
export function reportSeen(token: string, version: number): void {
  call({ action: 'seen', token, version }).catch(() => undefined)
}
