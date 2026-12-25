// Dev-only Supabase mock (`?preview`): seeds a fake session and intercepts
// fetch to the Supabase URL, answering from in-memory fixtures. Lets anyone
// run and *see* the authed UI (dashboard, documents) with realistic data and
// zero network. Loaded by main.tsx before any app module, never in prod.
import { stageOfStatus } from '../modules/quotes/board'
import { FACT_COL, isVertical } from '../modules/quotes/content'
import type { Template } from '../modules/quotes/contract'
import { contentTotals } from '../modules/quotes/totals'
import type { NextStep, QuoteRow, Stage, StepKey, Turn } from '../modules/quotes/types'
import {
  adminUsersFixture,
  catalogFixture,
  contractContent,
  contractsFixture,
  financeCategoriesFixture,
  financeEntriesFixture,
  financeExpectedFixture,
  financeTransfersFixture,
  leadSourcesFixture,
  ownerSecretsFixture,
  permissionRowsFixture,
  permissionsFixture,
  posBillsFixture,
  posExpensesFixture,
  posTablesFixture,
  quotesFixture,
  rolePermissionsFixture,
  rolesFixture,
  settingsFixture,
  userRolesFixture,
} from './fixtures'

type Row = Record<string, unknown>

const SUPA_URL: string = import.meta.env.VITE_SUPABASE_URL ?? 'http://localhost:54321'
const ref = new URL(SUPA_URL).hostname.split('.')[0]

// ── fake session (storage read by supabase-js; no verification client-side) ──
const b64url = (o: object) =>
  btoa(JSON.stringify(o)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
const exp = Math.floor(Date.now() / 1000) + 60 * 60 * 12
const user = {
  id: '00000000-0000-4000-8000-00000000dead',
  aud: 'authenticated',
  role: 'authenticated',
  email: 'preview@levyam.com',
  app_metadata: { provider: 'email' },
  user_metadata: {},
  created_at: '2026-01-01T00:00:00Z',
}
const session = {
  access_token: `${b64url({ alg: 'HS256', typ: 'JWT' })}.${b64url({ sub: user.id, email: user.email, role: 'authenticated', exp })}.mock`,
  token_type: 'bearer',
  expires_in: 60 * 60 * 12,
  expires_at: exp,
  refresh_token: 'mock-refresh',
  user,
}
localStorage.setItem(`sb-${ref}-auth-token`, JSON.stringify(session))

// ── in-memory tables (module-level: survives SPA navigation, resets on reload) ──
const db: Record<string, Row[]> = {
  quotes: quotesFixture.map((r) => ({ ...r })),
  contracts: contractsFixture.map((r) => ({ ...r })),
  settings: [{ ...settingsFixture }],
  owner_secrets: [{ ...ownerSecretsFixture }],
  catalog_items: catalogFixture.map((r) => ({ ...r })),
  lead_sources: leadSourcesFixture.map((r) => ({ ...r })),
  categories: financeCategoriesFixture.map((r) => ({ ...r })),
  entries: financeEntriesFixture.map((r) => ({ ...r })),
  expected: financeExpectedFixture.map((r) => ({ ...r })),
  roles: rolesFixture.map((r) => ({ ...r })),
  permissions: permissionRowsFixture.map((r) => ({ ...r })),
  role_permissions: rolePermissionsFixture.map((r) => ({ ...r })),
  user_roles: userRolesFixture.map((r) => ({ ...r })),
  admin_users: adminUsersFixture.map((r) => ({ ...r })),
  pos_tables: posTablesFixture.map((r) => ({ ...r })),
  pos_bills: posBillsFixture.map((r) => ({ ...r })),
  pos_expenses: posExpensesFixture.map((r) => ({ ...r })),
  // starts empty: a pin is something the owner does, not a seeded state
  day_pins: [],
  transfers: financeTransfersFixture.map((r) => ({ ...r })),
  // sharing starts empty: publishing and the link are things the owner does
  quote_versions: [],
  share_links: [],
  // the conversation starts empty too: only a customer on a real link writes the first message
  comments: [],
  comment_threads: [],
  change_requests: [],
}
/** where a quote stands in the preview (quotes.next_step, 72_quotes_board.sql, in short) */
function mockStep(row: Row): NextStep {
  const q = row as unknown as QuoteRow
  const today = new Date().toLocaleDateString('en-CA')
  const old = !isVertical(q.content) && (Array.isArray((q.content as unknown as Row).items) || q.status !== 'draft')
  const contract = db.contracts.find((c) => c.quote_id === q.id)
  const version = db.quote_versions.filter((v) => v.quote_id === q.id).reduce((m, v) => Math.max(m, Number(v.version)), 0) || null
  const link = db.share_links.find((l) => l.quote_id === q.id)
  const ahead = q.event_date !== null && q.event_date > today
  const past = q.event_date !== null && q.event_date < today
  const stage: Stage = ['draft', 'sent', 'approved'].includes(q.status) && contract?.status === 'signed' ? 'signed' : stageOfStatus(q.status)
  const say = (who: Turn, step: StepKey, more: Partial<NextStep> = {}): NextStep =>
    ({ id: q.id, stage, who, step, late: false, unseen: 0, day: q.event_date, amount: null, version, agreed: version !== null && ['approved', 'paid'].includes(q.status),
      gap: null, seen: (link?.seen_version as number | null | undefined) ?? null,
      rev: JSON.stringify([q, contract, version, link]), ...more })
  if (q.archived) return say('none', 'archived')
  if (stage === 'declined') return say('none', 'declined')
  if (stage === 'paid') return q.closed_at ? say('done', 'done') : old ? say('us', 'close') : ahead ? say('later', 'expenses_later') : say('us', 'expenses')
  if (stage === 'expired') return old ? say('none', 'expired_old') : say('us', 'extend', { day: q.valid_until })
  if (stage === 'signed' || (old && stage === 'agreed'))
    return ahead ? say('later', 'collect_later', { amount: q.final_price }) : say('us', old ? 'collect_old' : 'balance', { amount: q.final_price, late: past })
  if (stage === 'agreed') return contract ? (ahead || q.event_date === null ? say('customer', 'sign') : say('us', 'sign_now', { late: past })) : say('us', 'contract')
  if (old) return stage === 'sent' ? say('customer', 'old_sent') : past ? say('none', 'date_passed') : say('us', 'old_draft')
  if (past) return say('us', 'date_change')
  if (version === null) return say('us', isVertical(q.content) && (q.content as unknown as { items: unknown[] }).items.length > 0 ? 'publish' : 'build')
  if (!link?.enabled) return say('us', 'link')
  return say('us', 'send')
}
let seq = 100

// stands in for core.modules — ONE list, read both by my_modules and by the
// reconciliation mock's ownership check (55 guards source_module against this
// table, so the mock must too or preview badges a tile the DB would not)
const MODULES = [
  { key: 'users', label: 'Users & Permissions', icon: '🔐', sort: 10 },
  { key: 'pos', label: 'קופה', icon: '🧾', sort: 20 },
  { key: 'finance', label: 'כספים', icon: '💰', sort: 30 },
  { key: 'quotes', label: 'הצעות מחיר', icon: '📋', sort: 40 },
]
const MODULE_KEYS: string[] = MODULES.map((m) => m.key)

const json = (body: unknown, status = 200) =>
  new Response(body === undefined ? null : JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  })
