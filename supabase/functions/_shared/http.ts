// Shared CORS/JSON-response scaffolding for every Edge Function — import from
// here instead of copying it.
//
// `allowedOrigins` is required (not defaulted) so a caller can't forget it —
// echoing back an unrecognized Origin verbatim would make the allow-list a
// body-only distinction instead of a real browser-enforced CORS boundary.
import type { SupabaseClient } from 'jsr:@supabase/supabase-js@2'

/** The browser origins that may call the platform's functions. staging.levyam.com
 *  talks to the SEPARATE lev-yam-staging project, so listing it here does not let
 *  staging reach production data (see admin-invite for the full note). Every
 *  function but passkey-verify passes this; passkey-verify allows the origins of
 *  its origin → RP ID map. */
export const ALLOWED_ORIGINS = new Set([
  'http://localhost:5173',
  'https://staging.levyam.com',
  'https://levyam.com',
  'https://www.levyam.com',
])

export const cors = (origin: string | null, allowedOrigins: Set<string>) => ({
  // 'null' matches no real Origin header, so disallowed origins get a
  // response the browser won't let their script read — same effect as
  // omitting the header, but every response still carries one.
  'Access-Control-Allow-Origin': origin && allowedOrigins.has(origin) ? origin : 'null',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
})

export const json = (
  body: unknown,
  status: number,
  origin: string | null,
  allowedOrigins: Set<string>,
  extraHeaders: Record<string, string> = {},
) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json', ...extraHeaders, ...cors(origin, allowedOrigins) },
  })

/** Identify the caller from their bearer token — throws the 401 Response directly. */
export async function requireUser(
  admin: SupabaseClient,
  req: Request,
  origin: string | null,
  allowedOrigins: Set<string>,
) {
  const token = (req.headers.get('Authorization') ?? '').replace('Bearer ', '')
  const { data, error } = await admin.auth.getUser(token)
  if (error || !data.user) throw json({ error: 'unauthorized' }, 401, origin, allowedOrigins)
  return data.user
}
