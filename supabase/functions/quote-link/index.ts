// quote-link — the customer's way to one shared quote (ADR 0083,
// docs/plans/quotes-shared-document.md). The only path from outside to a quote.
//
// POST JSON { action, token, version?, … }:
//   view    → the latest published version of the token's quote, with its
//             conversation                                 (quotes.link_view)
//   seen    → the customer's page shows `version`          (quotes.link_seen)
//   comment → { version, anchor, text, name }: a message   (quotes.link_comment)
//   request → { version, field, a, b }: ask to change an event detail; `a`
//             null takes the request back                  (quotes.link_request)
//   approve → { version, name }: the customer approves the version on their
//             screen                                       (quotes.link_approve)
//   sign    → { version, hash, name, id, strokes }: the customer signs the
//             contract whose hash their screen shows; this function adds the
//             caller's address and device               (quotes.link_sign)
// There is no login: the token, carried in the link's fragment, is the key.
// Every rule — the link on or off, sharing as a whole, validity, the rate
// limits, the agreement — is the database's (65–67); this function checks the
// request's shape, passes the token and a keyed hash of the caller (and, to a
// signing alone, the address and the device, which its record keeps), and maps the
// answer to a status. In the quotes schema the service role reaches those six
// functions and nothing else (rls_matrix.sql checks it); the key it holds is
// the platform's, so this file calls nothing but them.
//
// Deploy with JWT verification OFF (the customer has no session):
//   supabase functions deploy quote-link --no-verify-jwt --use-api
//
// Answers: 200 the result · 403 an origin not allowed · 405 not a POST ·
// 411 / 413 no length, or a body too long · 400 a malformed body ·
// 404 an unknown or closed link (alike, so nothing tells them apart) ·
// 409 a version that is no longer the latest, or a quote that no longer takes
// what was sent · 422 a message or a value that cannot be stored · 429 too many asks ·
// 502 the database did not answer. Neither an answer nor a log line ever
// carries the token, the address, the ID number or anything from the quote.

import { createClient } from 'jsr:@supabase/supabase-js@2'
import * as http from '../_shared/http.ts'

// the local stack's functions reach the API at http://kong:8000
const LOCAL = /^http:\/\/(kong|localhost|127\.0\.0\.1)(:\d+)?$/.test(Deno.env.get('SUPABASE_URL') ?? '')
// The customer's page is its own build: locally its dev server (5174) and its
// preview (4174) call from their own origins. Decided by where this runs, like
// translate's offline mode — a cloud function never sees a local URL.
const ORIGINS = new Set([...http.ALLOWED_ORIGINS, ...(LOCAL ? ['http://localhost:5174', 'http://localhost:4174'] : [])])

const admin = createClient(
  Deno.env.get('SUPABASE_URL')!,
  Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
  { auth: { persistSession: false } },
)
const db = admin.schema('quotes')

const TOKEN = /^[A-Za-z0-9_-]{22}$/
// a signature's strokes: up to 4,000 numbers of three decimals (the database's cap is 60,000
// bytes of them), with the envelope; every other ask is far smaller (a message of 2000
// characters, each up to four bytes in UTF-8, is 8 KB)
const MAX_BODY = 64 * 1024
const STATUS: Record<string, number> = { not_found: 404, stale: 409, closed: 409, invalid: 422, rate_limited: 429 }
const ACTIONS = new Set(['view', 'seen', 'comment', 'request', 'approve', 'sign'])
const HASH = /^[0-9a-f]{64}$/

/** a whole number from 1 to a million, or null */
const versionOf = (v: unknown): number | null => (typeof v === 'number' && Number.isInteger(v) && v >= 1 && v <= 1_000_000 ? v : null)
/** a string of at most `max` UTF-16 units, or null (the database checks the real limits) */
const str = (v: unknown, max: number): string | null => (typeof v === 'string' && v.length <= max ? v : null)