const noContent = () => new Response(null, { status: 204 })

// gte/lte operand comparison: numeric when both sides are numbers, else
// lexicographic (correct for ISO dates; '99' vs '100' would lie as strings)
function compare(value: unknown, operand: string): number {
  const a = Number(value)
  const b = Number(operand)
  if (Number.isFinite(a) && Number.isFinite(b) && String(value).trim() !== '' && operand.trim() !== '')
    return a - b
  const s = String(value)
  return s < operand ? -1 : s > operand ? 1 : 0
}

function matches(row: Row, params: URLSearchParams): boolean {
  for (const [k, v] of params) {
    if (['select', 'order', 'limit', 'offset', 'on_conflict', 'columns'].includes(k)) continue
    const m = v.match(/^(eq|gte|lte)\.(.*)$/)
    if (!m) continue
    if (m[1] === 'eq' && String(row[k]) !== m[2]) return false
    if (m[1] === 'gte' && compare(row[k], m[2]) < 0) return false
    if (m[1] === 'lte' && compare(row[k], m[2]) > 0) return false
  }
  return true
}

// .select() after update/delete asks PostgREST to return the affected rows —
// the app asserts on that count, so the mock must honor it like the real thing
const wantsRows = (req: Request) => (req.headers.get('Prefer') ?? '').includes('return=representation')

function respond(rows: Row[], req: Request, created = false): Response {
  const single = (req.headers.get('Accept') ?? '').includes('vnd.pgrst.object+json')
  if (!single) return json(rows, created ? 201 : 200)
  if (rows.length === 1) return json(rows[0], created ? 201 : 200)
  return json(
    { code: 'PGRST116', message: `JSON object requested, ${rows.length} rows returned`, details: null, hint: null },
    406,
  )
}

// quotes_quotes_totals (62_quotes_catalog.sql): the totals columns follow the content
function applyTotals(r: Row): void {
  const t = contentTotals(r.content)
  Object.assign(r, t
    ? { subtotal: t.subtotal, discount_pct: t.discountPct, final_price: t.total, vat_rate: t.vatRate, deposit_pct: t.depositPct }
    : { subtotal: null, discount_pct: null, final_price: null, vat_rate: null, deposit_pct: null })
}
// as the trigger: the totals of every quote that has lines follow them
db.quotes.filter((r) => Array.isArray((r.content as Row).items)).forEach(applyTotals)

