// The page's one way out: the quote-link Edge Function of this tier's Supabase project
// (supabase/functions/quote-link). The build writes that one origin into the page's
// Content-Security-Policy (vite.quote.config.ts), so the browser refuses any other address.
// No cookie, no referrer, no cache, no redirect; the token travels in the body, never in a URL,
// and is never written into an error.
import type { Loaded } from './load'
import { readLink, readMore, type More } from './read'
import type { Stroke } from './types'

const ENDPOINT = `${import.meta.env.VITE_SUPABASE_URL ?? ''}/functions/v1/quote-link`

/** how long the page waits for an answer before it offers to try again (a stalled connection
 *  — a captive portal, a handover between networks — would otherwise never end) */
const WAIT_MS = 15_000

/** One ask and its answer read whole: given up after WAIT_MS or when the caller's signal aborts
 *  (AbortSignal.any is too new for the phones a customer may have). `body` is null when the
 *  answer is not JSON. Throws when no answer came. */
async function call(ask: Record<string, unknown>, signal?: AbortSignal): Promise<{ status: number; ok: boolean; body: Record<string, unknown> | null }> {
  const stop = new AbortController()
  const quit = () => stop.abort()
  const timer = setTimeout(quit, WAIT_MS)
  signal?.addEventListener('abort', quit)
  try {
    const res = await fetch(ENDPOINT, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(ask),
      credentials: 'omit',
      cache: 'no-store',
      referrerPolicy: 'no-referrer',
      redirect: 'error',
      signal: stop.signal,
    })
    const body: unknown = await res.json().catch(() => null)
    return { status: res.status, ok: res.ok, body: body && typeof body === 'object' ? (body as Record<string, unknown>) : null }
  } finally {
    clearTimeout(timer)
    signal?.removeEventListener('abort', quit)
  }
}

/** open: the published version · closed: the link opens nothing (unknown, off, replaced, over) ·
 *  failed: no answer that could be read (offline, too many asks, a fault) — worth trying again */
type LinkAnswer = { kind: 'open'; loaded: Loaded; /** the answer as it came, to tell one that says nothing new */ raw: string } | { kind: 'closed' } | { kind: 'failed' }

export async function fetchLink(token: string, signal?: AbortSignal): Promise<LinkAnswer> {
  try {
    const res = await call({ action: 'view', token }, signal)
    if (res.status === 404) return { kind: 'closed' }
    if (!res.ok) return { kind: 'failed' }
    const loaded = readLink(res.body)
    return loaded ? { kind: 'open', loaded, raw: JSON.stringify(res.body) } : { kind: 'failed' }
  } catch {
    return { kind: 'failed' }
  }
}

/** Tells Lev Yam the customer's page shows this version. Nothing waits on it, and a failure is silent. */
export function reportSeen(token: string, version: number): void {
  call({ action: 'seen', token, version }).catch(() => undefined)
}

/** What a write answers: the conversation as it now stands (and, for an approval, the agreement
 *  and the contract), or why it did not land —
 *  stale: a newer version exists (the page loads it) · closed: the quote takes no more of it ·
 *  invalid: what was sent cannot be stored, with the database's bilingual reason ·
 *  busy: too many asks or writes this minute ·
 *  failed: no answer that could be read (offline, too many asks, a fault) — worth trying again */
export type WriteAnswer =
  | { kind: 'ok'; more: More }
  | { kind: 'stale' }
  | { kind: 'closed' }
  | { kind: 'invalid'; why: string }
  | { kind: 'busy' }
  | { kind: 'failed' }

export type LinkWrite =
  | { action: 'comment'; version: number; anchor: string; text: string; name: string }
  | { action: 'request'; version: number; field: string; a: string | null; b: string }
  | { action: 'approve'; version: number; name: string }
  | { action: 'sign'; version: number; hash: string; name: string; id: string; strokes: Stroke[] }

// the page's writes begun and ended so far
let writes = 0
export const writeMark = (): number => writes

/** A message, a change request, the approval or the signature. The page shows what the answer says, never what it sent. */
export async function sendWrite(token: string, body: LinkWrite): Promise<WriteAnswer> {
  writes++
  try {
    return await postWrite(token, body)
  } finally {
    writes++
  }
}

async function postWrite(token: string, write: LinkWrite): Promise<WriteAnswer> {
  try {
    const { status, ok, body } = await call({ ...write, token })
    if (ok) {
      const more = readMore(body)
      return more ? { kind: 'ok', more } : { kind: 'failed' }
    }
    const err = body?.error
    if (err === 'stale') return { kind: 'stale' }
    // a link switched off or a quote closed while the page was open
    if (err === 'closed' || status === 404) return { kind: 'closed' }
    if (status === 429) return { kind: 'busy' }
    if (err === 'invalid') return { kind: 'invalid', why: typeof body?.why === 'string' ? body.why.slice(0, 300) : '' }
    return { kind: 'failed' }
  } catch {
    return { kind: 'failed' }
  }
}
