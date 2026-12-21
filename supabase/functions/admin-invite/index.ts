// admin-invite — invite a new staff member by email + assign their initial role.
// Lev Yam platform (H5: docs/plans/users-hardening.md).
//
// One action: POST { email, role_id }. Caller must be signed in and hold
// 'users.manage' — re-checked here server-side via core.has_permission_for(),
// never trusted from the client.
//
// Deploy with JWT verification OFF (does its own auth, same as passkey-verify):
//   supabase functions deploy admin-invite --no-verify-jwt
//
// SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are auto-injected by Supabase —
// the service-role key never leaves the Edge runtime.

import { createClient } from 'jsr:@supabase/supabase-js@2'
import * as http from '../_shared/http.ts'

// Allowed browser origins: the shared list in _shared/http.ts; add more there if the app moves.
// staging.levyam.com is the staging tier (Cloudflare Pages). It talks to the
// SEPARATE lev-yam-staging Supabase project, so listing it here does not let the
// staging site reach production data — the origin allow-list and the project are
// independent boundaries. Without it, staging cannot exercise this function at
// all, which is what the mandatory staging verification exists to do.
const { ALLOWED_ORIGINS } = http
// bound to this function's allow-list so call sites below stay unchanged
const cors = (origin: string | null) => http.cors(origin, ALLOWED_ORIGINS)
const json = (body: unknown, status: number, origin: string | null) =>
  http.json(body, status, origin, ALLOWED_ORIGINS)
// the module-level service-role client below; called only inside the handler
const requireUser = (req: Request, origin: string | null) =>
  http.requireUser(admin, req, origin, ALLOWED_ORIGINS)

const admin = createClient(
  Deno.env.get('SUPABASE_URL')!,
  Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
  { auth: { persistSession: false } },
)
const db = admin.schema('core')

Deno.serve(async (req) => {
  const origin = req.headers.get('origin')
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors(origin) })
  // The origin check does NOT stop a determined caller — `Origin` is a plain
  // request header with no integrity outside a browser, so it filters scanners
  // and cross-origin pages, not curl. It is a CSRF boundary, not an auth one.
  if (!origin || !ALLOWED_ORIGINS.has(origin)) return json({ error: 'origin_not_allowed' }, 403, origin)
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405, origin)

  // The error code is a short machine string, never a message.
  const deny = (code: string, statusCode: number) => json({ error: code }, statusCode, origin)
  try {
    const body = await req.json()
    const email: string = (body.email ?? '').trim()
    const roleId: string = body.role_id
    if (!email || !roleId) return deny('missing_fields', 400)

    // caller identity and role validity are independent lookups — run together,
    // but the authorization verdict must be decided before anything about the
    // request (like role_id validity) is revealed to an unauthorized caller.
    const [caller, roleRes] = await Promise.all([
      requireUser(req, origin),
      db.from('roles').select('id').eq('id', roleId).single(),
    ])

    const { data: allowed, error: permErr } = await db.rpc('has_permission_for', {
      target_user: caller.id,
      perm_key: 'users.manage',
    })
    if (permErr || !allowed) return deny('forbidden', 403)

    if (!roleRes.data) return deny('unknown_role', 400)

    const { data: invited, error: inviteErr } = await admin.auth.admin.inviteUserByEmail(email, {
      redirectTo: `${origin}/app/reset-password`,
    })
    if (inviteErr || !invited?.user) {
      // The silent-invite-failure case this whole initiative exists to expose:
      // `detail` goes to the caller unchanged; the logs keep the code.
      console.error('admin-invite: invite_failed', inviteErr?.code ?? inviteErr?.status ?? 'no_user')
      return json({ error: 'invite_failed', detail: inviteErr?.message }, 400, origin)
    }

    // admin_assign_role (not a raw insert) records `caller.id` as the audit-log
    // actor — auth.uid() would be null for this service-role client otherwise.
    const { error: roleErr } = await db.rpc('admin_assign_role', {
      p_user_id: invited.user.id,
      p_role_id: roleId,
      p_actor: caller.id,
    })
    if (roleErr) {
      // don't leave an invited-but-roleless orphan account behind
      await admin.auth.admin.deleteUser(invited.user.id)
      console.error('admin-invite: role_assign_failed', roleErr.code)
      return json({ error: 'role_assign_failed', detail: roleErr.message }, 500, origin)
    }

    return json({ invited: true, user_id: invited.user.id }, 200, origin)
  } catch (e) {
    // requireUser throws its 401 Response as control flow — a refusal, not a
    // fault, and its status already says so.
    if (e instanceof Response) return e
    // The full error goes to Supabase's own function logs.
    console.error('admin-invite error:', e)
    return json({ error: 'server_error' }, 500, origin)
  }
})