async function handleRest(table: string, req: Request, params: URLSearchParams): Promise<Response> {
  const rows = db[table] ?? []
  if (req.method === 'GET') {
    let out = rows.filter((r) => matches(r, params))
    if (table === 'quotes')
      out = [...out].sort(
        (a, b) =>
          String(b.issue_date).localeCompare(String(a.issue_date)) ||
          String(b.quote_number).localeCompare(String(a.quote_number)),
      )
    if (table === 'entries')
      out = [...out].sort(
        (a, b) =>
          String(b.entry_date).localeCompare(String(a.entry_date)) ||
          String(b.created_at).localeCompare(String(a.created_at)),
      )
    if (table === 'expected')
      out = [...out].sort(
        (a, b) => String(a.due_date ?? '9999').localeCompare(String(b.due_date ?? '9999')),
      )
    // the UI relies on server ordering here (role columns by sort; the matrix
    // emits a group header on every module change) — don't trust fixture order
    if (table === 'roles') out = [...out].sort((a, b) => Number(a.sort) - Number(b.sort))
    // auth's `select('roles!inner(...)')` embed on user_roles: attach the role row
    if (table === 'user_roles' && (params.get('select') ?? '').includes('roles'))
      out = out.map((ur) => ({ ...ur, roles: db.roles.find((r) => r.id === ur.role_id) ?? null }))
    if (table === 'permissions')
      out = [...out].sort(
        (a, b) =>
          String(a.module).localeCompare(String(b.module)) ||
          String(a.action).localeCompare(String(b.action)),
      )
    return respond(out, req)
  }
  if (req.method === 'POST') {
    const body = (await req.json()) as Row
    // upsert (Prefer: resolution=merge-duplicates / on_conflict): merge into the existing row
    const existing = body.id != null ? rows.find((r) => r.id === body.id) : undefined
    if (existing) {
      Object.assign(existing, body)
      return respond([existing], req)
    }
    const now = new Date()
    const today = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-${String(now.getDate()).padStart(2, '0')}`
    const defaults: Record<string, Row> = {
      quotes: {
        status: 'draft', archived: false, event_confirmed: false, notes: '',
        content: {}, sent_date: null, paid_date: null, closed_at: null, lead_source_id: null,
        issue_date: today, quote_number: `LY-MOCK-${String(++seq)}`,
      },
      entries: {
        source_module: null, source_ref: null, event_id: null, note: null,
        created_at: new Date().toISOString(), updated_at: new Date().toISOString(),
      },
      catalog_items: { description: '', price: null, sort: 0, active: true },
      lead_sources: { sort: 0, active: true },
      pos_expenses: { note: null, created_by: null, created_at: new Date().toISOString() },
      day_pins: { reason: '', pinned_by: null, pinned_at: new Date().toISOString() },
      transfers: { note: null, created_by: null,
        created_at: new Date().toISOString(), updated_at: new Date().toISOString() },
    }
    const row: Row = {
      id: `00000000-0000-4000-8000-${String(++seq).padStart(12, '0')}`,
      ...defaults[table],
      ...body,
    }
    if (table === 'quotes') applyTotals(row)
    rows.push(row)
    return respond([row], req, true)
  }
  if (req.method === 'PATCH') {
    const patch = (await req.json()) as Row
    const hit = rows.filter((r) => matches(r, params))
    hit.forEach((r) => Object.assign(r, patch))
    // mirror the DB triggers the UI relies on
    if (table === 'quotes' && 'content' in patch) hit.forEach(applyTotals)
    return wantsRows(req) ? respond(hit, req) : noContent()
  }
  if (req.method === 'DELETE') {
    const hit = rows.filter((r) => matches(r, params))
    db[table] = rows.filter((r) => !matches(r, params))
    if (table === 'quotes') db.contracts = db.contracts.filter((c) => db.quotes.some((q) => q.id === c.quote_id))
    return wantsRows(req) ? respond(hit, req) : noContent()
  }
  return json({ message: 'unsupported' }, 405)
}

const realFetch = globalThis.fetch.bind(globalThis)
globalThis.fetch = async (input: RequestInfo | URL, init?: RequestInit): Promise<Response> => {
  const req = new Request(input, init)
  if (!req.url.startsWith(SUPA_URL)) return realFetch(input, init)
  const url = new URL(req.url)
  const path = url.pathname

  if (path.startsWith('/auth/v1/token')) return json(session)
  if (path === '/auth/v1/user') return json(user)
  if (path === '/auth/v1/logout') return noContent()
  if (path.startsWith('/auth/v1/')) return json({}, 200)

  const rpc = path.match(/^\/rest\/v1\/rpc\/(.+)$/)
  if (rpc) {
    if (rpc[1] === 'my_permissions') return json(permissionsFixture)
    if (rpc[1] === 'apply_role_permissions') {
      const body = (await req.json()) as {
        p_adds?: { role_id: string; permission_id: string }[]
        p_removes?: { role_id: string; permission_id: string }[]
      }
      for (const a of body.p_adds ?? []) {
        if (
          !db.role_permissions.some(
            (rp) => rp.role_id === a.role_id && rp.permission_id === a.permission_id,
          )
        )
          db.role_permissions.push({ ...a })
      }
      db.role_permissions = db.role_permissions.filter(
        (rp) =>
          !(body.p_removes ?? []).some(
            (x) => x.role_id === rp.role_id && x.permission_id === rp.permission_id,
          ),
      )
      return json(null)
    }
    if (rpc[1] === 'admin_list_users')
      return json(
        db.admin_users.map((u) => ({
          ...u,
          roles: db.user_roles
            .filter((ur) => ur.user_id === u.user_id)
            .map((ur) => db.roles.find((r) => r.id === ur.role_id)?.key)
            .filter(Boolean),
        })),
      )
    if (rpc[1] === 'report') {
      const body = (await req.json()) as { p_from: string; p_to: string }
      const inRange = db.entries.filter(
        (e) => String(e.entry_date) >= body.p_from && String(e.entry_date) <= body.p_to,
      )
      const total = (kind: string) =>
        inRange.filter((e) => e.kind === kind).reduce((s, e) => s + Number(e.amount), 0)
      const income = total('income')
      const expense = total('expense')
      const groupBy = (field: string) => {
        const acc = new Map<string, { kind: unknown; k: unknown; total: number; n: number }>()
        for (const e of inRange) {
          const key = `${e.kind}:${e[field] ?? 'unknown'}`
          const g = acc.get(key) ?? { kind: e.kind, k: e[field] ?? 'unknown', total: 0, n: 0 }
          g.total += Number(e.amount)
          g.n += 1
          acc.set(key, g)
        }
        return [...acc.values()]
      }
      return json({
        from: body.p_from,
        to: body.p_to,
        income_total: income,
        expense_total: expense,
        net: income - expense,
        by_category: groupBy('category').map((g) => ({
          kind: g.kind, category: g.k, total: g.total, entry_count: g.n,
        })),
        by_payment: groupBy('payment_method').map((g) => ({
          kind: g.kind, payment_method: g.k, total: g.total, entry_count: g.n,
        })),
      })
    }
    if (rpc[1] === 'my_modules') return json(MODULES)
    // the contract functions (64_quotes_contract_template.sql), as far as the preview needs them
    if (rpc[1] === 'generate_contract') {
      const body = (await req.json()) as { p_quote: string; p_mode?: 'create' | 'rebuild' | 'refresh' }
      const mode = body.p_mode ?? 'create'
      const quote = db.quotes.find((r) => r.id === body.p_quote) as QuoteRow | undefined
      if (!quote) return json({ message: 'ההצעה לא נמצאה' }, 400)
      const existing = db.contracts.find((r) => r.quote_id === quote.id)
      if (existing?.status === 'signed') return json({ message: 'הסכם זה כבר נחתם — לא ניתן לשנות אותו.' }, 400)
      if (mode === 'create' && existing) return json({ message: 'להצעה הזו כבר יש הסכם — פתחו אותו' }, 400)
      if (mode !== 'create' && !existing) return json({ message: 'להצעה הזו אין הסכם עדיין' }, 400)
      const template = (db.settings[0] as { contract_template: Template }).contract_template
      const made = contractContent(quote, template) as Row
      const old = (existing?.content ?? {}) as Row
      const content =
        mode === 'refresh' && existing
          ? { ...old, customer: made.customer, appendix: made.appendix,
              facts: [...(made.facts as Row[]).filter((f) => f.src === 'quote'), ...((old.facts as Row[]) ?? []).filter((f) => f.src === 'template')] }
          : made
      const today = new Date().toISOString().slice(0, 10)
      if (existing) {
        Object.assign(existing, { content, status: 'draft', sent_date: null, generated_date: today })
        return json(existing)
      }
      const row: Row = {
        id: `00000000-0000-4000-8000-${String(++seq).padStart(12, '0')}`, quote_id: quote.id,
        contract_number: 'C-' + quote.quote_number, status: 'draft', generated_date: today,
        sent_date: null, signed_date: null, signed_name: null, signed_method: null, content,
      }
      db.contracts.push(row)
      return json(row)
    }
    // a stand-in for 72_quotes_board.sql: enough of the rule to see every kind of step; the rule itself
    // is the local stack's to check (rls_matrix.sql)
    if (rpc[1] === 'board') {
      const body = (await req.json()) as { p_quote?: string }
      return json(db.quotes.filter((q) => !body.p_quote || q.id === body.p_quote).map(mockStep))
    }
    // stand-ins for 65_quotes_share.sql's three doors: the happy path and a few refusals only —
    // the rules themselves are checked on the local stack (rls_matrix.sql), never here
    if (rpc[1] === 'publish_version') {
      const body = (await req.json()) as { p_quote: string; p_expect: number; p_note: string }
      const note = (body.p_note ?? '').trim()
      const quote = db.quotes.find((r) => r.id === body.p_quote)
      if (!quote) return json({ message: 'ההצעה לא נמצאה' }, 400)
      const items = (quote.content as Row).items
      if (!Array.isArray(items) || items.length === 0) return json({ message: 'אין שורות בהצעה' }, 400)
      const last = db.quote_versions.filter((v) => v.quote_id === quote.id).reduce((m, v) => Math.max(m, Number(v.version)), 0)
      if (body.p_expect !== last) return json({ message: 'גרסה חדשה יותר כבר פורסמה' }, 400)
      const now = new Date()
      const v: Row = {
        id: `00000000-0000-4000-8000-${String(++seq).padStart(12, '0')}`,
        quote_id: quote.id, version: last + 1, change_note: note, published_at: now.toISOString(),
      }
      db.quote_versions.unshift(v)
      if (quote.valid_until == null) {
        const d = new Date(now)
        d.setDate(d.getDate() + Number((db.settings[0] as Row).validity_days ?? 14))
        quote.valid_until = d.toLocaleDateString('en-CA') // the local day, as the database's
      }
      quote.status = 'sent'
      return json(v)
    }
    if (rpc[1] === 'version_changes') return json(null)
    if (rpc[1] === 'publish_due' || rpc[1] === 'contract_stale') return json(true)
    if (rpc[1] === 'contract_gaps') return json({ fees: ['דמי ניקיון חריג'], signature: false })
    if (rpc[1] === 'set_share_link') {
      const body = (await req.json()) as { p_quote: string; p_action: string }
      const token = () => btoa(String.fromCharCode(...crypto.getRandomValues(new Uint8Array(16))))
        .replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
      let link = db.share_links.find((l) => l.quote_id === body.p_quote)
      if (body.p_action === 'create') {
        if (!db.quote_versions.some((v) => v.quote_id === body.p_quote)) return json({ message: 'פרסמו גרסה לפני שיוצרים קישור' }, 400)
        if (!link) {
          link = { quote_id: body.p_quote, token: token(), enabled: true, created_at: new Date().toISOString(),
            replaced_at: null, seen_version: null, seen_at: null }
          db.share_links.push(link)
        }
        return json(link)
      }
      if (!link) return json({ message: 'אין קישור להצעה זו' }, 400)
      if (body.p_action === 'enable') link.enabled = true
      else if (body.p_action === 'disable') link.enabled = false
      else if (body.p_action === 'replace')
        Object.assign(link, { token: token(), enabled: true, replaced_at: new Date().toISOString(), seen_version: null, seen_at: null })
      else return json({ message: 'פעולה לא מוכרת' }, 400)
      return json(link)
    }
    if (rpc[1] === 'set_closed') {
      const body = (await req.json()) as { p_quote: string; p_closed: boolean }
      const quote = db.quotes.find((r) => r.id === body.p_quote)
      if (!quote) return json({ message: 'ההצעה לא נמצאה' }, 400)
      quote.closed_at = body.p_closed ? new Date().toISOString() : null
      return json(quote)
    }
    if (rpc[1] === 'extend_validity') {
      const body = (await req.json()) as { p_quote: string; p_until: string }
      const quote = db.quotes.find((r) => r.id === body.p_quote)
      if (!quote) return json({ message: 'ההצעה לא נמצאה' }, 400)
      quote.valid_until = body.p_until
      if (quote.status === 'expired')
        quote.status = db.quote_versions.some((v) => v.quote_id === quote.id) ? 'sent' : 'draft'
      return json(quote)
    }
    // stand-ins for 66_quotes_comments.sql's three doors (the rules are the local stack's to check)
    if (rpc[1] === 'post_reply') {
      const body = (await req.json()) as { p_quote: string; p_anchor: string; p_body: string }
      const text = (body.p_body ?? '').trim()
      if (!text) return json({ message: 'ההודעה ריקה' }, 400)
      const last = db.quote_versions.filter((v) => v.quote_id === body.p_quote).reduce((m, v) => Math.max(m, Number(v.version)), 0)
      if (!last) return json({ message: 'ההצעה עוד לא פורסמה ללקוח' }, 400)
      const now = new Date().toISOString()
      const row: Row = { id: ++seq, quote_id: body.p_quote, anchor: body.p_anchor, side: 'owner', author_name: null, body: text, version: last, created_at: now }
      db.comments.push(row)
      const t = db.comment_threads.find((x) => x.quote_id === body.p_quote && x.anchor === body.p_anchor)
      if (t) t.handled_at = now
      else db.comment_threads.push({ quote_id: body.p_quote, anchor: body.p_anchor, resolved: false, handled_at: now })
      return json(row)
    }
    if (rpc[1] === 'set_thread_resolved') {
      const body = (await req.json()) as { p_quote: string; p_anchor: string; p_resolved: boolean }
      const t = db.comment_threads.find((x) => x.quote_id === body.p_quote && x.anchor === body.p_anchor)
      if (!t) return json({ message: 'אין שיחה כזאת בהצעה' }, 400)
      Object.assign(t, { resolved: body.p_resolved, handled_at: new Date().toISOString() })
      return json(t)
    }
    if (rpc[1] === 'decide_request') {
      const body = (await req.json()) as { p_request: number; p_accept: boolean }
      const r = db.change_requests.find((x) => x.id === body.p_request)
      if (!r || r.status !== 'pending') return json({ message: 'הבקשה לא נמצאה' }, 400)
      const quote = db.quotes.find((x) => x.id === r.quote_id)
      if (!quote) return json({ message: 'ההצעה לא נמצאה' }, 400)
      if (body.p_accept) {
        const col = FACT_COL[r.field as keyof typeof FACT_COL]
        if (col) quote[col] = r.field === 'hours' ? `${r.value_a}–${r.value_b}` : r.value_a
      }
      Object.assign(r, { status: body.p_accept ? 'accepted' : 'declined', decided_at: new Date().toISOString() })
      return json(quote)
    }
    if (rpc[1] === 'save_contract_text') {
      const body = (await req.json()) as { p_contract: string; p_clauses: unknown[]; p_facts: Row[] }
      const c = db.contracts.find((r) => r.id === body.p_contract)
      if (!c) return json({ message: 'ההסכם לא נמצא' }, 400)
      if (c.status === 'signed') return json({ message: 'הסכם זה כבר נחתם — לא ניתן לשנות אותו.' }, 400)
      const content = c.content as Row
      const facts = (content.facts as Row[]).map((f) => {
        const p = body.p_facts.find((x) => x.key === f.key)
        return p && f.src === 'template' ? { ...f, value: p.value, note: p.note } : f
      })
      Object.assign(c, { content: { ...content, clauses: body.p_clauses, facts }, status: 'draft', sent_date: null })
      return json(c)
    }
    if (rpc[1] === 'set_contract_status') {
      const body = (await req.json()) as { p_contract: string; p_status: 'draft' | 'sent' }
      const c = db.contracts.find((r) => r.id === body.p_contract)
      if (!c) return json({ message: 'ההסכם לא נמצא' }, 400)
      if (c.status === 'signed') return json({ message: 'הסכם זה כבר נחתם — לא ניתן לשנות אותו.' }, 400)
      return json(Object.assign(c, { status: body.p_status }))
    }
    // 71_quotes_money.sql: the preview reads a quote's money with nothing recorded on it; its writes
    // (quotes.record_payment shares its name with finance's, below) are the local stack's to check
    if (rpc[1] === 'quote_money') {
      const body = (await req.json()) as { p_quote: string }
      const quote = db.quotes.find((r) => r.id === body.p_quote)
      const t = quote && contentTotals(quote.content)
      if (!quote || !t || !t.byVertical) return json({ message: 'ההצעה לא נמצאה' }, 400)
      return json({
        open: ['approved', 'paid'].includes(String(quote.status)), total: t.total, got: 0, left: t.total,
        deposit: Math.round(t.total * t.depositPct) / 100, depositDue: null, before: null, updated: false, payments: [], expenses: [],
        profit: Object.entries(t.byVertical).map(([vertical, n]) => ({ vertical, income: n * (1 - t.discountPct / 100), expense: 0 })),
      })
    }
    if (['void_payment', 'add_expense', 'void_expense', 'attach_expense'].includes(rpc[1]) || (rpc[1] === 'record_payment' && req.headers.get('Content-Profile') === 'quotes'))
      return json({ message: 'רישום כספים אינו זמין בתצוגה המקדימה / تسجيل الأموال غير متاح في المعاينة' }, 400)
    // 69_quotes_amendments.sql: nothing can be asked in the preview; the local stack is where it is checked
    if (rpc[1] === 'quote_amendments') return json({ final: '—', waive: '—', list: [] })
    if (rpc[1] === 'attachable_expenses') return json([])
    if (rpc[1] === 'record_payment') {
      // mirror finance.record_payment: post the entry + fulfill the expectation
      const body = (await req.json()) as Row
      const exp = db.expected.find((r) => r.id === body.p_expected)
      if (!exp) return json({ message: 'expected payment not found' }, 400)
      if (exp.status !== 'open') return json({ message: `הצפי כבר במצב ${exp.status}` }, 400)
      // Mirror record_payment's partial-payment arithmetic: default to the
      // REMAINDER and keep the row open until it is settled. Overpay is allowed
      // only with a reason, which lands in the entry's note (2026-08-26).
      const remaining = Number(exp.amount) - Number(exp.paid_amount ?? 0)
      const paying = Number(body.p_amount ?? remaining)
      if (paying <= 0) return json({ message: 'סכום התשלום חייב להיות חיובי' }, 400)
      const isOver = paying > remaining
      const overReason = typeof body.p_over_reason === 'string' ? body.p_over_reason.trim() : ''
      if (isOver && !overReason)
        return json(
          { message: `הסכום (${paying}) גדול מהיתרה לתשלום (${remaining}) — תשלום מעבר לצפי מחייב נימוק` },
          400,
        )
      let note = body.p_note ?? exp.reason
      if (isOver) note = [note, `מעבר לצפי: ${overReason}`].filter(Boolean).join(' · ')
      // One prefix covers both grammars, same as the SQL's LIKE: a UUID is
      // fixed-length, so the legacy bare 'expected:<id>' is itself a prefix
      // of 'expected:<id>:pN'.
      const paySeq =
        db.entries.filter(
          (e: Row) =>
            typeof e.source_ref === 'string' && e.source_ref.startsWith(`expected:${exp.id}`),
        ).length + 1
      const entry: Row = {
        id: `00000000-0000-4000-8000-${String(++seq).padStart(12, '0')}`,
        kind: exp.direction === 'in' ? 'income' : 'expense',
        category: exp.category,
        amount: paying,
        payment_method: body.p_method ?? null,
        entry_date: body.p_date ?? new Date().toISOString().slice(0, 10),
        note,
        source_module: exp.source_module ?? 'finance',
        source_ref: `expected:${exp.id}:p${paySeq}`,
        event_id: exp.event_id,
        created_by: user.id,
        created_at: new Date().toISOString(),
        updated_at: new Date().toISOString(),
      }
      db.entries.unshift(entry)
      const paidTotal = Number(exp.paid_amount ?? 0) + paying
      exp.paid_amount = paidTotal
      if (paidTotal >= Number(exp.amount)) {
        exp.status = 'fulfilled'
        exp.fulfilled_by = entry.id
      }
      return json(entry.id)
    }
    // ── POS RPCs — mirror the server behavior the module relies on ──
    if (rpc[1] === 'pos_day_report') {
      const body = (await req.json()) as { p_date: string }
      const day = body.p_date
      const bills = db.pos_bills.filter((b) => b.status === 'paid' && String(b.paid_at).slice(0, 10) === day)
      const exps = db.pos_expenses.filter((e) => e.business_date === day)
      const num = (v: unknown) => Number(v) || 0
      const sum = (k: string) => bills.reduce((s, b) => s + num(b[k]), 0)
      return json({
        date: day,
        summary: {
          bills: bills.length,
          covers: bills.reduce((s, b) => s + num(b.guests_adults) + num(b.guests_children), 0),
          revenue: sum('grand_total'), cash: sum('cash_paid'), card: sum('card_paid'),
          tips: sum('tip'), discounts: sum('discount'),
          avg_bill: bills.length ? Math.round(sum('grand_total') / bills.length) : 0,
          avg_minutes: 45,
        },
        food: exps.filter((e) => e.kind === 'food').reduce((s, e) => s + num(e.amount), 0),
        labor: exps.filter((e) => e.kind === 'labor').reduce((s, e) => s + num(e.amount), 0),
        items: [
          { name: 'לבנה', category: 'פתיחים וסלטים', units: 3, value: 60 },
          { name: 'מנת דג', category: 'תוספות', units: 2, value: 160 },
        ],
        expenses: exps.map((e) => ({ id: e.id, kind: e.kind, amount: e.amount, note: e.note, by: e.created_by, at: e.created_at })),
      })
    }
    if (rpc[1] === 'range_report') {
      const body = (await req.json()) as { p_from: string; p_to: string }
      const { p_from, p_to } = body
      const inRange = (d: string) => d >= p_from && d <= p_to
      const bills = db.pos_bills.filter((b) => b.status === 'paid' && inRange(String(b.paid_at).slice(0, 10)))
      const exps = db.pos_expenses.filter((e) => inRange(String(e.business_date)))
      const num = (v: unknown) => Number(v) || 0
      const sum = (k: string) => bills.reduce((s, b) => s + num(b[k]), 0)
      return json({
        date: p_from === p_to ? p_from : null,
        from: p_from, to: p_to,
        summary: {
          bills: bills.length,
          covers: bills.reduce((s, b) => s + num(b.guests_adults) + num(b.guests_children), 0),
          revenue: sum('grand_total'), cash: sum('cash_paid'), card: sum('card_paid'),
          tips: sum('tip'), discounts: sum('discount'),
          avg_bill: bills.length ? Math.round(sum('grand_total') / bills.length) : 0,
          avg_minutes: 45,
        },
        food: exps.filter((e) => e.kind === 'food').reduce((s, e) => s + num(e.amount), 0),
        labor: exps.filter((e) => e.kind === 'labor').reduce((s, e) => s + num(e.amount), 0),
        items: [
          { name: 'לבנה', category: 'פתיחים וסלטים', units: 3, value: 60 },
          { name: 'מנת דג', category: 'תוספות', units: 2, value: 160 },
        ],
        expenses: p_from === p_to
          ? exps.map((e) => ({ id: e.id, kind: e.kind, amount: e.amount, note: e.note, by: e.created_by, at: e.created_at }))
          : [],
      })
    }
    if (rpc[1] === 'pos_close_table') {
      const body = (await req.json()) as { p_bill: Row; p_items: Row[] }
      const bill: Row = { ...body.p_bill, archived_at: null }
      const i = db.pos_bills.findIndex((b) => b.id === bill.id)
      if (i >= 0) db.pos_bills[i] = { ...db.pos_bills[i], ...bill }
      else db.pos_bills.unshift(bill)
      db.pos_tables = db.pos_tables.filter((t) => t.id !== bill.id)
      return json(null)
    }
    if (rpc[1] === 'pos_reopen_bill') {
      const body = (await req.json()) as { p_id: string; p_num: number }
      const b = db.pos_bills.find((x) => x.id === body.p_id)
      if (b) {
        db.pos_tables.push({
          id: b.id, num: body.p_num, name: b.name, guests_adults: b.guests_adults,
          guests_children: b.guests_children, pricing_mode: b.pricing_mode,
          opened_at: b.opened_at, items: b.items, updated_at: new Date().toISOString(),
        })
        db.pos_bills = db.pos_bills.filter((x) => x.id !== body.p_id)
      }
      return json(null)
    }
    if (rpc[1] === 'pos_mark_item') {
      const body = (await req.json()) as { p_id: string; p_item_id: string; p_ready: boolean }
      const t = db.pos_tables.find((x) => x.id === body.p_id)
      if (t && Array.isArray(t.items)) {
        t.items = (t.items as Row[]).map((e) => (e.id === body.p_item_id
          ? { ...e, done: body.p_ready ? Number(e.sent) || 0 : Number(e.served) || 0 }
          : e))
      }
      return json(null)
    }
    // finance.reconciliation / reconciliation_counts — the preview harness
    // computes the same FOUR checks over its fixtures, so the badges, banner and
    // reconcile tab are all exercisable in ?preview without a database. Every
    // rule below must mirror 55_finance_reconciliation.sql; a mock that is more
    // permissive than the DB makes a ?preview pass meaningless.
    if (rpc[1] === 'reconciliation' || rpc[1] === 'reconciliation_counts') {
      const num = (v: unknown) => Number(v) || 0
      // magnitude, mirroring 55's day_drift.total — a signed sum would add
      // revenue legs to cost legs and cancel a real +100/−100 drift to "0"
      const driftTotal = (legs: { delta: number }[]) =>
        legs.reduce((s, x) => s + Math.abs(x.delta), 0)
      // mirrors 55's `case when source_module is not null and <> 'finance' and
      // exists (select 1 from core.modules ...)`
      const ownerModules = (m: unknown): string[] =>
        typeof m === 'string' && m !== 'finance' && MODULE_KEYS.includes(m) ? [m] : []
      const today = new Date().toISOString().slice(0, 10)
      const since = new Date(Date.now() - 90 * 864e5).toISOString().slice(0, 10)
      const legsFor = (day: string) => {
        const bills = db.pos_bills.filter(
          (b) => b.status === 'paid' && String(b.paid_at).slice(0, 10) === day)
        const card = bills.reduce((s, b) => s + Math.min(num(b.card_paid), num(b.grand_total)), 0)
        const cash = bills.reduce(
          (s, b) => s + num(b.grand_total) - Math.min(num(b.card_paid), num(b.grand_total)), 0)
        const exps = db.pos_expenses.filter((e) => e.business_date === day)
        return {
          cash, card,
          food: exps.filter((e) => e.kind === 'food').reduce((s, e) => s + num(e.amount), 0),
          labor: exps.filter((e) => e.kind === 'labor').reduce((s, e) => s + num(e.amount), 0),
        }
      }
      const isPosted = (day: string) =>
        db.entries.some((e) => e.source_module === 'pos' && String(e.source_ref).startsWith(`pos:${day}:`))
      const days = [...new Set(db.pos_bills
        .filter((b) => b.status === 'paid' && String(b.paid_at).slice(0, 10) >= since)
        .map((b) => String(b.paid_at).slice(0, 10)))]

      const items: Record<string, unknown>[] = []
      for (const d of days.sort().reverse()) {
        const l = legsFor(d)
        const total = l.cash + l.card + l.food + l.labor
        if (!isPosted(d) && total !== 0)
          items.push({ type: 'unposted_day', severity: 'high', business_date: d, ...l,
            revenue: l.cash + l.card, fix: 'post_day', modules: ['pos'] })
      }
      for (const r of db.expected) {
        if (r.status !== 'open' || !r.due_date || String(r.due_date) >= today) continue
        const daysOverdue = Math.round(
          (Date.parse(today) - Date.parse(String(r.due_date))) / 864e5)
        items.push({ type: 'overdue_expected', severity: daysOverdue > 30 ? 'high' : 'medium',
          expected_id: r.id, direction: r.direction, category: r.category,
          // REMAINING, matching 55_finance_reconciliation.sql. Emitting the full
          // figure here made the preview harness disagree with the real DB on
          // exactly the part-paid fixture (e003: 1800 planned, 600 paid).
          amount: num(r.amount) - num(r.paid_amount ?? 0),
          amount_total: num(r.amount), amount_paid: num(r.paid_amount ?? 0),
          due_date: r.due_date, reason: r.reason, days_overdue: daysOverdue, fix: 'record_payment',
          source_module: r.source_module ?? null, source_ref: r.source_ref ?? null,
          // the module that created the expectation owns chasing it — checked
          // against core.modules exactly as the SQL does, so a retired or
          // misspelled provenance cannot badge a tile that does not exist
          modules: ownerModules(r.source_module) })
      }
      // 2) recompute_drift — compare a booked day's legs against the books
      for (const d of days.sort().reverse()) {
        if (!isPosted(d)) continue
        const l = legsFor(d)
        const bookedFor = (leg: string) =>
          db.entries
            .filter((e) => e.source_module === 'pos' &&
              String(e.source_ref).split(':')[2] === leg &&
              String(e.entry_date) === d)
            .reduce((sum, e) => sum + num(e.amount), 0)
        const legs = (['cash', 'card', 'food', 'labor'] as const)
          .map((leg) => ({ leg, delta: (l[leg] as number) - bookedFor(leg) }))
          .filter((x) => x.delta !== 0)
        const pinned = db.day_pins.some((p) => p.business_date === d)
        if (legs.length && !pinned)
          items.push({ type: 'recompute_drift', severity: 'high', business_date: d,
            legs, total_delta: driftTotal(legs), fix: 'post_day',
            modules: ['pos'] })
      }
      // 4) pinned days — always listed, severity rises only once money has
      //    started piling up behind the freeze (mirrors 55's check 4)
      for (const p of db.day_pins) {
        const d = String(p.business_date)
        const l = legsFor(d)
        const bookedFor = (leg: string) =>
          db.entries
            .filter((e) => e.source_module === 'pos' &&
              String(e.source_ref).split(':')[2] === leg &&
              String(e.entry_date) === d)
            .reduce((sum, e) => sum + num(e.amount), 0)
        const legs = (['cash', 'card', 'food', 'labor'] as const)
          .map((leg) => ({ leg, delta: (l[leg] as number) - bookedFor(leg) }))
          .filter((x) => x.delta !== 0)
        items.push({ type: 'pinned', severity: legs.length ? 'medium' : 'low',
          business_date: d, reason: p.reason, pinned_at: p.pinned_at,
          legs: legs.length ? legs : null,
          total_delta: driftTotal(legs), fix: 'unpin', modules: ['pos'] })
      }
      // the badge counts what needs action — 'low' is listed, never counted
      const live = items.filter((i) => i.severity !== 'low')
      if (rpc[1] === 'reconciliation_counts') {
        // module key -> count, plus finance = the full actionable total
        const counts: Record<string, number> = { finance: live.length }
        for (const i of live)
          for (const m of (i.modules as string[] | undefined) ?? [])
            counts[m] = (counts[m] ?? 0) + 1
        return json(counts)
      }
      return json({ since, generated_at: new Date().toISOString(), count: live.length, items })
    }
    // pos.day_status — posted / auto-corrected / frozen, for the day report
    if (rpc[1] === 'day_status') {
      const { p_date } = (await req.json()) as { p_date: string }
      const refs = db.entries.filter(
        (e) => e.source_module === 'pos' && String(e.source_ref).startsWith(`pos:${p_date}:`))
      const pin = db.day_pins.find((p) => p.business_date === p_date)
      return json({
        posted: refs.length > 0,
        corrected: refs.some((e) => /:r\d+$/.test(String(e.source_ref))),
        pinned: !!pin,
        pin_reason: pin ? pin.reason : null,
      })
    }
    // finance.correction_preview / post_correction — the owner override.
    // Mirrors 56: the target of a POS leg is the WHOLE leg (original + every
    // re-post correction + every override already applied), not the one row.
    if (rpc[1] === 'correction_preview' || rpc[1] === 'post_correction') {
      const body = (await req.json()) as { p_entry: string; p_amount?: number; p_reason?: string }
      const e = db.entries.find((r) => r.id === body.p_entry)
      if (!e) return json({ message: 'לא נמצאה תנועה לתיקון' }, 400)
      const ref = String(e.source_ref)
      const target =
        e.source_module === 'override' ? ref.replace(/^override:/, '').replace(/:c\d+$/, '')
        : e.source_module === 'pos' && ref.startsWith('pos:') ? ref.split(':').slice(0, 3).join(':')
        : `entry:${e.id}`
      const anchor = target.startsWith('entry:')
        ? db.entries.find((r) => r.id === target.slice(6))
        : db.entries.find((r) => r.source_module === 'pos' && r.source_ref === target)
      if (!anchor) return json({ message: 'לא נמצאה התנועה המקורית לתיקון' }, 400)
      const inTarget = (r: Row) =>
        (target.startsWith('entry:')
          ? r.id === anchor.id
          : r.source_module === 'pos' &&
            (r.source_ref === target || String(r.source_ref).startsWith(`${target}:r`))) ||
        (r.source_module === 'override' && String(r.source_ref).startsWith(`override:${target}:c`))
      const current = db.entries.filter(inTarget).reduce((s, r) => s + (Number(r.amount) || 0), 0)
      const posDate = target.startsWith('pos:') ? target.split(':')[1] : null

      if (rpc[1] === 'correction_preview')
        return json({
          target, kind: anchor.kind, category: anchor.category, entry_date: anchor.entry_date,
          current_total: current, pos_date: posDate,
        })

      const amount = Number(body.p_amount)
      const reason = String(body.p_reason ?? '').trim()
      if (!reason) return json({ message: 'תיקון חייב לכלול סיבה' }, 400)
      if (!Number.isFinite(amount) || amount < 0)
        return json({ message: 'סכום התיקון חייב להיות אפס או יותר' }, 400)
      const delta = amount - current
      if (delta === 0) return json({ message: `הסכום כבר ${current}, אין מה לתקן` }, 400)
      const n = db.entries.filter(
        (r) => r.source_module === 'override' &&
          String(r.source_ref).startsWith(`override:${target}:c`)).length
      db.entries.push({
        id: `00000000-0000-4000-8000-${String(++seq).padStart(12, '0')}`,
        kind: anchor.kind, category: anchor.category, amount: delta, payment_method: null,
        entry_date: anchor.entry_date, note: `תיקון בעלים: ${reason}`,
        source_module: 'override', source_ref: `override:${target}:c${n + 1}`,
        event_id: anchor.event_id ?? null,
        created_at: new Date().toISOString(), updated_at: new Date().toISOString(),
      })
      // deliberately NO auto-pin — see 56_finance_override.sql §4
      return json({ entry_id: null, target, previous_total: current, new_total: amount, delta,
        pos_date: posDate })
    }
    if (rpc[1] === 'close_day') {
      // mirror pos.close_day: post day-summary legs into finance entries, idempotent
      const body = (await req.json()) as { p_date: string }
      const day = body.p_date
      // a frozen day is refused by pos.post_day() in the real DB — mirror it, or
      // the pinned-day refusal "passes" in ?preview and only fails on Postgres
      if (db.day_pins.some((p) => p.business_date === day))
        return json({ message: `היום ${day} נעול לאחר תיקון של הבעלים — יש לבטל את הנעילה לפני רישום מחדש` }, 400)
      const bills = db.pos_bills.filter((b) => b.status === 'paid' && String(b.paid_at).slice(0, 10) === day)
      const num = (v: unknown) => Number(v) || 0
      const card = bills.reduce((s, b) => s + Math.min(num(b.card_paid), num(b.grand_total)), 0)
      const cash = bills.reduce((s, b) => s + num(b.grand_total) - Math.min(num(b.card_paid), num(b.grand_total)), 0)
      const exps = db.pos_expenses.filter((e) => e.business_date === day)
      const food = exps.filter((e) => e.kind === 'food').reduce((s, e) => s + num(e.amount), 0)
      const labor = exps.filter((e) => e.kind === 'labor').reduce((s, e) => s + num(e.amount), 0)
      const legs: [string, string, string, number, string | null][] = [
        ['cash', 'income', 'pos', cash, 'cash'],
        ['card', 'income', 'pos', card, 'grow'],
        ['food', 'expense', 'pos_food', food, null],
        ['labor', 'expense', 'pos_labor', labor, null],
      ]
      // plausible preview only — the real delta/correction machinery is the DB's
      // job (pos.close_day); here a leg posts once and re-runs report "no change"
      const posted: Row[] = []
      for (const [leg, kind, category, amount, method] of legs) {
        const ref = `pos:${day}:${leg}`
        if (amount === 0 || db.entries.some((e) => e.source_ref === ref)) continue
        const entry: Row = {
          id: `00000000-0000-4000-8000-${String(++seq).padStart(12, '0')}`,
          kind, category, amount, payment_method: method,
          entry_date: day, note: 'סגירת יום',
          source_module: 'pos', source_ref: ref,
          event_id: null, created_by: user.id,
          created_at: new Date().toISOString(), updated_at: new Date().toISOString(),
        }
        db.entries.unshift(entry)
        posted.push({ leg, amount, entry_id: entry.id, correction: false })
      }
      return json({ date: day, cash, card, food, labor, posted })
    }
    return json(null) // auto_expire and anything else: succeed quietly
  }
  if (path === '/functions/v1/admin-invite') {
    // mirrors supabase/functions/admin-invite: create the user, assign the role
    const body = (await req.json()) as { email: string; role_id: string }
    if (!body.email || !body.role_id) return json({ error: 'missing_fields' }, 400)
    if (!db.roles.some((r) => r.id === body.role_id)) return json({ error: 'unknown_role' }, 400)
    // email_confirmed_at: null mirrors the real invite — the account stays
    // unconfirmed (and so unable to sign in) until the invitee opens the link or
    // an owner confirms it, which is what the users module now surfaces
    const newUser = { user_id: `00000000-0000-4000-8000-${String(++seq).padStart(12, '0')}`, email: body.email, created_at: new Date().toISOString(), banned_until: null, last_sign_in_at: null, email_confirmed_at: null }
    db.admin_users.push(newUser)
    db.user_roles.push({ user_id: newUser.user_id, role_id: body.role_id })
    return json({ invited: true, user_id: newUser.user_id })
  }
  if (path === '/functions/v1/admin-user-ops') {
    // mirrors supabase/functions/admin-user-ops incl. its guard order, so the
    // preview demos the error states too (has_records can't be simulated —
    // the mock has no FK graph)
    const body = (await req.json()) as { action: string; user_id: string }
    const target = db.admin_users.find((u) => u.user_id === body.user_id)
    // set_password/send_reset are deliberately absent: preview has no
    // users.password grant, so the UI never offers them here.
    if (!['delete', 'deactivate', 'reactivate', 'confirm_email'].includes(body.action) || !body.user_id)
      return json({ error: 'missing_fields' }, 400)
    if (body.user_id === user.id) return json({ error: 'self_forbidden' }, 400)
    if (!target) return json({ error: 'user_not_found' }, 404)
    if (!target.email && body.action === 'confirm_email') return json({ error: 'no_email' }, 400)
    // only the two actions that can strip the last active admin (POLICY's
    // NEEDS_SURVIVES) — reactivate and confirm_email can't
    if (body.action === 'delete' || body.action === 'deactivate') {
      const manageRoleIds = db.role_permissions
        .filter((rp) => db.permissions.find((p) => p.id === rp.permission_id)?.key === 'users.manage')
        .map((rp) => rp.role_id)
      const survives = db.user_roles.some(
        (ur) =>
          ur.user_id !== body.user_id &&
          manageRoleIds.includes(ur.role_id) &&
          !(db.admin_users.find((u) => u.user_id === ur.user_id)?.banned_until),
      )
      if (!survives) return json({ error: 'last_admin' }, 400)
    }
    if (body.action === 'delete') {
      db.admin_users = db.admin_users.filter((u) => u.user_id !== body.user_id)
      db.user_roles = db.user_roles.filter((ur) => ur.user_id !== body.user_id)
    } else if (body.action === 'confirm_email') {
      // only when unconfirmed, like confirmIfNeeded() server-side
      target.email_confirmed_at ??= new Date().toISOString()
    } else {
      target.banned_until = body.action === 'deactivate' ? '2126-01-01T00:00:00Z' : null
    }
    return json({ done: true, action: body.action, user_id: body.user_id })
  }

  const rest = path.match(/^\/rest\/v1\/([^/]+)$/)
  if (rest) return handleRest(rest[1], req, url.searchParams)
  return json([], 200)
}

console.info('[preview] Supabase mock active — in-memory fixtures, no network.')