// a link's answer is never cached, by the browser or on the way
const NO_STORE = { 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff', Vary: 'Origin' }
const reply = (body: unknown, status: number, origin: string | null): Response =>
  http.json(body, status, origin, ORIGINS, NO_STORE)

/** the body as a JSON object, or null for anything else */
function parseObject(raw: string): Record<string, unknown> | null {
  try {
    const v = JSON.parse(raw)
    return v && typeof v === 'object' && !Array.isArray(v) ? v : null
  } catch {
    return null
  }
}

/** The caller's address as the platform saw it. On a deployed tier that is
 *  `sb-forwarded-for`, which Supabase's edge sets from the connection itself and
 *  overwrites when a caller sends one; the last X-Forwarded-For hop there is the
 *  platform's own load balancer, one of a handful shared by every customer
 *  (measured on staging, 2026-12-22). The local stack sends no such header:
 *  there the last X-Forwarded-For hop is Kong's. A deployed tier without the
 *  header gives '' — not counted per caller, never one shared caller — and one
 *  holding more than one address gives null, said in the log as `multiple`: should the edge ever append to a
 *  caller's value instead of overwriting it, the first would be the caller's. */
function clientAddress(req: Request): string | null {
  if (!LOCAL) {
    const v = (req.headers.get('sb-forwarded-for') ?? '').trim()
    if (!v.includes(',')) return v
    console.warn('quote-link: caller address multiple')
    return null
  }
  const hops = (req.headers.get('x-forwarded-for') ?? '').split(',').map((s) => s.trim()).filter(Boolean)
  return hops.at(-1) ?? ''
}

const IPV4 = /^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/
const isV4 = (s: string) => IPV4.test(s) && s.split('.').every((o) => Number(o) <= 255)

/** An IPv6 address as its eight groups (numbers), or null when it is not one. Takes the
 *  shorthand ('::'), and an IPv4 address written as its last 32 bits ('::ffff:1.2.3.4'). */
function v6Groups(s: string): number[] | null {
  let text = s
  const tail = /^(.*:)(\d{1,3}(?:\.\d{1,3}){3})$/.exec(text)
  if (tail) {
    if (!isV4(tail[2])) return null
    const [a, b, c, d] = tail[2].split('.').map(Number)
    text = `${tail[1]}${((a << 8) | b).toString(16)}:${((c << 8) | d).toString(16)}`
  }
  const halves = text.split('::')
  if (halves.length > 2) return null
  const part = (h: string) => (h === '' ? [] : h.split(':'))
  const head = part(halves[0])
  const rest = halves.length === 2 ? part(halves[1]) : []
  const missing = 8 - head.length - rest.length
  if (halves.length === 2 ? missing < 1 : missing !== 0) return null
  const groups = [...head, ...Array(Math.max(0, missing)).fill('0'), ...rest]
  if (!groups.every((g) => /^[0-9a-f]{1,4}$/.test(g))) return null
  return groups.map((g) => parseInt(g, 16))
}

/** An address, read: IPv4 as its four numbers, IPv6 as its eight groups. */
type Addr = { v4: number[] } | { v6: number[] }

/** An address the platform's own network gives, not a customer's: a proxy hop in its place
 *  would put every customer in one count, so the log says so (by kind, never the value). */
function isPrivate(addr: Addr): boolean {
  if ('v4' in addr) {
    const [a, b] = addr.v4
    return a === 0 || a === 10 || a === 127 || (a === 169 && b === 254) || (a === 172 && b >= 16 && b <= 31) || (a === 192 && b === 168) ||
      (a === 100 && b >= 64 && b <= 127)
  }
  const g = addr.v6
  return (g[0] & 0xfe00) === 0xfc00 || (g[0] & 0xffc0) === 0xfe80 || g.slice(0, 7).every((x) => x === 0)
}

/** An address as the platform gave it, read: IPv4 as its four numbers (a port dropped), IPv6 as
 *  its eight groups — an IPv4 address inside IPv6 notation read as that IPv4 address — or null for
 *  one that cannot be read (the log names the kind, never the value). */
function readAddress(raw: string | null): Addr | null {
  if (raw === null) return null
  const a = raw.trim().toLowerCase()
  const v4 = /^([\d.]+)(?::\d{1,5})?$/.exec(a)
  if (v4 && isV4(v4[1])) return { v4: v4[1].split('.').map(Number) }
  const bracketed = /^\[([^\]]+)\](?::\d{1,5})?$/.exec(a)
  const g = v6Groups((bracketed ? bracketed[1] : a).split('%')[0])
  if (!g) {
    console.warn(`quote-link: caller address ${a === '' ? 'missing' : 'unparsed'}`)
    return null
  }
  // ::ffff:a.b.c.d (mapped) and ::a.b.c.d (compatible) are IPv4 callers
  if (g.slice(0, 5).every((x) => x === 0) && (g[5] === 0xffff || (g[5] === 0 && (g[6] !== 0 || g[7] > 1)))) {
    return { v4: [g[6] >> 8, g[6] & 255, g[7] >> 8, g[7] & 255] }
  }
  return { v6: g }
}

/** One caller, as the rate limit counts callers: an IPv4 address whole, an IPv6 one by its /64 — a
 *  single line or server holds a whole /64, so a full IPv6 address would be a fresh caller per ask.
 *  null for an address that cannot be read: such asks are counted by the address asked for alone,
 *  never as one caller shared by all of them. */
function callerKey(addr: Addr | null): string | null {
  if (addr === null) return null
  if (isPrivate(addr)) console.warn('quote-link: caller address private')
  return 'v4' in addr ? addr.v4.join('.') : `${addr.v6.slice(0, 4).map((x) => x.toString(16)).join(':')}::/64`
}

/** The address a signing's record keeps, whole, in a form Postgres reads as an inet; null when unread. */
const recordAddress = (addr: Addr | null): string | null =>
  addr === null ? null : 'v4' in addr ? addr.v4.join('.') : addr.v6.map((x) => x.toString(16)).join(':')

/** The device, as its browser names itself, cut to a size worth sending: the database makes it one line of 300. */
const deviceOf = (req: Request): string => (req.headers.get('user-agent') ?? '').slice(0, 1000)

// The rate limits never receive the address: only a keyed hash of the caller, which nobody who
// reads the counters can turn back into an address (an unkeyed hash of an IPv4 address can be
// reversed by trying them all). The address itself goes to a signing alone, whose record keeps it
// (the privacy line under the signature form says so). The key is the service-role key the platform gives the function; a new key only starts
// the minute's counters afresh.
const HMAC_KEY = await crypto.subtle.importKey(
  'raw',
  new TextEncoder().encode(Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!),
  { name: 'HMAC', hash: 'SHA-256' },
  false,
  ['sign'],
)
async function callerDigest(addr: Addr | null): Promise<string | null> {
  const key = callerKey(addr)
  if (key === null) return null
  const mac = await crypto.subtle.sign('HMAC', HMAC_KEY, new TextEncoder().encode(key))
  return Array.from(new Uint8Array(mac), (b) => b.toString(16).padStart(2, '0')).join('')
}

Deno.serve(async (req) => {
  const origin = req.headers.get('origin')
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: { ...http.cors(origin, ORIGINS), Vary: 'Origin' } })
  }
  // origin before method, as the other functions do
  if (!origin || !ORIGINS.has(origin)) return reply({ error: 'origin_not_allowed' }, 403, origin)
  if (req.method !== 'POST') return reply({ error: 'method_not_allowed' }, 405, origin)

  // the page always sends a length; a request without one (chunked) is refused, never buffered
  const len = Number(req.headers.get('content-length'))
  if (!Number.isFinite(len) || len <= 0) return reply({ error: 'length_required' }, 411, origin)
  if (len > MAX_BODY) return reply({ error: 'too_large' }, 413, origin)

  try {
    const raw = await req.text()
    if (raw.length > MAX_BODY) return reply({ error: 'too_large' }, 413, origin)
    const body = parseObject(raw)
    if (!body || typeof body.action !== 'string' || !ACTIONS.has(body.action)) return reply({ error: 'bad_request' }, 400, origin)
    const token = body.token
    if (typeof token !== 'string' || !TOKEN.test(token)) return reply({ error: 'not_found' }, 404, origin)

    const addr = readAddress(clientAddress(req))
    const ip = await callerDigest(addr)
    let res
    const v = versionOf(body.version)
    if (body.action === 'view') {
      res = await db.rpc('link_view', { p_token: token, p_ip: ip })
    } else if (v === null) {
      return reply({ error: 'bad_request' }, 400, origin)
    } else if (body.action === 'seen') {
      res = await db.rpc('link_seen', { p_token: token, p_ip: ip, p_version: v })
    } else if (body.action === 'comment') {
      const anchor = str(body.anchor, 110)
      const text = str(body.text, 4000)
      const name = str(body.name, 160)
      if (anchor === null || text === null || name === null) return reply({ error: 'bad_request' }, 400, origin)
      res = await db.rpc('link_comment', { p_token: token, p_ip: ip, p_version: v, p_anchor: anchor, p_body: text, p_name: name })
    } else if (body.action === 'approve') {
      const name = str(body.name, 160)
      if (name === null) return reply({ error: 'bad_request' }, 400, origin)
      res = await db.rpc('link_approve', { p_token: token, p_ip: ip, p_version: v, p_name: name })
    } else if (body.action === 'sign') {
      // the ID number goes to the database and nowhere else: never into a log line or an answer
      const hash = typeof body.hash === 'string' && HASH.test(body.hash) ? body.hash : null
      const name = str(body.name, 160)
      const id = str(body.id, 40)
      if (hash === null || name === null || id === null || !Array.isArray(body.strokes)) return reply({ error: 'bad_request' }, 400, origin)
      res = await db.rpc('link_sign', {
        p_token: token, p_ip: ip, p_version: v, p_hash: hash, p_name: name, p_id: id,
        p_strokes: body.strokes, p_addr: recordAddress(addr), p_agent: deviceOf(req),
      })
    } else {
      const field = str(body.field, 20)
      const a = body.a === null ? null : str(body.a, 160)
      const b = str(body.b ?? '', 10)
      if (field === null || (a === null && body.a !== null) || b === null) return reply({ error: 'bad_request' }, 400, origin)
      res = await db.rpc('link_request', { p_token: token, p_ip: ip, p_version: v, p_field: field, p_a: a, p_b: b })
    }
    const data = res.data as Record<string, unknown> | null
    if (res.error || !data || typeof data !== 'object') {
      console.error('quote-link: database', res.error?.code ?? 'no_data')
      return reply({ error: 'unavailable' }, 502, origin)
    }
    if (typeof data.error === 'string') {
      // the reason a message or a value was refused is the database's own bilingual sentence
      const why = data.error === 'invalid' && typeof data.why === 'string' ? { why: data.why } : {}
      return reply({ error: data.error, ...why }, STATUS[data.error] ?? 502, origin)
    }
    return reply(data, 200, origin)
  } catch (e) {
    console.error('quote-link: failed', e instanceof Error ? e.name : 'unknown')
    return reply({ error: 'server_error' }, 500, origin)
  }
})
