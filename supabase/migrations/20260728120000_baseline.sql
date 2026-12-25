-- GENERATED FILE — do not edit by hand.
-- Baseline migration: supabase/schema/*.sql concatenated in fresh-install
-- (filename-sort) order. Regenerate after any schema change:
--   node supabase/tests/build-baseline.mjs --write
-- Guarded in CI by `--check`. See build-baseline.mjs for why.

-- Bootstrap window (added by build-baseline.mjs — NOT from schema/*.sql):
set levyam.bootstrap = 'on';

-- =====================================================================
-- schema/00_core.sql
-- =====================================================================
-- =====================================================================
--  Lev Yam platform — CORE identity & permissions schema
--  Run ONCE in the Supabase SQL editor, BEFORE any module schema.
--
--  Model:  role -> module -> action  (RBAC)
--    core.roles            who someone is        (owner / manager / staff / viewer)
--    core.modules          launcher registry     (users / pos / ...)
--    core.permissions      a capability key      ('pos.refund', 'users.manage', ...)
--    core.role_permissions which roles get which permissions
--    core.user_roles       which auth.users have which roles
--
--  The DATABASE is the real guard: every module's RLS policies call
--  core.has_permission('<module>.<action>'). The UI only mirrors this.
--
--  After applying: add `core` to  Project Settings -> API -> Exposed schemas.
-- =====================================================================

create schema if not exists core;

-- ---------------------------------------------------------------------
--  Catalog tables
-- ---------------------------------------------------------------------
create table if not exists core.roles (
  id       uuid primary key default gen_random_uuid(),
  key      text not null unique,          -- 'owner', 'manager', ... (stable id, never renamed)
  label_he text,                          -- bilingual display labels (HE default + Levantine AR),
  label_ar text,                          --   the single source of a role's name (editable in the users module)
  sort     int  not null default 100
);
-- existing installs: create-if-not-exists is a no-op above, so add the bilingual
-- columns explicitly (idempotent). The legacy single-language `label` column is
-- migrated into these and dropped in the seed section below.
alter table core.roles add column if not exists label_he text;
alter table core.roles add column if not exists label_ar text;
-- ...and relax the legacy `label` NOT NULL first, so the label-less seed insert
-- below succeeds on a pre-bilingual DB (ON CONFLICT DO NOTHING does not suppress
-- a NOT NULL violation — it's checked before the conflict resolves). Guarded so
-- it's a no-op once `label` has been dropped / on fresh installs.
do $$
begin
  if exists (select 1 from information_schema.columns
             where table_schema = 'core' and table_name = 'roles' and column_name = 'label') then
    alter table core.roles alter column label drop not null;
  end if;
end $$;

create table if not exists core.modules (
  id      uuid primary key default gen_random_uuid(),
  key     text not null unique,        -- 'users', 'pos', 'crm', ...
  label   text not null,
  icon    text,                        -- emoji or icon name for the launcher
  enabled boolean not null default true,
  sort    int  not null default 100
);

create table if not exists core.permissions (
  id     uuid primary key default gen_random_uuid(),
  key    text not null unique,         -- '<module>.<action>', e.g. 'pos.refund'
  module text not null references core.modules(key) on update cascade,
  action text not null,                -- 'view', 'create', 'refund', 'manage', ...
  label  text not null
);

create table if not exists core.role_permissions (
  role_id       uuid not null references core.roles(id)       on delete cascade,
  permission_id uuid not null references core.permissions(id) on delete cascade,
  primary key (role_id, permission_id)
);

create table if not exists core.user_roles (
  user_id uuid not null references auth.users(id) on delete cascade,
  role_id uuid not null references core.roles(id) on delete cascade,
  primary key (user_id, role_id)
);

-- ---------------------------------------------------------------------
--  Permission helpers  (SECURITY DEFINER so they bypass RLS to read
--  the current user's roles; search_path locked for safety)
-- ---------------------------------------------------------------------
-- The permission check, parameterized by user_id — the single source of truth
-- for "does this user hold this permission." Server-side (service-role) callers
-- with no auth.uid() session (e.g. the admin-invite Edge Function checking the
-- *inviting* user) call this directly; has_permission() below is the auth.uid()
-- convenience wrapper every RLS policy uses.
create or replace function core.has_permission_for(target_user uuid, perm_key text)
returns boolean
language sql stable security definer
set search_path = core, public
as $$
  select exists (
    select 1
    from core.user_roles ur
    join core.role_permissions rp on rp.role_id = ur.role_id
    join core.permissions p       on p.id = rp.permission_id
    where ur.user_id = target_user
      and p.key = perm_key
  );
$$;

create or replace function core.has_permission(perm_key text)
returns boolean
language sql stable security definer
set search_path = core, public
as $$
  select core.has_permission_for(auth.uid(), perm_key);
$$;

-- Permission gate for SECURITY DEFINER functions — the ONE denial format
-- (added 2026-07-15; use this instead of minting per-module inline checks).
-- Client JWTs (anon / authenticated) are checked: anon's auth.uid() is null,
-- so has_permission() is false and it raises. Callers with no client JWT —
-- the SQL editor, management-API scripts, service_role (Edge Functions) —
-- pass: they already run with elevated trust, and permission-checking them
-- against core.user_roles is meaningless (no uid). Bilingual message per
-- ARCHITECTURE.md invariant 5 (these surface in the UI).
create or replace function core.require(perm_key text)
returns void
language plpgsql security definer
set search_path = core, public
as $$
declare
  jwt_role text := coalesce(
    nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role', '');
begin
  if jwt_role not in ('anon', 'authenticated') then
    return;
  end if;
  if not core.has_permission(perm_key) then
    raise exception using message =
      'אין הרשאה (' || perm_key || ') / لا توجد صلاحية (' || perm_key || ')';
  end if;
end;
$$;

-- All permission keys the current user holds (UI loads this once, then gates locally).
-- COUPLING NOTE: the users module derives this same roles→grants union
-- client-side (by-user lens + view-as preview, modules/users/UsersAdmin.tsx).
-- If this function ever gains logic beyond the plain role join (per-user
-- overrides, deny rules), update those derivations too.
create or replace function core.my_permissions()
returns text[]
language sql stable security definer
set search_path = core, public
as $$
  select coalesce(array_agg(distinct p.key), '{}')
  from core.user_roles ur
  join core.role_permissions rp on rp.role_id = ur.role_id
  join core.permissions p       on p.id = rp.permission_id
  where ur.user_id = auth.uid();
$$;

-- Modules the current user may open (has '<module>.view') — drives the launcher.
-- COUPLING NOTE: the launcher's view-as preview narrows this function's result
-- with the same '<key>.view' rule client-side (shell/Launcher.tsx). If the
-- visibility rule here ever changes, update that filter too.
create or replace function core.my_modules()
returns setof core.modules
language sql stable security definer
set search_path = core, public
as $$
  select m.*
  from core.modules m
  where m.enabled
    and core.has_permission(m.key || '.view')
  order by m.sort, m.label;
$$;

-- Admin: list all auth users with their assigned role keys + last sign-in.
-- auth.users is not client-queryable, so this SECURITY DEFINER fn exposes a safe slice,
-- gated by 'users.manage' OR 'users.view' (view-only holders get the same read data;
-- the UI's canManage flag already disables every mutating control for them).
-- drop-first: adding last_sign_in_at (2026-07-16) then banned_until (2026-07-16,
-- delete/deactivate initiative) then email_confirmed_at (2026-07-30) changed the
-- return type, which `create or replace` refuses; the blanket grant below
-- re-covers it on re-run.
-- email_confirmed_at is exposed because an unconfirmed address can't sign in at
-- all while the project runs with mailer_autoconfirm off (GoTrue answers the
-- password grant with email_not_confirmed) — so "invited but never accepted" is
-- an admin-actionable account state, not a cosmetic detail. The users module
-- surfaces it on the row and offers confirm_email (admin-user-ops).
drop function if exists core.admin_list_users();
create function core.admin_list_users()
returns table (user_id uuid, email text, created_at timestamptz,
               last_sign_in_at timestamptz, banned_until timestamptz,
               email_confirmed_at timestamptz, roles text[])
language sql stable security definer
set search_path = core, public, auth
as $$
  select u.id, u.email, u.created_at, u.last_sign_in_at, u.banned_until,
         u.email_confirmed_at,
         coalesce(array_agg(r.key order by r.sort) filter (where r.key is not null), '{}')
  from auth.users u
  left join core.user_roles ur on ur.user_id = u.id
  left join core.roles r       on r.id = ur.role_id
  where core.has_permission('users.manage') or core.has_permission('users.view')
  group by u.id, u.email, u.created_at, u.last_sign_in_at, u.banned_until,
           u.email_confirmed_at
  order by u.created_at;
$$;

-- ---------------------------------------------------------------------
--  Last-admin lockout guard
--  Refuses any statement that would leave zero users holding 'users.manage' —
--  fires AFTER the statement (sees the resulting state) so a bulk delete/update
--  is checked once for its net effect; raising here rolls back the whole
--  statement. HE+AR message (ARCHITECTURE.md invariant 5: bilingual, anything
--  user-facing — this surfaces as a Postgres error in the UI).
-- ---------------------------------------------------------------------
create or replace function core.guard_users_manage_survives()
returns trigger
language plpgsql security definer
set search_path = core, public
as $$
begin
  -- Bootstrap bypass. A from-scratch install (local stack / new staging project)
  -- applies the whole schema in one migration BEFORE any admin user is seeded —
  -- the roles/permissions writes here would otherwise trip this guard with no
  -- admin yet to find (prod never hits this: it only ever re-runs these files
  -- with an owner already present). Allow ONLY when the bootstrap flag is set
  -- AND the session did NOT log in through the data API. session_user is the
  -- login role and is immune to this function's SECURITY DEFINER context (and
  -- to SET ROLE): migrations connect as `postgres`, while every runtime request
  -- comes through PostgREST as `authenticator` (then SET ROLE authenticated/
  -- anon/service_role). So a client can set the flag but never satisfy the
  -- session_user check — it can never bypass the guard.
  if current_setting('levyam.bootstrap', true) = 'on'
     and session_user not in ('authenticator', 'authenticated', 'anon') then
    return null;
  end if;
  if not exists (
    select 1
    from core.user_roles ur
    join core.role_permissions rp on rp.role_id = ur.role_id
    join core.permissions p       on p.id = rp.permission_id
    where p.key = 'users.manage'
  ) then
    raise exception using message =
      'לא ניתן לבצע פעולה זו — לפחות משתמש אחד חייב להחזיק בהרשאת ניהול משתמשים (users.manage)'
      || ' / لا يمكن تنفيذ هذا الإجراء — يجب أن يحتفظ مستخدم واحد على الأقل بصلاحية إدارة المستخدمين (users.manage)';
  end if;
  return null; -- AFTER trigger (statement- and row-level): return value is ignored
end;
$$;

drop trigger if exists trg_user_roles_guard_manage on core.user_roles;
create trigger trg_user_roles_guard_manage
  after delete or update on core.user_roles
  for each statement execute function core.guard_users_manage_survives();

-- Deleting an auth.users row cascades into user_roles, and (same Postgres rule
-- as the roles/permissions note below) FK-cascaded child deletes never fire the
-- child's STATEMENT-level trigger — so hard-deleting the last admin's account
-- (admin-user-ops Edge Function) would bypass the guard above. This ROW-level
-- twin closes that hole: AFTER ROW triggers are queued to the end of the
-- outer statement, so it checks the same net state. Delete-only on purpose —
-- a DELETE can only shrink the holder set, so per-row checks can't false-
-- positive, and apply_role_permissions' adds-before-removes statement
-- semantics (on role_permissions) are untouched.
drop trigger if exists trg_user_roles_guard_manage_row on core.user_roles;
create trigger trg_user_roles_guard_manage_row
  after delete on core.user_roles
  for each row execute function core.guard_users_manage_survives();

drop trigger if exists trg_role_permissions_guard_manage on core.role_permissions;
create trigger trg_role_permissions_guard_manage
  after delete or update on core.role_permissions
  for each statement execute function core.guard_users_manage_survives();

-- Deleting a role/permission row cascades into role_permissions/user_roles,
-- but Postgres does NOT fire statement-level triggers for FK-cascaded deletes
-- on the child tables — so the role_permissions guard above never sees a
-- cascade. These direct triggers on the parent tables close that hole: they
-- run AFTER the user's own statement, when the cascade has already landed,
-- so the guard checks the true net state. (For permissions, a key rename
-- also touches no other table — same trigger covers it.)
drop trigger if exists trg_permissions_guard_manage on core.permissions;
create trigger trg_permissions_guard_manage
  after update or delete on core.permissions
  for each statement execute function core.guard_users_manage_survives();

drop trigger if exists trg_roles_guard_manage on core.roles;
create trigger trg_roles_guard_manage
  after update or delete on core.roles
  for each statement execute function core.guard_users_manage_survives();

-- A role still assigned to any user must not be deleted out from under them:
-- the FK cascade would strip it from those users, leaving anyone whose only
-- role it was with zero roles and zero permissions. Block the delete (BEFORE,
-- so it fires ahead of the cascade) and make the owner un-assign it first.
-- NOTE: this BEFORE guard now *shadows* the trg_roles_guard_manage DELETE
-- branch above — any role whose deletion could strip the last users.manage
-- holder must be assigned to someone, so this raises 'role_in_use' first. The
-- last-admin trigger's role-DELETE path is therefore defense-in-depth only
-- (it still guards role UPDATEs and permission/role_permission changes); if
-- this in-use guard is ever relaxed, that path becomes load-bearing again.
create or replace function core.guard_role_not_in_use()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from core.user_roles where role_id = old.id) then
    raise exception 'role_in_use' using errcode = 'P0001';
  end if;
  return old;
end $$;

drop trigger if exists trg_roles_guard_in_use on core.roles;
create trigger trg_roles_guard_in_use
  before delete on core.roles
  for each row execute function core.guard_role_not_in_use();

-- ---------------------------------------------------------------------
--  Audit log — who changed which role/permission grant, and when.
--  Trigger-written only: 'authenticated' has no insert/update/delete grant on
--  this table (see grants below), so the security-definer trigger function
--  (running as the table owner) is the only writer. Read gated to users.manage —
--  scoped to the identity tables audited today; a future module attaching this
--  trigger to its own schema needs its own read policy (module-manage, not
--  users.manage), since this table has no per-row module scoping.
-- ---------------------------------------------------------------------
create table if not exists core.audit_log (
  id         uuid primary key default gen_random_uuid(),
  at         timestamptz not null default now(),
  actor      uuid default auth.uid(),
  action     text not null,   -- 'insert' | 'update' | 'delete'
  table_name text not null,
  row_data   jsonb not null
);

alter table core.audit_log enable row level security;

drop policy if exists core_audit_log_read on core.audit_log;
create policy core_audit_log_read on core.audit_log for select to authenticated
  using ((select core.has_permission('users.manage')));

create or replace function core.write_audit_log()
returns trigger
language plpgsql security definer
set search_path = core, public
as $$
begin
  -- auth.uid() is null for service-role callers (Edge Functions) — they set
  -- levyam.audit_actor (see core.admin_assign_role) so the real actor still
  -- lands here instead of a blank actor on the one write path that most needs it.
  insert into core.audit_log (actor, action, table_name, row_data)
  values (
    coalesce(nullif(current_setting('levyam.audit_actor', true), '')::uuid, auth.uid()),
    lower(tg_op), tg_table_name,
    case when tg_op = 'DELETE' then to_jsonb(old) else to_jsonb(new) end
  );
  return case when tg_op = 'DELETE' then old else new end;
end;
$$;

drop trigger if exists trg_audit_user_roles on core.user_roles;
create trigger trg_audit_user_roles
  after insert or update or delete on core.user_roles
  for each row execute function core.write_audit_log();

drop trigger if exists trg_audit_role_permissions on core.role_permissions;
create trigger trg_audit_role_permissions
  after insert or update or delete on core.role_permissions
  for each row execute function core.write_audit_log();

drop trigger if exists trg_audit_roles on core.roles;
create trigger trg_audit_roles
  after insert or update or delete on core.roles
  for each row execute function core.write_audit_log();

drop trigger if exists trg_audit_permissions on core.permissions;
create trigger trg_audit_permissions
  after insert or update or delete on core.permissions
  for each row execute function core.write_audit_log();

drop trigger if exists trg_audit_modules on core.modules;
create trigger trg_audit_modules
  after insert or update or delete on core.modules
  for each row execute function core.write_audit_log();

-- Apply a batch of permission-matrix edits atomically — the users module's
-- explicit Save calls this once instead of sequencing REST writes, so a
-- half-applied matrix is impossible (any failure rolls the whole batch back).
-- SECURITY INVOKER on purpose: RLS still gates every row (users.manage), and
-- the last-admin guard fires per statement. Adds run before removes so moving
-- users.manage between roles never passes through a zero-holders state.
create or replace function core.apply_role_permissions(p_adds jsonb default '[]', p_removes jsonb default '[]')
returns void
language plpgsql
set search_path = core, public
as $$
begin
  -- loud up-front check: without it, a caller whose users.manage was revoked
  -- mid-session gets a silent success on a removes-only batch (RLS turns the
  -- deletes into 0-row noops while inserts would at least raise 42501)
  perform core.require('users.manage');
  insert into core.role_permissions (role_id, permission_id)
  select (e->>'role_id')::uuid, (e->>'permission_id')::uuid
  from jsonb_array_elements(p_adds) e
  on conflict do nothing;

  delete from core.role_permissions rp
  using jsonb_array_elements(p_removes) e
  where rp.role_id       = (e->>'role_id')::uuid
    and rp.permission_id = (e->>'permission_id')::uuid;
end;
$$;

-- Assign a role on behalf of a verified actor — for service-role callers
-- (the admin-invite Edge Function) that have no auth.uid() session of their
-- own. p_actor must already be verified by the caller (re-checking
-- users.manage here would be redundant with the Edge Function's own check,
-- which runs first); this function's only job is making sure that actor,
-- not a blank one, lands in the audit log for the insert it performs.
create or replace function core.admin_assign_role(p_user_id uuid, p_role_id uuid, p_actor uuid)
returns void
language plpgsql security definer
set search_path = core, public
as $$
begin
  perform set_config('levyam.audit_actor', p_actor::text, true);
  insert into core.user_roles (user_id, role_id) values (p_user_id, p_role_id)
  on conflict do nothing;
end;
$$;

-- "Would users.manage still have an active holder if p_user were gone?"
-- The admin-user-ops Edge Function's lockout check: the ONLY enforcement for
-- deactivate (a GoTrue ban touches no core table, so no trigger can see it —
-- banned holders are excluded here for the same reason), and a friendly
-- pre-check for delete (the row-level guard trigger above stays the real
-- guard there). service_role-only, like has_permission_for: it answers
-- questions about arbitrary users.
create or replace function core.users_manage_survives_without(p_user uuid)
returns boolean
language sql stable security definer
set search_path = core, public, auth
as $$
  select exists (
    select 1
    from core.user_roles ur
    join core.role_permissions rp on rp.role_id = ur.role_id
    join core.permissions p       on p.id = rp.permission_id
    join auth.users u             on u.id = ur.user_id
    where p.key = 'users.manage'
      and ur.user_id <> p_user
      and (u.banned_until is null or u.banned_until <= now())
  );
$$;

-- Audit writer for auth-level user lifecycle events (delete / deactivate /
-- reactivate). Needed because those act through the GoTrue admin API on its
-- own connection: `levyam.audit_actor` can't reach the cascade-fired audit
-- rows of a delete, and a ban touches no audited table at all. Same trust
-- model as admin_assign_role: p_actor is verified by the Edge Function first,
-- so this must never be callable by authenticated (revoked below).
create or replace function core.admin_audit_user_event(p_actor uuid, p_action text, p_data jsonb)
returns void
language sql security definer
set search_path = core, public
as $$
  insert into core.audit_log (actor, action, table_name, row_data)
  values (p_actor, p_action, 'auth.users', p_data);
$$;

-- ---------------------------------------------------------------------
--  Row-Level Security
--    Catalog (roles/modules/permissions/role_permissions): any signed-in
--    user may READ; only 'users.manage' may WRITE.
--    user_roles: a user reads their own; 'users.manage' reads/writes all.
-- ---------------------------------------------------------------------
alter table core.roles            enable row level security;
alter table core.modules          enable row level security;
alter table core.permissions      enable row level security;
alter table core.role_permissions enable row level security;
alter table core.user_roles       enable row level security;

-- (select ...) wrapper on has_permission()/auth.uid() = one InitPlan eval per
-- statement, not per row — see MODULE-TEMPLATE.md §1.
drop policy if exists core_roles_read       on core.roles;
drop policy if exists core_modules_read     on core.modules;
drop policy if exists core_perms_read       on core.permissions;
drop policy if exists core_role_perms_read  on core.role_permissions;
drop policy if exists core_roles_write      on core.roles;
drop policy if exists core_modules_write    on core.modules;
drop policy if exists core_perms_write      on core.permissions;
drop policy if exists core_role_perms_write on core.role_permissions;
drop policy if exists core_user_roles_read  on core.user_roles;
drop policy if exists core_user_roles_write on core.user_roles;

-- catalog: read for all authenticated
create policy core_roles_read       on core.roles            for select to authenticated using (true);
create policy core_modules_read     on core.modules          for select to authenticated using (true);
create policy core_perms_read       on core.permissions      for select to authenticated using (true);
create policy core_role_perms_read  on core.role_permissions for select to authenticated using (true);

-- catalog: write only for users.manage
create policy core_roles_write      on core.roles            for all to authenticated
  using ((select core.has_permission('users.manage'))) with check ((select core.has_permission('users.manage')));
create policy core_modules_write    on core.modules          for all to authenticated
  using ((select core.has_permission('users.manage'))) with check ((select core.has_permission('users.manage')));
create policy core_perms_write      on core.permissions      for all to authenticated
  using ((select core.has_permission('users.manage'))) with check ((select core.has_permission('users.manage')));
create policy core_role_perms_write on core.role_permissions for all to authenticated
  using ((select core.has_permission('users.manage'))) with check ((select core.has_permission('users.manage')));

-- user_roles: read own OR if you manage users
create policy core_user_roles_read  on core.user_roles for select to authenticated
  using (user_id = (select auth.uid()) or (select core.has_permission('users.manage')));
-- user_roles: only users.manage may assign/revoke
create policy core_user_roles_write on core.user_roles for all to authenticated
  using ((select core.has_permission('users.manage'))) with check ((select core.has_permission('users.manage')));

-- ---------------------------------------------------------------------
--  Grants  (RLS still applies on top of these)
-- ---------------------------------------------------------------------
grant usage on schema core to authenticated;
grant select on all tables in schema core to authenticated;
-- DML on every table the *_write policies cover, so an admin (users.manage) can actually
-- write. RLS still gates each statement; the grant just unblocks the privilege layer.
grant insert, update, delete on
  core.roles, core.modules, core.permissions, core.role_permissions, core.user_roles
  to authenticated;
grant execute on all functions in schema core to authenticated;
-- Close the PUBLIC-execute bug CLASS, not just today's instances: Postgres
-- grants EXECUTE to PUBLIC by default on every function create, so a
-- per-function `revoke ... from authenticated` is a silent no-op while PUBLIC
-- stands — that is exactly how the admin_assign_role self-grant-owner hole
-- reached prod (found + closed 2026-07-16, delete/deactivate initiative).
-- Stripping PUBLIC once here means any future service-role-only definer
-- function is locked down by default; the explicit `to authenticated` grant
-- above is what keeps the legitimately-callable functions reachable, and no
-- core function is meant to be anon-callable (core is login-gated).
revoke execute on all functions in schema core from public;
-- admin_assign_role trusts its p_actor argument completely (no internal
-- permission check — see its comment) and is SECURITY DEFINER, so it must
-- NOT be callable by authenticated (the blanket grant above would otherwise
-- let anyone hand themselves the owner role); service_role only, and only
-- the already-permission-checked admin-invite function calls it. The explicit
-- per-function revokes below are defense-in-depth + documentation on top of
-- the blanket revoke — they also strip authenticated's explicit grant.
revoke execute on function core.admin_assign_role(uuid, uuid, uuid) from public, authenticated;
-- has_permission_for(target_user, ...) answers for ANY user, not just the
-- caller (unlike has_permission(), which is auth.uid()-bound) — without this
-- revoke, the blanket grant above would let any signed-in user probe a
-- coworker's permissions (e.g. fingerprint who holds users.manage) via RPC,
-- bypassing the RLS that otherwise restricts that to users.manage holders.
-- Server-side (service-role) callers only, per its own comment. (from public:
-- see the admin_assign_role revoke note — `from authenticated` alone is a no-op.)
revoke execute on function core.has_permission_for(uuid, text) from public, authenticated;
-- Same reasoning for the admin-user-ops helpers: one probes an arbitrary
-- user's permissions, the other writes audit rows with a caller-supplied actor.
revoke execute on function core.users_manage_survives_without(uuid) from public, authenticated;
revoke execute on function core.admin_audit_user_event(uuid, text, jsonb) from public, authenticated;

-- service_role has no default grants on core (see MODULE-TEMPLATE.md §1's
-- "admin/import work runs through the management API" default) — narrow,
-- explicit, function-scoped grants for what admin-invite genuinely needs are
-- the established exception (same pattern as 01_passkeys.sql's passkeys/
-- webauthn_challenges grants for passkey-verify).
grant usage on schema core to service_role;
grant select on core.roles to service_role;
grant execute on function core.has_permission_for(uuid, text) to service_role;
grant execute on function core.admin_assign_role(uuid, uuid, uuid) to service_role;
-- admin-user-ops (delete / deactivate / reactivate users)
grant execute on function core.users_manage_survives_without(uuid) to service_role;
grant execute on function core.admin_audit_user_event(uuid, text, jsonb) to service_role;

-- =====================================================================
--  SEED DATA  (idempotent — safe to re-run)
-- =====================================================================
insert into core.roles (key, label_he, label_ar, sort) values
  ('owner',   'בעלים', 'مالك',   10),
  ('manager', 'ניהול', 'إدارة',  20),
  ('staff',   'צוות',  'طاقم',   30),
  ('viewer',  'צפייה', 'مشاهدة', 40)
on conflict (key) do nothing;
-- Backfill bilingual labels for built-ins ONLY where not already set — a re-run
-- must never clobber an owner's rename (built-ins are renameable). New installs
-- already have them from the insert above; this fills pre-bilingual prod rows.
update core.roles r set label_he = d.he, label_ar = d.ar
from (values
  ('owner',   'בעלים', 'مالك'),
  ('manager', 'ניהול', 'إدارة'),
  ('staff',   'צוות',  'طاقم'),
  ('viewer',  'צפייה', 'مشاهدة')
) as d(key, he, ar)
where r.key = d.key and (r.label_he is null or r.label_ar is null);
-- Retire the legacy single-language `label` column: bilingual label_he/label_ar
-- are now the one source of a role's name. Guarded so it's a no-op on fresh
-- installs (no `label` column) and idempotent on re-run (already dropped).
-- Custom roles created before the bilingual columns land carry their old name
-- forward via coalesce. plpgsql defers planning the guarded statements, so the
-- reference to `label` never errors when the column is already gone.
do $$
begin
  if exists (select 1 from information_schema.columns
             where table_schema = 'core' and table_name = 'roles' and column_name = 'label') then
    update core.roles set label_he = coalesce(label_he, label),
                          label_ar = coalesce(label_ar, label)
      where label_he is null or label_ar is null;
    alter table core.roles drop column label;
  end if;
end $$;

-- Each module seeds its own core.modules row, permission keys, and role grants
-- in its own schema file (20_finance / 30_quotes / 40_events / 42_pos_platform) —
-- this file seeds only what the core identity module itself owns. The Phase-0
-- placeholder pos.* seeds that used to live here were retired by
-- 42_pos_platform.sql (pos.create_bill / pos.refund deleted from prod); keeping
-- them out of this file keeps a re-run from resurrecting them.
insert into core.modules (key, label, icon, sort) values
  ('users', 'Users & Permissions', '🔐', 10)
on conflict (key) do nothing;

insert into core.permissions (key, module, action, label) values
  ('users.view',        'users', 'view',        'View users & roles'),
  ('users.manage',      'users', 'manage',      'Manage users, roles & permissions'),
  ('users.delete',      'users', 'delete',      'Delete or deactivate users'),
  ('users.password',    'users', 'password',    'Set or reset user passwords')
on conflict (key) do nothing;

-- role -> permission grants
--   owner:   everything seeded so far (module files re-grant for their own keys)
--   manager: see users (module files grant the rest)
insert into core.role_permissions (role_id, permission_id)
select r.id, p.id from core.roles r, core.permissions p
where r.key = 'owner'
on conflict do nothing;

insert into core.role_permissions (role_id, permission_id)
select r.id, p.id from core.roles r join core.permissions p on p.key in
  ('users.view')
where r.key = 'manager'
on conflict do nothing;

-- ---------------------------------------------------------------------
--  BOOTSTRAP THE FIRST OWNER
--  After creating your first user in Auth, run (replace the email):
--
--    insert into core.user_roles (user_id, role_id)
--    select u.id, r.id
--    from auth.users u, core.roles r
--    where u.email = 'you@levyam.com' and r.key = 'owner'
--    on conflict do nothing;
-- ---------------------------------------------------------------------

-- =====================================================================
-- schema/01_passkeys.sql
-- =====================================================================
-- =====================================================================
--  Lev Yam platform — PASSKEYS (WebAuthn / Face ID) for core auth
--  Run AFTER 00_core.sql, in the Supabase SQL editor.
--
--  Two tables in `core`:
--    core.passkeys             stored WebAuthn credentials (public keys)
--    core.webauthn_challenges  short-lived register/login challenges
--
--  Writes happen ONLY from the `passkey-verify` Edge Function (service role,
--  bypasses RLS). Clients may read/delete their OWN passkeys; challenges are
--  never client-accessible.
-- =====================================================================

create table if not exists core.passkeys (
  id           text primary key,                       -- credential ID (base64url)
  user_id      uuid not null references auth.users(id) on delete cascade,
  public_key   text not null,                          -- COSE public key (base64url)
  counter      bigint not null default 0,
  transports   text[],
  label        text,                                   -- device label, e.g. 'MacBook'
  created_at   timestamptz not null default now(),
  last_used_at timestamptz
);
create index if not exists passkeys_user_id_idx on core.passkeys (user_id);

create table if not exists core.webauthn_challenges (
  id         uuid primary key default gen_random_uuid(),
  challenge  text not null,
  user_id    uuid references auth.users(id) on delete cascade,  -- set for 'register'
  kind       text not null check (kind in ('register', 'login')),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '5 minutes')
);

-- ---------------------------------------------------------------------
--  RLS
-- ---------------------------------------------------------------------
alter table core.passkeys            enable row level security;
alter table core.webauthn_challenges enable row level security;

-- passkeys: a user sees & removes only their own. Inserts/updates come from the
-- Edge Function (service role) — no write policy is granted to clients.
-- (select auth.uid()) rather than bare auth.uid(): the planner evaluates it once
-- per statement (InitPlan) instead of per row — see MODULE-TEMPLATE.md §1.
drop policy if exists passkeys_read_own   on core.passkeys;
drop policy if exists passkeys_delete_own on core.passkeys;
create policy passkeys_read_own   on core.passkeys for select to authenticated
  using (user_id = (select auth.uid()));
create policy passkeys_delete_own on core.passkeys for delete to authenticated
  using (user_id = (select auth.uid()));

-- challenges: RLS on, ZERO policies => no client (anon/authenticated) access at all.
-- Only the service role (Edge Function) touches this table.

-- Clients may read/delete their own passkeys; challenges get nothing.
grant select, delete on core.passkeys to authenticated;
-- (intentionally NO grant on core.webauthn_challenges for clients)
-- ...and say so in SQL, not just in a comment. `00_core.sql` ends with
-- `grant select on all tables in schema core to authenticated` — which is
-- ORDER-DEPENDENT: on a fresh install it covers only what existed then, but
-- re-running that file (which is how prod has always been maintained) sweeps up
-- everything later files added, including this table. Found live on prod by
-- supabase/tests/audit-grants.mjs 2026-08-12. Harmless today only because RLS is
-- on with zero policies (default deny) — this revoke is the layer that should
-- not have been relying on that.
revoke all on core.webauthn_challenges from authenticated, anon;

-- The passkey-verify Edge Function runs as service_role. BYPASSRLS skips policies
-- but NOT table grants, and a custom schema isn't auto-granted — so grant explicitly.
grant usage on schema core to service_role;
grant select, insert, update, delete on core.passkeys, core.webauthn_challenges to service_role;

-- ---------------------------------------------------------------------
--  Housekeeping: drop expired challenges. Call opportunistically from the
--  Edge Function, or schedule via pg_cron if available.
-- ---------------------------------------------------------------------
create or replace function core.purge_expired_challenges()
returns void
language sql security definer
set search_path = core, public
as $$
  delete from core.webauthn_challenges where expires_at < now();
$$;
-- Created AFTER 00_core.sql's `revoke execute on all functions in schema core
-- from public`, so that sweep never covered it — a fresh install leaves this
-- SECURITY DEFINER function anon-executable. The blanket revoke only protects
-- functions that already exist when it runs; every function added later needs
-- its own. (Impact is low — it deletes only already-expired rows — but the
-- pattern is exactly how the 2026-08-05 escalation happened.)
revoke all on function core.purge_expired_challenges() from public, anon, authenticated;
grant execute on function core.purge_expired_challenges() to service_role;

-- =====================================================================
-- schema/10_pos.sql
-- =====================================================================
-- =====================================================================
--  Lev Yam POS — analytics-ready schema (idempotent: safe to re-run in the SQL editor)
--  Tables:  pos_tables (live), pos_bills (paid), pos_bill_items (lines)
--  RPC:     pos_close_table, pos_reopen_bill
--  Views:   v_sales_daily, v_item_sales, v_category_sales, v_sales_hourly
-- =====================================================================

-- 1) LIVE OPEN TABLES — operational state, syncs across devices
create table if not exists public.pos_tables (
  id              text primary key,
  num             int,
  name            text,
  guests_adults   int  not null default 0,
  guests_children int  not null default 0,
  pricing_mode    text not null default 'open_house',   -- 'open_house' | 'a_la_carte'
  opened_at       timestamptz not null default now(),
  items           jsonb not null default '[]'::jsonb,    -- live cart (drives the UI)
  updated_at      timestamptz not null default now()
);

-- 2) BILLS — one row per paid bill (money + timing)
create table if not exists public.pos_bills (
  id               text primary key,
  table_num        int,
  name             text,
  status           text not null default 'paid',         -- 'paid' | 'voided'
  closed_by        text,                                  -- for future per-staff analytics
  guests_adults    int  not null default 0,
  guests_children  int  not null default 0,
  headcount        int  generated always as (guests_adults + guests_children) stored,
  pricing_mode     text not null default 'open_house',
  opened_at        timestamptz,
  paid_at          timestamptz not null default now(),
  duration_minutes int  generated always as
        ((greatest(0, extract(epoch from (paid_at - opened_at)) / 60))::int) stored,
  items_count      int     not null default 0,
  oh_charge        numeric not null default 0,            -- open-house cover portion
  extras_total     numeric not null default 0,            -- a la carte / extras portion
  menu_value       numeric not null default 0,            -- all items valued at menu price
  discount         numeric not null default 0,            -- taken off the gross bill
  grand_total      numeric not null default 0,            -- net amount charged (gross − discount)
  tip              numeric not null default 0,            -- overpayment kept as tip (on top of grand_total)
  cash_paid        numeric not null default 0,
  card_paid        numeric not null default 0,
  paid_total       numeric generated always as (cash_paid + card_paid) stored, -- = grand_total + tip
  items            jsonb   not null default '[]'::jsonb,  -- snapshot for re-open / receipt
  archived_at      timestamptz,                           -- hidden from day view, kept for analytics
  created_at       timestamptz not null default now()
);
create index if not exists pos_bills_paid_at_idx on public.pos_bills (paid_at);
create index if not exists pos_bills_status_idx  on public.pos_bills (status);

-- MIGRATION for an existing live DB (safe to re-run; no-op on a fresh setup):
alter table public.pos_bills add column if not exists discount numeric not null default 0;
alter table public.pos_bills add column if not exists tip      numeric not null default 0;

-- 3) BILL ITEMS — one row per item line (item-level analytics)
create table if not exists public.pos_bill_items (
  id             bigint generated always as identity primary key,
  bill_id        text not null references public.pos_bills(id) on delete cascade,
  table_num      int,
  paid_at        timestamptz not null default now(),
  item_name      text not null,
  category       text,
  is_open_house  boolean not null default false,
  is_custom      boolean not null default false,
  unit_price     numeric not null default 0,
  qty            int     not null default 0,
  line_total     numeric generated always as (unit_price * qty) stored
);
create index if not exists pos_bill_items_paid_at_idx   on public.pos_bill_items (paid_at);
create index if not exists pos_bill_items_item_name_idx on public.pos_bill_items (item_name);
create index if not exists pos_bill_items_bill_id_idx   on public.pos_bill_items (bill_id);

-- 3b) DAILY COSTS — chef logs food/receipts, manager logs labor; tagged to a business date
create table if not exists public.pos_expenses (
  id            bigint generated always as identity primary key,
  business_date date not null,
  kind          text not null,                 -- 'food' | 'labor'
  amount        numeric not null default 0,
  note          text,
  created_by    text,                           -- role/name that entered it
  created_at    timestamptz not null default now()
);
create index if not exists pos_expenses_date_idx on public.pos_expenses (business_date);

-- 4) Atomic close: bill + items written, open table removed — one transaction
create or replace function public.pos_close_table(p_bill jsonb, p_items jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare v_id text := p_bill->>'id';
begin
  insert into public.pos_bills (
    id, table_num, name, status, closed_by, guests_adults, guests_children,
    pricing_mode, opened_at, paid_at, items_count,
    oh_charge, extras_total, menu_value, discount, grand_total, tip, cash_paid, card_paid, items
  ) values (
    v_id,
    (p_bill->>'table_num')::int, p_bill->>'name',
    coalesce(p_bill->>'status','paid'), p_bill->>'closed_by',
    coalesce((p_bill->>'guests_adults')::int,0),
    coalesce((p_bill->>'guests_children')::int,0),
    coalesce(p_bill->>'pricing_mode','open_house'),
    (p_bill->>'opened_at')::timestamptz,
    coalesce((p_bill->>'paid_at')::timestamptz, now()),
    coalesce((p_bill->>'items_count')::int,0),
    coalesce((p_bill->>'oh_charge')::numeric,0),
    coalesce((p_bill->>'extras_total')::numeric,0),
    coalesce((p_bill->>'menu_value')::numeric,0),
    coalesce((p_bill->>'discount')::numeric,0),
    coalesce((p_bill->>'grand_total')::numeric,0),
    coalesce((p_bill->>'tip')::numeric,0),
    coalesce((p_bill->>'cash_paid')::numeric,0),
    coalesce((p_bill->>'card_paid')::numeric,0),
    coalesce(p_bill->'items','[]'::jsonb)
  )
  on conflict (id) do update set
    status=excluded.status, paid_at=excluded.paid_at,
    cash_paid=excluded.cash_paid, card_paid=excluded.card_paid,
    discount=excluded.discount, tip=excluded.tip,
    grand_total=excluded.grand_total, items=excluded.items;

  delete from public.pos_bill_items where bill_id = v_id;
  insert into public.pos_bill_items
    (bill_id, table_num, paid_at, item_name, category, is_open_house, is_custom, unit_price, qty)
  select v_id, (p_bill->>'table_num')::int,
         coalesce((p_bill->>'paid_at')::timestamptz, now()),
         it->>'item_name', it->>'category',
         coalesce((it->>'is_open_house')::boolean,false),
         coalesce((it->>'is_custom')::boolean,false),
         coalesce((it->>'unit_price')::numeric,0),
         coalesce((it->>'qty')::int,0)
  from jsonb_array_elements(coalesce(p_items,'[]'::jsonb)) as it;

  delete from public.pos_tables where id = v_id;
end; $$;

-- 5) Atomic re-open: bill back to an open table (removes the bill so no double-count)
create or replace function public.pos_reopen_bill(p_id text, p_num int)
returns void language plpgsql security definer set search_path = public as $$
begin
  insert into public.pos_tables (id, num, name, guests_adults, guests_children, pricing_mode, opened_at, items)
  select b.id, p_num, b.name, b.guests_adults, b.guests_children, b.pricing_mode, b.opened_at, b.items
  from public.pos_bills b where b.id = p_id;
  delete from public.pos_bills where id = p_id;
end; $$;

-- 5b) Kitchen pipeline. Each line in pos_tables.items carries counts: qty (ordered) →
--     sent (fired to kitchen) → done (cooked) → served (delivered). Derived per line:
--       to-send = qty-sent · cooking = sent-done · ready = done-served.
--     The waiter owns qty/sent/served (normal table sync); the chef owns `done`, set via
--     this atomic per-item RPC so the chef's tap never clobbers a waiter editing the table.
--       p_ready = true  → done = sent    (mark the cooking batch ready)
--       p_ready = false → done = served  (undo back to cooking)
create or replace function public.pos_mark_item(p_id text, p_item_id text, p_ready boolean)
returns void language sql security definer set search_path = public as $$
  update public.pos_tables t
  set items = coalesce((
        select jsonb_agg(
          case when e->>'id' = p_item_id
               then e || jsonb_build_object('done',
                      case when p_ready then coalesce((e->>'sent')::int, 0)
                                        else coalesce((e->>'served')::int, 0) end)
               else e end)
        from jsonb_array_elements(t.items) e), '[]'::jsonb),
      updated_at = now()
  where t.id = p_id;
$$;

-- 5c) Day report for a given business date (Asia/Jerusalem): sales summary + items sold +
--     expenses, in one jsonb blob. The app role-filters what it shows (chef = ops + food only,
--     manager = everything incl. revenue/labor/net). net = revenue − food − labor (client-side).
create or replace function public.pos_day_report(p_date date)
returns jsonb language sql security definer set search_path = public as $$
  with b as (
    select * from public.pos_bills
    where status = 'paid' and (paid_at at time zone 'Asia/Jerusalem')::date = p_date
  ),
  itm as (
    select item_name, category, sum(qty) as units, sum(line_total) as menu_value
    from public.pos_bill_items
    where (paid_at at time zone 'Asia/Jerusalem')::date = p_date
    group by item_name, category order by sum(qty) desc
  ),
  ex as (
    select * from public.pos_expenses where business_date = p_date order by created_at
  )
  select jsonb_build_object(
    'date', p_date,
    'summary', (select jsonb_build_object(
        'bills',     count(*),
        'covers',    coalesce(sum(headcount), 0),
        'revenue',   coalesce(sum(grand_total), 0),
        'cash',      coalesce(sum(cash_paid), 0),
        'card',      coalesce(sum(card_paid), 0),
        'tips',      coalesce(sum(tip), 0),
        'discounts', coalesce(sum(discount), 0),
        'avg_bill',  coalesce(round(avg(grand_total), 0), 0),
        'avg_minutes', coalesce(round(avg(duration_minutes), 0), 0)
      ) from b),
    'food',  (select coalesce(sum(amount), 0) from ex where kind = 'food'),
    'labor', (select coalesce(sum(amount), 0) from ex where kind = 'labor'),
    'items', coalesce((select jsonb_agg(jsonb_build_object(
               'name', item_name, 'category', category, 'units', units, 'value', menu_value)) from itm), '[]'::jsonb),
    'expenses', coalesce((select jsonb_agg(jsonb_build_object(
               'id', id, 'kind', kind, 'amount', amount, 'note', note, 'by', created_by, 'at', created_at)) from ex), '[]'::jsonb)
  );
$$;

-- 6) Ready-made analytics reports (drop first so column changes don't trip "cannot
--    change name of view column" — create-or-replace can only append columns)
drop view if exists public.v_sales_daily;
create or replace view public.v_sales_daily as
select (paid_at at time zone 'Asia/Jerusalem')::date as day,
       count(*) as bills, sum(headcount) as covers,
       sum(grand_total) as revenue, sum(cash_paid) as cash, sum(card_paid) as card,
       sum(tip) as tips, sum(discount) as discounts,
       round(avg(grand_total),2) as avg_bill, round(avg(duration_minutes),1) as avg_table_minutes
from public.pos_bills where status='paid' group by 1 order by 1 desc;

drop view if exists public.v_item_sales;
create or replace view public.v_item_sales as
select item_name, category, sum(qty) as units_sold,
       count(distinct bill_id) as times_ordered, sum(line_total) as menu_value
from public.pos_bill_items group by 1,2 order by units_sold desc;

drop view if exists public.v_category_sales;
create or replace view public.v_category_sales as
select category, sum(qty) as units_sold, sum(line_total) as menu_value
from public.pos_bill_items group by 1 order by units_sold desc;

drop view if exists public.v_sales_hourly;
create or replace view public.v_sales_hourly as
select extract(hour from (paid_at at time zone 'Asia/Jerusalem'))::int as hour,
       count(*) as bills, sum(headcount) as covers, sum(grand_total) as revenue
from public.pos_bills where status='paid' group by 1 order by 1;

-- 7) Realtime sync
do $$ begin alter publication supabase_realtime add table public.pos_tables; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.pos_bills;  exception when duplicate_object then null; end $$;

-- 8) Access (anon key may read/write; staff PIN in the app is the guard)
alter table public.pos_tables     enable row level security;
alter table public.pos_bills      enable row level security;
alter table public.pos_bill_items enable row level security;
alter table public.pos_expenses   enable row level security;
drop policy if exists "pos_tables anon"     on public.pos_tables;
drop policy if exists "pos_bills anon"      on public.pos_bills;
drop policy if exists "pos_bill_items anon" on public.pos_bill_items;
drop policy if exists "pos_expenses anon"   on public.pos_expenses;
create policy "pos_tables anon"     on public.pos_tables     for all to anon using (true) with check (true);
create policy "pos_bills anon"      on public.pos_bills      for all to anon using (true) with check (true);
create policy "pos_bill_items anon" on public.pos_bill_items for all to anon using (true) with check (true);
create policy "pos_expenses anon"   on public.pos_expenses   for all to anon using (true) with check (true);
-- Table privileges the RLS policies sit on top of (not auto-granted on newer projects)
grant select, insert, update, delete on public.pos_tables     to anon;
grant select, insert, update, delete on public.pos_bills      to anon;
grant select, insert, update, delete on public.pos_bill_items to anon;
grant select, insert, update, delete on public.pos_expenses   to anon;
grant execute on function public.pos_close_table(jsonb, jsonb)          to anon;
grant execute on function public.pos_reopen_bill(text, int)            to anon;
grant execute on function public.pos_mark_item(text, text, bool)       to anon;
grant execute on function public.pos_day_report(date)                  to anon;
grant select on public.v_sales_daily, public.v_item_sales, public.v_category_sales, public.v_sales_hourly to anon;

-- ── Platform integration (roles → permissions) ───────────────────────────────
-- The POS app currently enforces roles per-device; when it moves behind the /app
-- platform login, seed these into core.permissions / core.role_permissions:
--   pos.view     — see tables & orders        → waiter, chef, manager
--   pos.order    — add/edit items, pay, close → waiter, chef, manager
--   pos.kitchen  — kitchen queue, mark done   → chef, manager
--   pos.reports  — day summary / sales        → manager
--   pos.manage   — end-day, refunds, settings → manager
-- The app's can('pos.<action>') calls then read core.has_permission() instead of the
-- local device role — no UI change required.

-- =====================================================================
-- schema/20_finance.sql
-- =====================================================================
-- =====================================================================
--  Lev Yam platform — FINANCE module (whole-business income & expense ledger)
--  Run in the Supabase SQL editor AFTER 00_core.sql.
--
--  Separate from public.pos_expenses / pos_day_report (kitchen day-ops food/labor
--  costs inside the standalone pos.html) — this is the manager's whole-business
--  ledger: rent, salaries, bookings, donations, etc. Not reconciled with POS in v1.
-- =====================================================================

create schema if not exists finance;

-- ---------------------------------------------------------------------
--  finance.entries — one row per income or expense line item
-- ---------------------------------------------------------------------
create table if not exists finance.entries (
  id             uuid primary key default gen_random_uuid(),
  kind           text not null,                 -- 'income' | 'expense'
  category       text not null,                 -- fixed enum, kind-specific (checked below)
  amount         numeric(12,2) not null,        -- sign policy lives in 21_finance_spine.sql
                                                 -- (manual rows > 0; derived module rows may
                                                 -- be negative — a reversal). NO inline
                                                 -- `check (amount > 0)` here: it auto-names
                                                 -- `entries_amount_check` and would override
                                                 -- the spine's module-aware rule.
  payment_method text,                          -- 'cash' | 'private' | 'grow' | 'bank' (nullable)
  entry_date     date not null default current_date,
  note           text,
  created_by     uuid not null default auth.uid() references auth.users(id),
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),

  constraint finance_entries_kind_check check (kind in ('income','expense'))
  -- NO category CHECK here. The taxonomy is DATA since 54_finance_categories.sql
  -- (finance.categories + a composite FK on (kind, category)). A CHECK re-declared
  -- here would be re-added by any re-run of this file and would then reject every
  -- category the owner has added since — and unlike `create or replace`, an added
  -- constraint is not something a later file can own the absence of.
);

-- Idempotent add for databases created before payment_method existed.
alter table finance.entries add column if not exists payment_method text;
do $$ begin
  alter table finance.entries add constraint finance_entries_payment_check
    check (payment_method is null or payment_method in ('cash','private','grow','bank'));
exception when duplicate_object then null; end $$;

-- The category taxonomy used to be re-declared here as a CHECK constraint. It is
-- now owner-editable data — see 54_finance_categories.sql, which owns the list,
-- the HE/AR labels, the one-writer (`owned_by_module`) rule, and the FK that
-- enforces all of it. Nothing about categories belongs in this file any more.

create index if not exists finance_entries_date_idx on finance.entries (entry_date desc);
create index if not exists finance_entries_kind_idx on finance.entries (kind);

-- keep updated_at current on edits
create or replace function finance.set_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at := now();
  return new;
end; $$;

drop trigger if exists finance_entries_touch on finance.entries;
create trigger finance_entries_touch
  before update on finance.entries
  for each row execute function finance.set_updated_at();

-- ---------------------------------------------------------------------
--  Range report: totals + net + category breakdown, one round trip for the
--  report tab. NOT security definer — runs as invoker so it inherits the
--  finance_entries_select RLS policy below automatically (a caller without
--  'finance.view' sees zero rows, not everything).
-- ---------------------------------------------------------------------
create or replace function finance.report(p_from date, p_to date)
returns jsonb
language sql stable
set search_path = finance, public
as $$
  with e as (
    select * from finance.entries
    where entry_date >= p_from and entry_date <= p_to
  ),
  by_cat as (
    select kind, category, sum(amount) as total, count(*) as entry_count
    from e group by kind, category
  ),
  by_pay as (
    select kind, coalesce(payment_method, 'unknown') as payment_method,
           sum(amount) as total, count(*) as entry_count
    from e group by kind, coalesce(payment_method, 'unknown')
  )
  select jsonb_build_object(
    'from', p_from,
    'to', p_to,
    'income_total',  coalesce((select sum(amount) from e where kind = 'income'), 0),
    'expense_total', coalesce((select sum(amount) from e where kind = 'expense'), 0),
    'net',           coalesce((select sum(amount) from e where kind = 'income'), 0)
                     - coalesce((select sum(amount) from e where kind = 'expense'), 0),
    'by_category', coalesce((
      select jsonb_agg(jsonb_build_object(
        'kind', kind, 'category', category, 'total', total, 'entry_count', entry_count
      ) order by kind, total desc)
      from by_cat), '[]'::jsonb),
    'by_payment', coalesce((
      select jsonb_agg(jsonb_build_object(
        'kind', kind, 'payment_method', payment_method, 'total', total, 'entry_count', entry_count
      ) order by kind, total desc)
      from by_pay), '[]'::jsonb)
  );
$$;

-- ---------------------------------------------------------------------
--  Row-Level Security — the database is the real guard, UI is convenience
-- ---------------------------------------------------------------------
alter table finance.entries enable row level security;

drop policy if exists "finance_entries_select" on finance.entries;
drop policy if exists "finance_entries_insert" on finance.entries;
drop policy if exists "finance_entries_update" on finance.entries;
drop policy if exists "finance_entries_delete" on finance.entries;

-- (select core.has_permission(...)) rather than a bare call: the planner evaluates
-- it once per statement (InitPlan) instead of per row — see MODULE-TEMPLATE.md §1.
create policy "finance_entries_select" on finance.entries for select to authenticated
  using ((select core.has_permission('finance.view')));

create policy "finance_entries_insert" on finance.entries for insert to authenticated
  with check ((select core.has_permission('finance.manage')));

create policy "finance_entries_update" on finance.entries for update to authenticated
  using ((select core.has_permission('finance.manage')))
  with check ((select core.has_permission('finance.manage')));

create policy "finance_entries_delete" on finance.entries for delete to authenticated
  using ((select core.has_permission('finance.manage')));

-- ---------------------------------------------------------------------
--  Grants (RLS still gates every statement)
-- ---------------------------------------------------------------------
grant usage on schema finance to authenticated;
grant select, insert, update, delete on finance.entries to authenticated;
-- revoke-before-grant: PUBLIC holds EXECUTE by default on every new function,
-- so a bare grant leaves this anon-callable (audit-grants.mjs, 2026-08-12).
revoke all on function finance.report(date, date) from public;
grant execute on function finance.report(date, date) to authenticated;

-- =====================================================================
--  SEED DATA (idempotent — safe to re-run)
-- =====================================================================
insert into core.modules (key, label, icon, sort) values
  ('finance', 'כספים', '💰', 30)
on conflict (key) do nothing;

insert into core.permissions (key, module, action, label) values
  ('finance.view',   'finance', 'view',   'צפייה בכספים ובדוחות'),
  ('finance.manage', 'finance', 'manage', 'ניהול תנועות הכנסה/הוצאה')
on conflict (key) do nothing;

-- owner: everything (explicit here too, so this file is self-sufficient even if
-- run before 00_core.sql's "owner: everything" block is re-run)
insert into core.role_permissions (role_id, permission_id)
select r.id, p.id from core.roles r, core.permissions p
where r.key = 'owner' and p.key in ('finance.view','finance.manage')
on conflict do nothing;

-- manager: full access; staff/viewer intentionally not granted finance.* in v1
insert into core.role_permissions (role_id, permission_id)
select r.id, p.id from core.roles r join core.permissions p on p.key in
  ('finance.view','finance.manage')
where r.key = 'manager'
on conflict do nothing;

-- =====================================================================
-- schema/21_finance_spine.sql
-- =====================================================================
-- =====================================================================
--  Lev Yam platform — FINANCE SPINE (cross-module money foundation)
--  Run in the Supabase SQL editor AFTER 20_finance.sql, BEFORE 40_events.sql.
--  Design: docs/plans/cross-module-foundation.md §3 (decisions locked 2026-07-09:
--  amounts post GROSS; POS posts per-day summaries; deposits due signing + N days).
--
--  What this adds to the finance module:
--    * PROVENANCE on finance.entries — source_module/source_ref/event_id.
--      Manual rows (source_module IS NULL) keep working exactly as today.
--    * Derived rows are written ONLY by module posting functions (a GUC-guarded
--      trigger blocks direct client insert/update/delete) — corrections are
--      reversals posted by the source module, never edits.
--    * IDEMPOTENT postings — unique index on the provenance key.
--    * finance.expected — money that SHOULD move (deposits, balances, supplier
--      bills), linked to the actual entry that fulfilled it.
--    * finance.record_payment() — fulfill an expectation + post the entry in one
--      transaction.
--    * finance.event_pnl() — per-event P&L over the event_id attribution column
--      (FK to events.events is added by 40_events.sql, which creates that table).
--
--  Category ownership rule (docs §3b): every category has exactly ONE writer.
--    Derived-only categories added here: income 'pos'; expense 'pos_food',
--    'pos_labor' (written by pos.close_day() when the POS module lands).
--    Income 'events' becomes quotes-written; the finance UI stops offering it
--    for manual entry (UI pass, roadmap Phase 1).
-- =====================================================================

-- ---------------------------------------------------------------------
--  1) Provenance columns (idempotent adds; existing manual rows untouched)
-- ---------------------------------------------------------------------
alter table finance.entries add column if not exists source_module text;
alter table finance.entries add column if not exists source_ref    text;
alter table finance.entries add column if not exists event_id      uuid;  -- FK in 40_events.sql

do $$ begin
  alter table finance.entries add constraint finance_entries_source_pair_check
    check ((source_module is null) = (source_ref is null));
exception when duplicate_object then null; end $$;

-- Manual rows stay strictly positive; derived rows may be negative (a reversal
-- posted by the source module nets out in every sum the report already does).
-- NOTE: the column definition in 20_finance.sql carries an inline `check
-- (amount > 0)` that Postgres auto-named `entries_amount_check` — it must be
-- dropped here too, or it silently overrides the rule below and blocks every
-- negative reversal (it did: POS day-lifecycle auto re-post hit it on the first
-- reducing correction). Dropping it lets the module-aware check govern.
alter table finance.entries drop constraint if exists entries_amount_check;
alter table finance.entries drop constraint if exists finance_entries_amount_check;
alter table finance.entries add constraint finance_entries_amount_check
  check (amount <> 0 and (source_module is not null or amount > 0));

-- The category taxonomy (and the derived-only POS categories) used to be a CHECK
-- constraint re-declared here. Superseded by 54_finance_categories.sql: the list
-- is data, and `finance.categories.owned_by_module` — not a literal — is what
-- makes a category derived-only. Re-declaring it here would resurrect a stale
-- taxonomy on any re-run of this file.

-- One posting per source fact — modules can re-run their posting functions
-- forever without double-counting (same philosophy as every file in this folder).
create unique index if not exists finance_entries_posting_uniq
  on finance.entries (source_module, source_ref, kind, category)
  where source_module is not null;

create index if not exists finance_entries_event_idx  on finance.entries (event_id)
  where event_id is not null;

-- ---------------------------------------------------------------------
--  2) Derived rows are module-written only.
--     Posting functions set the transaction-local GUC 'levyam.finance_posting'
--     before writing; without it, any insert/update/delete touching a row with
--     provenance is rejected — a client cannot forge, edit, or erase a posted
--     fact (the same "the DB is the law" stance as signed contracts).
-- ---------------------------------------------------------------------
-- The GUC has exactly one reader, here, so the string that decides whether
-- EVERY money guard is bypassed is written once. Hand-copying
-- `current_setting('levyam.finance_posting', true)` into each guard is one typo
-- away from a guard that never fires — and a misspelled GUC name reads as ''
-- and fails OPEN, which is the worst possible direction for this particular
-- condition to fail in.
create or replace function finance.is_posting()
returns boolean language sql stable as $$
  select coalesce(current_setting('levyam.finance_posting', true), '') = 'on';
$$;
comment on function finance.is_posting() is
  'True inside a module posting function. The one reader of levyam.finance_posting.';

-- finance.entries_guard() and its trigger are authored in
-- 54_finance_categories.sql — ONE definition, because the one-writer rule it
-- enforces now reads finance.categories.owned_by_module instead of a literal
-- array. Keeping a copy here meant a re-run of this file silently restored the
-- old four-slug array: newly added module categories would stop being protected
-- while the old ones kept working, which looks like it works.

-- ---------------------------------------------------------------------
--  3) finance.expected — money that SHOULD move (docs §3c)
--     Created by module triggers (quote signed → deposit + balance) or by hand
--     (supplier bill). Fulfilled via finance.record_payment(), which links the
--     actual entry back here — plan and actual stay one navigable pair.
-- ---------------------------------------------------------------------
create table if not exists finance.expected (
  id             uuid primary key default gen_random_uuid(),
  direction      text not null check (direction in ('in','out')),
  category       text not null,                  -- the entries category the money will post under
  amount         numeric(12,2) not null check (amount > 0),
  due_date       date,
  reason         text not null default '',       -- 'deposit' | 'balance' | 'supplier' | free text
  event_id       uuid,                           -- FK in 40_events.sql
  source_module  text,
  source_ref     text,
  status         text not null default 'open' check (status in ('open','fulfilled','cancelled')),
  fulfilled_by   uuid references finance.entries(id),
  note           text not null default '',
  created_by     uuid default auth.uid() references auth.users(id),
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),

  constraint finance_expected_source_pair_check
    check ((source_module is null) = (source_ref is null))
);

create unique index if not exists finance_expected_source_uniq
  on finance.expected (source_module, source_ref)
  where source_module is not null;
create index if not exists finance_expected_status_idx on finance.expected (status);
create index if not exists finance_expected_due_idx    on finance.expected (due_date)
  where status = 'open';
create index if not exists finance_expected_event_idx  on finance.expected (event_id)
  where event_id is not null;

drop trigger if exists finance_expected_touch on finance.expected;
create trigger finance_expected_touch
  before update on finance.expected
  for each row execute function finance.set_updated_at();

-- ---------------------------------------------------------------------
--  3b) Partial payments: how much of this expectation has actually arrived.
-- ---------------------------------------------------------------------
-- Before this column, record_payment() closed an expectation at ANY amount:
-- ₪1 against a ₪5,000 deposit marked it fulfilled and the remaining ₪4,999
-- silently left the plan — out of the open list, out of the open-expected
-- total, and out of reconciliation's overdue check. The UI could only warn.
-- Column + backfill are ONE-SHOT, gated on the column not existing yet.
-- The backfill derives from the LEDGER, not from `status` — the obvious
-- `set paid_amount = amount where status = 'fulfilled'` is wrong twice over:
--   * it misses a row that was fulfilled under the old semantics and later
--     RE-OPENED (reachable before H6 landed). That row keeps paid_amount = 0
--     while its entry sits in the ledger, so "pay the remainder" posts the full
--     amount a second time. The fixed bare ref used to make that collide on
--     finance_entries_posting_uniq; with per-payment ':pN' refs the ref is fresh
--     by construction, so that backstop is gone and the double-post is silent.
--   * it fabricates money on a re-run: a row hand-set to 'fulfilled' with no
--     entry behind it would be stamped as fully paid.
-- And once the column is LIVE, the ledger sum itself goes stale as a backfill
-- source: a reversed payment lives under an 'override:<entry>:cN' ref this sum
-- never sees, so re-deriving a row the owner deliberately re-opened at 0 after
-- a reversal would re-stamp the reversed money as paid. Prod takes these files
-- by hand and re-application is the NORMAL path — hence the existence gate,
-- not an idempotency argument about the sum.
do $$
begin
  if exists (select 1 from information_schema.columns
              where table_schema = 'finance' and table_name = 'expected'
                and column_name = 'paid_amount') then
    return;
  end if;
  alter table finance.expected
    add column paid_amount numeric(12,2) not null default 0
    check (paid_amount >= 0);
  perform set_config('levyam.finance_posting', 'on', true);
  update finance.expected x
     set paid_amount = coalesce((
           select sum(e.amount) from finance.entries e
            where e.source_module = coalesce(x.source_module, 'finance')
              and e.source_ref like 'expected:' || x.id || '%'), 0)
   where paid_amount = 0;
  perform set_config('levyam.finance_posting', '', true);
end $$;

-- ---------------------------------------------------------------------
--  3c) finance.audit_log — who overrode what, on the money plan.
-- ---------------------------------------------------------------------
-- The owner can rewrite a module-created expectation (owner decision,
-- 2026-08-12): quotes gets the deposit wrong, the owner fixes it, and the
-- books must not silently disagree with the signed quote. That power needs a
-- record. Deliberately NOT core.audit_log: that one is identity-scoped and
-- readable only by users.manage holders, whereas this must be visible to the
-- people who read the books (finance.view). Trigger-written only — there is
-- no client write policy, so a row cannot be forged or erased from the app.
create table if not exists finance.audit_log (
  id         bigint generated always as identity primary key,
  at         timestamptz not null default now(),
  actor      uuid default auth.uid() references auth.users(id),
  action     text not null,                    -- 'UPDATE' | 'DELETE'
  table_name text not null,
  row_id     uuid,
  row_before jsonb,
  row_after  jsonb
);
create index if not exists finance_audit_log_at_idx  on finance.audit_log (at desc);
create index if not exists finance_audit_log_row_idx on finance.audit_log (table_name, row_id);

alter table finance.audit_log enable row level security;
drop policy if exists finance_audit_log_select on finance.audit_log;
create policy finance_audit_log_select on finance.audit_log
  for select to authenticated using ((select core.has_permission('finance.view')));
-- No insert/update/delete policy on purpose: the trigger below is SECURITY
-- DEFINER and writes past RLS, so the log is append-only from the app's side.
grant select on finance.audit_log to authenticated;

-- Records every CLIENT edit (never a module posting) to a MODULE-SOURCED
-- expectation. That is broader than just the owner override, deliberately: a
-- manager cancelling a quotes-created deposit is exactly as consequential to
-- the books as the owner rewriting its amount, and both are motions the module
-- did not make. Manual expectations are ordinary editable data and are skipped,
-- since logging them would bury the module-row events in noise.
create or replace function finance.audit_expected_override()
returns trigger language plpgsql security definer
set search_path = finance, core, public as $$
begin
  if finance.is_posting() then return null; end if;
  if coalesce(old.source_module, '') = '' then return null; end if;
  insert into finance.audit_log (action, table_name, row_id, row_before, row_after)
  values (tg_op, 'finance.expected', old.id, to_jsonb(old),
          case tg_op when 'DELETE' then null else to_jsonb(new) end);
  return null;
end; $$;
revoke all on function finance.audit_expected_override() from public;

drop trigger if exists finance_expected_audit on finance.expected;
create trigger finance_expected_audit
  after update or delete on finance.expected
  for each row execute function finance.audit_expected_override();

-- ---------------------------------------------------------------------
--  4) finance.record_payment — the one motion that turns plan into actual:
--     posts the entry (with the expectation's provenance + event attribution)
--     and marks the expectation fulfilled, atomically.
-- ---------------------------------------------------------------------
-- Signature changed 2026-08-26 (p_over_reason added): the old 5-param overload
-- must be dropped first or `create or replace` leaves BOTH live — and PostgREST
-- then refuses the RPC as ambiguous whenever the new argument is omitted.
drop function if exists finance.record_payment(uuid, numeric, text, date, text);

create or replace function finance.record_payment(
  p_expected    uuid,
  p_amount      numeric default null,  -- null = the expected amount
  p_method      text    default null,  -- 'cash' | 'private' | 'grow' | 'bank'
  p_date        date    default current_date,
  p_note        text    default null,
  p_over_reason text    default null   -- REQUIRED when p_amount exceeds the remainder
) returns uuid
language plpgsql security definer
set search_path = finance, core, public
as $$
declare
  exp         finance.expected%rowtype;
  v_entry     uuid;
  v_amount    numeric(12,2);
  v_remaining numeric(12,2);
  v_paid      numeric(12,2);
  v_seq       int;
  v_note      text;
  v_over      text;
begin
  if not core.has_permission('finance.manage') then
    raise exception 'permission denied';
  end if;

  select * into exp from finance.expected where id = p_expected for update;
  if not found then
    raise exception 'expected payment not found';
  end if;
  if exp.status <> 'open' then
    raise exception 'הצפי כבר במצב % — רק צפי פתוח ניתן לרישום', exp.status;
  end if;

  -- PARTIAL PAYMENTS: default to what is still owed, not the full amount.
  v_remaining := exp.amount - exp.paid_amount;
  v_amount    := coalesce(p_amount, v_remaining);

  -- A fulfilment is money ARRIVING, so it is positive. Validated here because
  -- this function posts behind the GUC with non-null provenance, and
  -- finance_entries_amount_check only requires `amount > 0` for provenance-LESS
  -- rows (module reversals must be able to go negative). Without this, an
  -- unvalidated p_amount was the one client-reachable way to write a negative
  -- entry — i.e. to make income disappear from the books through a path the
  -- manual-entry form could never take.
  if v_amount <= 0 then
    raise exception 'סכום התשלום חייב להיות חיובי';
  end if;
  -- Overpaying is ALLOWED — reality does it (prod's history already holds a
  -- real payment larger than its expectation) — but never silently: it must carry a
  -- stated reason, stamped into the entry's note below so the books themselves
  -- say why the extra money is there (owner decision 2026-08-26, staging review).
  v_note := coalesce(p_note, nullif(exp.reason, ''));
  if v_amount > v_remaining then
    v_over := nullif(btrim(p_over_reason), '');
    if v_over is null then
      raise exception 'הסכום (%) גדול מהיתרה לתשלום (%) — תשלום מעבר לצפי מחייב נימוק',
        v_amount, v_remaining;
    end if;
    v_note := concat_ws(' · ', v_note, 'מעבר לצפי: ' || v_over);
  end if;

  -- H6, the reachable half. This function is SECURITY DEFINER, checks only
  -- finance.manage, and posts exp.category BEHIND the GUC — where entries_guard
  -- short-circuits. So without this check a manager could land a row in a
  -- module-owned category, and that row is then permanently un-editable.
  -- NOT assert_category_writable(): 'events' is owned_by_module='quotes' and
  -- every quotes deposit is filed under it, so the blanket check would reject
  -- the module's own primary money path. The rule is owner-vs-poster, and the
  -- archived check is deliberately not applied (see 54's carve-out).
  -- exp.kind is the row's own GENERATED column (54) — re-deriving the mapping
  -- here would be a third copy, and expected_guard's comment records that a
  -- diverging copy fails OPEN.
  perform finance.assert_category_writer(exp.kind, exp.category, coalesce(exp.source_module, 'finance'));

  -- Each payment needs its own source_ref: finance_entries_posting_uniq is on
  -- (source_module, source_ref, kind, category), so a second payment against a
  -- fixed 'expected:<id>' would collide. Same device post_day uses for ':rN'
  -- and override for ':cN'. Legacy rows carry the bare ref and are counted so
  -- numbering never reuses one.
  -- Scoped by source_module like every sibling (pos.post_day, record_override),
  -- so finance_entries_posting_uniq (source_module, source_ref, …) can serve it
  -- — without the leading column it degrades to a seq scan of the whole ledger.
  -- One LIKE covers both grammars: a UUID is fixed-length, so the legacy bare
  -- 'expected:<id>' is itself a prefix of 'expected:<id>:pN'.
  select count(*) + 1 into v_seq
    from finance.entries
   where source_module = coalesce(exp.source_module, 'finance')
     and source_ref like 'expected:' || exp.id || '%';

  v_paid := exp.paid_amount + v_amount;

  perform set_config('levyam.finance_posting', 'on', true);
  insert into finance.entries
    (kind, category, amount, payment_method, entry_date, note, source_module, source_ref, event_id)
  values (
    exp.kind,
    exp.category,
    v_amount,
    p_method,
    p_date,
    v_note,
    coalesce(exp.source_module, 'finance'),
    'expected:' || exp.id || ':p' || v_seq,
    exp.event_id
  )
  returning id into v_entry;

  -- INSIDE the posting window, unlike before: this write sets fulfilled_by and
  -- paid_amount, and the guard below only lets a module touch those on a
  -- module-sourced row. (Whitelisting fulfilled_by for clients instead would
  -- let one point it at an arbitrary entry.)
  update finance.expected
     set paid_amount  = v_paid,
         status       = case when v_paid >= exp.amount then 'fulfilled' else 'open' end,
         fulfilled_by = case when v_paid >= exp.amount then v_entry else fulfilled_by end
   where id = exp.id;
  perform set_config('levyam.finance_posting', '', true);

  return v_entry;
end; $$;

-- ---------------------------------------------------------------------
--  5) finance.event_pnl — what did this event actually make?
--     Invoker rights like finance.report(): inherits the finance.view RLS
--     policies, so a caller without the permission sees zeros, not everything.
-- ---------------------------------------------------------------------
create or replace function finance.event_pnl(p_event uuid)
returns jsonb
language sql stable
set search_path = finance, public
as $$
  with e as (select * from finance.entries  where event_id = p_event),
       x as (select * from finance.expected where event_id = p_event)
  select jsonb_build_object(
    'event_id', p_event,
    'income',  coalesce((select sum(amount) from e where kind = 'income'), 0),
    'expense', coalesce((select sum(amount) from e where kind = 'expense'), 0),
    'net',     coalesce((select sum(amount) from e where kind = 'income'), 0)
             - coalesce((select sum(amount) from e where kind = 'expense'), 0),
    -- OUTSTANDING, not the original figure: a part-paid deposit is only still
    -- expected for its remainder. Summing `amount` here would overstate the
    -- event's open plan by everything already collected — the same defect
    -- partial payments fixed on the expected tab and in reconciliation.
    'expected_in_open',  coalesce((select sum(amount - paid_amount) from x where direction = 'in'  and status = 'open'), 0),
    'expected_out_open', coalesce((select sum(amount - paid_amount) from x where direction = 'out' and status = 'open'), 0),
    'entries', coalesce((select jsonb_agg(jsonb_build_object(
        'id', id, 'kind', kind, 'category', category, 'amount', amount,
        'entry_date', entry_date, 'source_module', source_module, 'note', note
      ) order by entry_date) from e), '[]'::jsonb),
    'expected', coalesce((select jsonb_agg(jsonb_build_object(
        -- `amount` keeps its original meaning here — what was PLANNED. This
        -- array is not filtered by status, so emitting the remainder made a
        -- fulfilled row read as 0 and a cancelled one as its full figure.
        -- The outstanding view lives in expected_in_open/expected_out_open
        -- above, which do filter on status.
        'id', id, 'direction', direction, 'amount', amount,
        'amount_paid', paid_amount, 'amount_outstanding', amount - paid_amount,
        'status', status, 'due_date', due_date, 'reason', reason
      ) order by due_date nulls last) from x), '[]'::jsonb)
  );
$$;

-- ---------------------------------------------------------------------
--  Row-Level Security — same gates as the rest of the module
-- ---------------------------------------------------------------------
alter table finance.expected enable row level security;

drop policy if exists "finance_expected_select" on finance.expected;
drop policy if exists "finance_expected_write"  on finance.expected;

-- (select ...) wrapper = one InitPlan eval per statement, not per row (MODULE-TEMPLATE.md §1)
create policy "finance_expected_select" on finance.expected for select to authenticated
  using ((select core.has_permission('finance.view')));
create policy "finance_expected_write" on finance.expected for all to authenticated
  using ((select core.has_permission('finance.manage')))
  with check ((select core.has_permission('finance.manage')));

-- ---------------------------------------------------------------------
--  Grants (RLS still gates every statement)
-- ---------------------------------------------------------------------
grant select, insert, update, delete on finance.expected to authenticated;
-- Every `grant execute` below is preceded by a `revoke ... from public`: Postgres
-- grants EXECUTE to PUBLIC (which includes anon) on every new function, so a bare
-- grant leaves the function anon-callable. Found live on prod AND staging by
-- supabase/tests/audit-grants.mjs on 2026-08-12 and fixed on both tiers.
revoke all on function finance.record_payment(uuid, numeric, text, date, text, text) from public;
grant execute on function finance.record_payment(uuid, numeric, text, date, text, text) to authenticated;
revoke all on function finance.event_pnl(uuid) from public;
grant execute on function finance.event_pnl(uuid) to authenticated;
-- Internal helper: only ever called from inside other functions and guards, but
-- it must stay executable by `authenticated` because the non-definer trigger
-- guards call it as the invoking user. Revoke PUBLIC, grant authenticated back.
revoke all on function finance.is_posting() from public;
grant execute on function finance.is_posting() to authenticated;

-- =====================================================================
-- schema/30_quotes.sql
-- =====================================================================
-- =====================================================================
--  Lev Yam platform — QUOTES module (price quotes → contracts → confirmed events)
--  Run in the Supabase SQL editor AFTER 00_core.sql, then add `quotes` under
--  Supabase → Settings → API → Exposed schemas.
--
--  Migration target of the local quotes app (~/lev-yam-quotes, serve.py) —
--  see docs/plans/quotes-module.md. The app's load-bearing invariants live
--  HERE, not in UI code:
--    * one contract per quote            → UNIQUE FK
--    * signed contract is immutable      → trigger blocks UPDATE/DELETE
--      (this also blocks deleting a quote whose contract is signed — the
--      cascade hits the trigger; a signed contract is a legal record)
--    * signing confirms the event        → trigger: quote → approved,
--      event_confirmed, prep checklist seeded from settings
--    * sent/paid dates stamp once        → trigger, never overwritten
--    * quote numbering LY-YYMMDD-NNN     → sequence-backed column default
--  Money/PII lives here under RLS — never in the (public) repo.
-- =====================================================================

create schema if not exists quotes;

-- Global sequence part of LY-YYMMDD-NNN. Seeded from the tracker at creation
-- time; the live value now advances in prod (data import completed 2026-07-09)
-- and `if not exists` keeps re-runs from ever resetting it.
create sequence if not exists quotes.quote_number_seq start with 17;

-- SECURITY DEFINER + core.require gate (H7 hardening, 2026-07-15): the
-- function stays executable by authenticated because it runs as the
-- quote_number column DEFAULT (defaults evaluate as the inserting user), but
-- a client JWT must hold quotes.manage to actually draw a number — an anon or
-- under-privileged RPC call raises instead of silently burning sequence
-- numbers. No-JWT callers (SQL editor, service_role) pass, so server-side
-- inserts relying on the DEFAULT keep working. Sequence access itself is
-- definer-side only (grant revoked below).
create or replace function quotes.next_quote_number()
returns text language plpgsql volatile security definer
set search_path = quotes, public
as $$
begin
  perform core.require('quotes.manage');
  return 'LY-' || to_char(current_date, 'YYMMDD') || '-'
       || lpad(nextval('quotes.quote_number_seq')::text, 3, '0');
end;
$$;

-- ---------------------------------------------------------------------
--  quotes.quotes — one row per quote; `content` is the document body
--  (greeting, line items, included list, agenda, cancellation, terms)
-- ---------------------------------------------------------------------
create table if not exists quotes.quotes (
  id              uuid primary key default gen_random_uuid(),
  quote_number    text not null unique default quotes.next_quote_number(),
  customer_name   text not null,
  contact_person  text not null default '',
  phone           text not null default '',
  email           text not null default '',
  event_type      text not null default '',
  event_date      date,
  guests          text not null default '',      -- free text on purpose ('25', '20–30')
  hours           text not null default '',      -- '09:00–16:00'
  issue_date      date not null default current_date,
  status          text not null default 'draft'
                  check (status in ('draft','sent','approved','declined','expired','paid')),
  sent_date       date,                          -- stamped once on first move to 'sent'
  paid_date       date,                          -- stamped once on first move to 'paid'
  archived        boolean not null default false,
  event_confirmed boolean not null default false,
  notes           text not null default '',
  subtotal        numeric(12,2),
  discount_pct    numeric(5,2),
  final_price     numeric(12,2),
  vat_rate        numeric(4,3),
  deposit_pct     numeric(5,2),
  content         jsonb not null default '{}'::jsonb,
  prep_checklist  jsonb not null default '[]'::jsonb,  -- [{text, done}]
  created_by      uuid not null default auth.uid() references auth.users(id),
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);

create index if not exists quotes_quotes_event_date_idx on quotes.quotes (event_date);
create index if not exists quotes_quotes_status_idx     on quotes.quotes (status);
create index if not exists quotes_quotes_issue_date_idx on quotes.quotes (issue_date desc);

-- ---------------------------------------------------------------------
--  quotes.contracts — at most ONE per quote (UNIQUE FK); `content` is the
--  clauses + details snapshot taken at generation time (a contract must not
--  change retroactively when the master template is edited)
-- ---------------------------------------------------------------------
create table if not exists quotes.contracts (
  id                uuid primary key default gen_random_uuid(),
  quote_id          uuid not null unique references quotes.quotes(id) on delete cascade,
  contract_number   text not null unique,        -- 'C-' + quote_number (derived by trigger)
  status            text not null default 'draft'
                    check (status in ('draft','sent','signed')),
  generated_date    date not null default current_date,
  sent_date         date,
  signed_date       date,
  signed_name       text,
  signed_at         timestamptz,
  signer_ip         text,
  signer_user_agent text,
  content           jsonb not null default '{}'::jsonb,
  document_path     text,                        -- immutable PDF/HTML snapshot in private Storage
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);

-- ---------------------------------------------------------------------
--  quotes.settings — single row of owner-editable defaults (checklist
--  template, quote document defaults, contract clause/fields template).
--  The lessor signature is deliberately NOT here — see owner_secrets.
-- ---------------------------------------------------------------------
create table if not exists quotes.settings (
  id                      boolean primary key default true check (id),
  default_prep_checklist  jsonb not null default '[]'::jsonb,  -- [string, ...]
  quote_defaults          jsonb not null default '{}'::jsonb,
  contract_template       jsonb not null default '{}'::jsonb,
  updated_at              timestamptz not null default now()
);
insert into quotes.settings (id) values (true) on conflict do nothing;

-- quotes.owner_secrets — the lessor's signature (data URL), baked into
-- generated contracts. Separate table so RLS can gate it more strictly
-- than the rest of settings ('quotes.settings' permission only).
create table if not exists quotes.owner_secrets (
  id              boolean primary key default true check (id),
  owner_signature text not null default '',
  updated_at      timestamptz not null default now()
);
insert into quotes.owner_secrets (id) values (true) on conflict do nothing;

-- ---------------------------------------------------------------------
--  Triggers — behavior parity with serve.py, enforced in the DB
-- ---------------------------------------------------------------------
create or replace function quotes.touch()
returns trigger language plpgsql as $$
begin
  new.updated_at := now();
  return new;
end; $$;

drop trigger if exists quotes_quotes_touch on quotes.quotes;
create trigger quotes_quotes_touch
  before update on quotes.quotes
  for each row execute function quotes.touch();

drop trigger if exists quotes_contracts_touch on quotes.contracts;
create trigger quotes_contracts_touch
  before update on quotes.contracts
  for each row execute function quotes.touch();

drop trigger if exists quotes_settings_touch on quotes.settings;
create trigger quotes_settings_touch
  before update on quotes.settings
  for each row execute function quotes.touch();

drop trigger if exists quotes_owner_secrets_touch on quotes.owner_secrets;
create trigger quotes_owner_secrets_touch
  before update on quotes.owner_secrets
  for each row execute function quotes.touch();

-- One-way date stamps on quotes (mirror of serve.py's sentDate/paidDate).
create or replace function quotes.stamp_quote_dates()
returns trigger language plpgsql as $$
begin
  if new.status = 'sent' and old.status is distinct from 'sent' and new.sent_date is null then
    new.sent_date := current_date;
  end if;
  if new.status = 'paid' and old.status is distinct from 'paid' and new.paid_date is null then
    new.paid_date := current_date;
  end if;
  return new;
end; $$;

drop trigger if exists quotes_quotes_stamp on quotes.quotes;
create trigger quotes_quotes_stamp
  before update on quotes.quotes
  for each row execute function quotes.stamp_quote_dates();

-- Contract number derives from the quote; signed contracts are immutable.
create or replace function quotes.contract_before_write()
returns trigger language plpgsql
set search_path = quotes, public
as $$
begin
  if tg_op = 'DELETE' then
    if old.status = 'signed' then
      raise exception 'הסכם חתום הוא מסמך משפטי — לא ניתן למחוק אותו.';
    end if;
    return old;
  end if;

  if tg_op = 'INSERT' or new.quote_id is distinct from old.quote_id then
    select 'C-' || q.quote_number into new.contract_number
    from quotes.quotes q where q.id = new.quote_id;
  end if;

  if tg_op = 'UPDATE' then
    if old.status = 'signed' then
      raise exception 'הסכם זה כבר נחתם — לא ניתן לשנות אותו.';
    end if;
    if new.status = 'sent' and old.status is distinct from 'sent' and new.sent_date is null then
      new.sent_date := current_date;
    end if;
    if new.status = 'signed' and new.signed_date is null then
      new.signed_date := current_date;
    end if;
  end if;

  return new;
end; $$;

drop trigger if exists quotes_contracts_guard on quotes.contracts;
create trigger quotes_contracts_guard
  before insert or update or delete on quotes.contracts
  for each row execute function quotes.contract_before_write();

-- Signing confirms the event (both flows: online sign or PDF round-trip
-- marked signed): quote → approved + event_confirmed, prep checklist seeded
-- from settings. SECURITY DEFINER: the signer holds 'quotes.contracts' but
-- not necessarily 'quotes.manage'; this controlled write is the one exception.
create or replace function quotes.confirm_event_on_sign()
returns trigger language plpgsql security definer
set search_path = quotes, public
as $$
declare
  default_checklist jsonb;
begin
  if new.status = 'signed' and old.status is distinct from 'signed' then
    select coalesce(
      (select jsonb_agg(jsonb_build_object('text', item, 'done', false))
       from jsonb_array_elements_text(s.default_prep_checklist) as item),
      '[]'::jsonb)
    into default_checklist
    from quotes.settings s where s.id;

    update quotes.quotes q
    set status = 'approved',
        event_confirmed = true,
        prep_checklist = case
          when q.prep_checklist = '[]'::jsonb then coalesce(default_checklist, '[]'::jsonb)
          else q.prep_checklist
        end
    where q.id = new.quote_id;
  end if;
  return new;
end; $$;

drop trigger if exists quotes_contracts_confirm on quotes.contracts;
create trigger quotes_contracts_confirm
  after update on quotes.contracts
  for each row execute function quotes.confirm_event_on_sign();

-- ---------------------------------------------------------------------
--  quotes.auto_expire() — lazy sweep called on module load (parity with
--  serve.py): 'sent' quotes expire 7+ days after sent_date (legacy rows
--  without one fall back to issue_date). Drafts are never swept.
--  SECURITY DEFINER so a viewer's page load can run the sweep; the guard
--  inside requires quotes.view.
-- ---------------------------------------------------------------------
create or replace function quotes.auto_expire()
returns integer language plpgsql security definer
set search_path = quotes, core, public
as $$
declare
  expired_count integer;
begin
  if not core.has_permission('quotes.view') then
    raise exception 'permission denied';
  end if;
  update quotes.quotes
  set status = 'expired'
  where status = 'sent'
    and coalesce(sent_date, issue_date) <= current_date - 7;
  get diagnostics expired_count = row_count;
  return expired_count;
end; $$;

-- ---------------------------------------------------------------------
--  Row-Level Security — the database is the real guard, UI is convenience
-- ---------------------------------------------------------------------
alter table quotes.quotes        enable row level security;
alter table quotes.contracts     enable row level security;
alter table quotes.settings      enable row level security;
alter table quotes.owner_secrets enable row level security;

drop policy if exists "quotes_quotes_select" on quotes.quotes;
drop policy if exists "quotes_quotes_write"  on quotes.quotes;
-- (select ...) wrapper = one InitPlan eval per statement, not per row (MODULE-TEMPLATE.md §1)
create policy "quotes_quotes_select" on quotes.quotes for select to authenticated
  using ((select core.has_permission('quotes.view')));
create policy "quotes_quotes_write" on quotes.quotes for all to authenticated
  using ((select core.has_permission('quotes.manage')))
  with check ((select core.has_permission('quotes.manage')));

drop policy if exists "quotes_contracts_select" on quotes.contracts;
drop policy if exists "quotes_contracts_write"  on quotes.contracts;
create policy "quotes_contracts_select" on quotes.contracts for select to authenticated
  using ((select core.has_permission('quotes.view')));
create policy "quotes_contracts_write" on quotes.contracts for all to authenticated
  using ((select core.has_permission('quotes.contracts')))
  with check ((select core.has_permission('quotes.contracts')));

drop policy if exists "quotes_settings_select" on quotes.settings;
drop policy if exists "quotes_settings_write"  on quotes.settings;
create policy "quotes_settings_select" on quotes.settings for select to authenticated
  using ((select core.has_permission('quotes.view')));
create policy "quotes_settings_write" on quotes.settings for update to authenticated
  using ((select core.has_permission('quotes.settings')))
  with check ((select core.has_permission('quotes.settings')));

-- signature: strictly 'quotes.settings' holders, read AND write
drop policy if exists "quotes_secrets_select" on quotes.owner_secrets;
drop policy if exists "quotes_secrets_write"  on quotes.owner_secrets;
create policy "quotes_secrets_select" on quotes.owner_secrets for select to authenticated
  using ((select core.has_permission('quotes.settings')));
create policy "quotes_secrets_write" on quotes.owner_secrets for update to authenticated
  using ((select core.has_permission('quotes.settings')))
  with check ((select core.has_permission('quotes.settings')));

-- ---------------------------------------------------------------------
--  Grants (RLS still gates every statement)
-- ---------------------------------------------------------------------
grant usage on schema quotes to authenticated;
grant select, insert, update, delete on quotes.quotes    to authenticated;
grant select, insert, update, delete on quotes.contracts to authenticated;
grant select, update on quotes.settings      to authenticated;
grant select, update on quotes.owner_secrets to authenticated;
-- The sequence is reachable only through next_quote_number()'s definer rights;
-- a direct client nextval() would burn numbers past the permission check.
revoke usage on sequence quotes.quote_number_seq from authenticated;
-- revoke-before-grant: PUBLIC (which includes anon) holds EXECUTE by default on
-- every new function (audit-grants.mjs, 2026-08-12).
revoke all on function quotes.next_quote_number() from public;
grant execute on function quotes.next_quote_number() to authenticated;
revoke all on function quotes.auto_expire() from public;
grant execute on function quotes.auto_expire() to authenticated;

-- =====================================================================
--  SEED DATA (idempotent — safe to re-run)
-- =====================================================================
insert into core.modules (key, label, icon, sort) values
  ('quotes', 'הצעות מחיר', '📋', 40)
on conflict (key) do nothing;

insert into core.permissions (key, module, action, label) values
  ('quotes.view',      'quotes', 'view',      'צפייה בהצעות מחיר, הסכמים ואירועים'),
  ('quotes.manage',    'quotes', 'manage',    'יצירה ועריכה של הצעות מחיר'),
  ('quotes.contracts', 'quotes', 'contracts', 'הפקה, שליחה וסימון חתימה של הסכמים'),
  ('quotes.settings',  'quotes', 'settings',  'הגדרות המודול: חתימה, תבניות, רשימת הכנות')
on conflict (key) do nothing;

-- owner + manager: everything; staff/viewer intentionally not granted quotes.* in v1
insert into core.role_permissions (role_id, permission_id)
select r.id, p.id from core.roles r join core.permissions p
  on p.key in ('quotes.view','quotes.manage','quotes.contracts','quotes.settings')
where r.key in ('owner','manager')
on conflict do nothing;

-- =====================================================================
-- schema/40_events.sql
-- =====================================================================
-- =====================================================================
--  Lev Yam platform — EVENTS SPINE (the shared calendar every module feeds)
--  Run in the Supabase SQL editor AFTER 21_finance_spine.sql.
--  Design: docs/plans/cross-module-foundation.md §2/§4 (decisions locked
--  2026-07-09: 'sent' quotes project as TENTATIVE + INTERNAL; deposits due
--  signing + N days, N owner-editable in quotes.settings.quote_defaults).
--
--  What this creates:
--    * events.events — ONE canonical calendar row per real-world event.
--      Modules PROJECT into it via DB triggers (never client code), keyed
--      UNIQUE (source_module, source_id) so projections are idempotent.
--    * events.tasks — preparation attached to the event, not to the module
--      that sold it (assignable, auditable, optionally priced via
--      finance.expected). Quotes' jsonb prep_checklist migrates here in
--      Phase 2; until then quotes keeps its own checklist.
--    * Views: events.calendar (internal, with readiness counts),
--      events.feed (public columns only — the Phase 2 "What's happening"
--      page reads this), events.conflicts (same-day confirmed overlaps).
--    * Quotes → events integration (the first projector):
--        - quote with event_date: sent → tentative/internal; confirmed →
--          confirmed/internal (titles carry customer names = PII, so
--          quote-sourced events are ALWAYS internal — never on the feed)
--        - contract signed → deposit + balance rows in finance.expected
--        - quote marked paid → open expectations fulfilled, income posted
--        - declined/expired/archived/deleted → projection cancelled/removed,
--          open expectations cancelled
--        - quotes.backfill_events() — idempotent projection of existing data
--          (expectations only for future unpaid events; history stays as the
--          manual finance entries the owner already typed — no double count).
--
--  The 'events' module row is seeded DISABLED: permission keys need it
--  (core.permissions.module FK), but there is no /app/events UI yet — Phase 2
--  flips enabled=true so the launcher tile appears. Expose the `events`
--  schema (Settings → API) only when that UI lands.
-- =====================================================================

create schema if not exists events;

-- ---------------------------------------------------------------------
--  1) events.events — the canonical event
-- ---------------------------------------------------------------------
create table if not exists events.events (
  id            uuid primary key default gen_random_uuid(),
  title         text not null,
  event_date    date not null,
  starts_at     time,
  ends_at       time,
  status        text not null default 'confirmed'
                check (status in ('tentative','confirmed','in_progress','done','settled','cancelled')),
  visibility    text not null default 'public'          -- vision: public by default
                check (visibility in ('public','internal')),
  event_type    text not null default '',               -- free taxonomy, never an enum
  capacity      int,
  source_module text,                                   -- null = created directly (bookings, Phase 2)
  source_id     uuid,
  owner_id      uuid references auth.users(id),
  notes         text not null default '',
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),

  constraint events_events_source_pair_check
    check ((source_module is null) = (source_id is null))
);

-- One projection per source fact — the idempotency spine (docs §2 rule 1).
create unique index if not exists events_events_source_uniq
  on events.events (source_module, source_id)
  where source_module is not null;
create index if not exists events_events_date_idx   on events.events (event_date);
create index if not exists events_events_status_idx on events.events (status);

-- ---------------------------------------------------------------------
--  2) events.tasks — preparation attached to the event
-- ---------------------------------------------------------------------
create table if not exists events.tasks (
  id          uuid primary key default gen_random_uuid(),
  event_id    uuid not null references events.events(id) on delete cascade,
  text        text not null,
  done        boolean not null default false,
  done_by     uuid references auth.users(id),
  done_at     timestamptz,
  assignee    uuid references auth.users(id),
  due_date    date,                                     -- null = by the event date
  expected_id uuid references finance.expected(id) on delete set null,  -- "buy fish" ⇒ its cost
  sort        int not null default 0,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create index if not exists events_tasks_event_idx on events.tasks (event_id);

-- ---------------------------------------------------------------------
--  3) Housekeeping triggers
-- ---------------------------------------------------------------------
create or replace function events.touch()
returns trigger language plpgsql as $$
begin
  new.updated_at := now();
  return new;
end; $$;

drop trigger if exists events_events_touch on events.events;
create trigger events_events_touch
  before update on events.events
  for each row execute function events.touch();

drop trigger if exists events_tasks_touch on events.tasks;
create trigger events_tasks_touch
  before update on events.tasks
  for each row execute function events.touch();

-- Who prepared what: stamp done_by/done_at when a task flips done (audit,
-- same spirit as contract signing capture).
create or replace function events.task_done_stamp()
returns trigger language plpgsql as $$
begin
  if new.done and not old.done then
    new.done_by := coalesce(new.done_by, auth.uid());
    new.done_at := coalesce(new.done_at, now());
  elsif not new.done and old.done then
    new.done_by := null;
    new.done_at := null;
  end if;
  return new;
end; $$;

drop trigger if exists events_tasks_done_stamp on events.tasks;
create trigger events_tasks_done_stamp
  before update on events.tasks
  for each row execute function events.task_done_stamp();

-- ---------------------------------------------------------------------
--  4) Attribution FKs deferred from 21_finance_spine.sql (this table now exists)
-- ---------------------------------------------------------------------
do $$ begin
  alter table finance.entries add constraint finance_entries_event_fk
    foreign key (event_id) references events.events(id) on delete set null;
exception when duplicate_object then null; end $$;

do $$ begin
  alter table finance.expected add constraint finance_expected_event_fk
    foreign key (event_id) references events.events(id) on delete set null;
exception when duplicate_object then null; end $$;

-- ---------------------------------------------------------------------
--  5) Contract views — cross-module reads go through these, not raw tables
--     (docs §6 rule 2). security_invoker: they inherit the caller's RLS.
-- ---------------------------------------------------------------------
create or replace view events.calendar with (security_invoker = true) as
  select e.id, e.title, e.event_date, e.starts_at, e.ends_at, e.status,
         e.visibility, e.event_type, e.capacity, e.source_module, e.source_id,
         e.owner_id, e.notes,
         coalesce(t.total, 0) as tasks_total,
         coalesce(t.done,  0) as tasks_done
  from events.events e
  left join (
    select event_id, count(*) as total, count(*) filter (where done) as done
    from events.tasks group by event_id
  ) t on t.event_id = e.id;

-- Public feed: published columns only (no notes/owner/source) — what the
-- Phase 2 "What's happening" page on levyam.com reads as anon.
create or replace view events.feed with (security_invoker = true) as
  select id, title, event_date, starts_at, ends_at, status, event_type, capacity
  from events.events
  where visibility = 'public' and status in ('confirmed','in_progress');

-- Same-day overlaps between confirmed events — flagged for humans, never
-- blocked by the DB (docs §2 rule 5). Null times = all-day = clashes with
-- anything that date.
create or replace view events.conflicts with (security_invoker = true) as
  select a.id as event_a, b.id as event_b, a.event_date
  from events.events a
  join events.events b on b.event_date = a.event_date and b.id > a.id
  where a.status in ('confirmed','in_progress')
    and b.status in ('confirmed','in_progress')
    and (a.starts_at is null or b.starts_at is null
         or (a.starts_at <= coalesce(b.ends_at, b.starts_at)
             and b.starts_at <= coalesce(a.ends_at, a.starts_at)));

-- ---------------------------------------------------------------------
--  6) Row-Level Security
--     Seeing an event ≠ seeing its money (docs §7): event rows carry no
--     amounts; finance stays behind finance.view.
-- ---------------------------------------------------------------------
alter table events.events enable row level security;
alter table events.tasks  enable row level security;

drop policy if exists "events_events_select" on events.events;
drop policy if exists "events_events_public" on events.events;
drop policy if exists "events_events_write"  on events.events;
drop policy if exists "events_tasks_select"  on events.tasks;
drop policy if exists "events_tasks_write"   on events.tasks;

-- (select ...) wrapper = one InitPlan eval per statement, not per row (MODULE-TEMPLATE.md §1)
-- staff view everything
create policy "events_events_select" on events.events for select to authenticated
  using ((select core.has_permission('events.view')));
-- anyone (incl. anon) reads published rows — the feed is public by default
create policy "events_events_public" on events.events for select to anon, authenticated
  using (visibility = 'public' and status in ('confirmed','in_progress'));
-- direct create/edit (bookings UI, Phase 2); module projections are
-- SECURITY DEFINER triggers and bypass this
create policy "events_events_write" on events.events for all to authenticated
  using ((select core.has_permission('events.manage')))
  with check ((select core.has_permission('events.manage')));

create policy "events_tasks_select" on events.tasks for select to authenticated
  using ((select core.has_permission('events.view')));
create policy "events_tasks_write" on events.tasks for all to authenticated
  using ((select core.has_permission('events.tasks')))
  with check ((select core.has_permission('events.tasks')));

-- ---------------------------------------------------------------------
--  Grants (RLS still gates every statement). Anon gets COLUMN-level select
--  only on published fields — notes/owner/source are unreachable even if
--  the schema is exposed; tasks are granted (RLS yields zero rows) so the
--  calendar view's join doesn't error for public readers.
-- ---------------------------------------------------------------------
grant usage on schema events to authenticated, anon;
grant select, insert, update, delete on events.events, events.tasks to authenticated;
grant select (id, title, event_date, starts_at, ends_at, status, visibility, event_type, capacity)
  on events.events to anon;
grant select on events.tasks to anon;
grant select on events.calendar, events.conflicts to authenticated;
grant select on events.feed to authenticated, anon;

-- =====================================================================
--  QUOTES → SPINE INTEGRATION (the first projector; the pattern every
--  module copies — see docs §2 and MODULE-TEMPLATE.md)
-- =====================================================================

-- Parse a time out of the free-text hours field ('09:00–16:00'); never throws.
create or replace function quotes.try_time(t text)
returns time language plpgsql immutable as $$
begin
  return t::time;
exception when others then
  return null;
end; $$;

-- Project one quote into events.events. Idempotent upsert on the provenance
-- key. Quote-sourced events are ALWAYS internal (titles carry customer PII).
-- Guarded: triggers/backfill run it as the acting user or as postgres; a
-- direct caller needs quotes.view (and it is not granted to clients anyway).
create or replace function quotes.project_quote(q quotes.quotes)
returns void language plpgsql security definer
set search_path = quotes, events, finance, core, public
as $$
declare
  v_status text;
  v_starts time;
  v_ends   time;
begin
  if auth.uid() is not null and not core.has_permission('quotes.view') then
    raise exception 'permission denied';
  end if;

  if q.event_confirmed then
    v_status := 'confirmed';               -- archiving history never cancels a confirmed event
  elsif q.status = 'sent' and not q.archived then
    v_status := 'tentative';               -- decision 2026-07-09: pipeline visible, internal
  end if;

  -- No date, or nothing calendar-worthy (draft/declined/expired/archived):
  -- cancel an existing projection and its open money plan, then stop.
  if q.event_date is null or v_status is null then
    update events.events set status = 'cancelled'
    where source_module = 'quotes' and source_id = q.id and status <> 'cancelled';
    if v_status is null then
      update finance.expected set status = 'cancelled'
      where source_module = 'quotes'
        and source_ref in (q.id::text || ':deposit', q.id::text || ':balance')
        and status = 'open';
    end if;
    return;
  end if;

  v_starts := quotes.try_time(substring(q.hours from '^\s*(\d{1,2}[:.]\d{2})'));
  v_ends   := quotes.try_time(substring(q.hours from '(\d{1,2}[:.]\d{2})\s*$'));
  if v_ends is not distinct from v_starts then v_ends := null; end if;

  insert into events.events as ev
    (title, event_date, starts_at, ends_at, status, visibility, event_type,
     source_module, source_id, owner_id)
  values
    (trim(q.customer_name ||
       case when q.event_type <> '' then ' — ' || q.event_type else '' end),
     q.event_date, v_starts, v_ends, v_status, 'internal',
     coalesce(nullif(q.event_type, ''), 'אירוע'), 'quotes', q.id, q.created_by)
  on conflict (source_module, source_id) where source_module is not null
  do update set
    title      = excluded.title,
    event_date = excluded.event_date,
    starts_at  = excluded.starts_at,
    ends_at    = excluded.ends_at,
    event_type = excluded.event_type,
    -- never resurrect past manual lifecycle moves (done/settled), and never
    -- touch visibility/notes/owner — those belong to the calendar side
    status = case when ev.status in ('done','settled') then ev.status
                  else excluded.status end;
end; $$;

create or replace function quotes.project_event()
returns trigger language plpgsql security definer
set search_path = quotes, events, finance, public
as $$
begin
  if tg_op = 'DELETE' then
    -- an unsigned quote can be deleted; its projection goes with it entirely
    delete from events.events where source_module = 'quotes' and source_id = old.id;
    update finance.expected set status = 'cancelled'
    where source_module = 'quotes'
      and source_ref in (old.id::text || ':deposit', old.id::text || ':balance')
      and status = 'open';
    return old;
  end if;
  perform quotes.project_quote(new);
  return new;
end; $$;

drop trigger if exists quotes_quotes_project on quotes.quotes;
create trigger quotes_quotes_project
  after insert or update or delete on quotes.quotes
  for each row execute function quotes.project_event();

-- ---------------------------------------------------------------------
--  The money plan (docs §3c): deposit + balance expectations for a signed
--  quote. One shared body for the signing trigger AND the backfill.
--  Deposit due = signing + N days; N in quotes.settings.quote_defaults
--  ('deposit_due_days', default 7) — owner-editable, no deploy.
-- ---------------------------------------------------------------------
create or replace function quotes.plan_money_for_quote(p_quote uuid)
returns void language plpgsql security definer
set search_path = quotes, events, finance, core, public
as $$
declare
  q         quotes.quotes%rowtype;
  v_event   uuid;
  v_deposit numeric(12,2);
  v_days    int;
begin
  if auth.uid() is not null and not core.has_permission('quotes.contracts') then
    raise exception 'permission denied';
  end if;

  select * into q from quotes.quotes where id = p_quote;
  if not found or q.final_price is null or q.final_price <= 0 then
    return;                                          -- no price, no money plan
  end if;

  select id into v_event from events.events
  where source_module = 'quotes' and source_id = q.id;

  v_days    := coalesce((select (s.quote_defaults->>'deposit_due_days')::int
                         from quotes.settings s where s.id), 7);
  v_deposit := case when coalesce(q.deposit_pct, 0) > 0
                    then round(q.final_price * q.deposit_pct / 100, 2) else 0 end;

  -- Declare this a posting function for the duration of the two inserts, the
  -- same contract finance.record_payment() and pos.post_day() follow. Required
  -- since 54's finance.expected_guard(): 'events' is a quotes-OWNED category,
  -- so a write to it is only legitimate from here — and the guard must decide
  -- that from the GUC, never from the row's own source_module, which any
  -- finance.manage holder could set to 'quotes' themselves.
  perform set_config('levyam.finance_posting', 'on', true);

  if v_deposit > 0 then
    insert into finance.expected
      (direction, category, amount, due_date, reason, event_id, source_module, source_ref)
    values ('in', 'events', v_deposit, current_date + v_days, 'deposit',
            v_event, 'quotes', q.id::text || ':deposit')
    on conflict (source_module, source_ref) where source_module is not null do nothing;
  end if;

  if q.final_price - v_deposit > 0 then
    insert into finance.expected
      (direction, category, amount, due_date, reason, event_id, source_module, source_ref)
    values ('in', 'events', q.final_price - v_deposit, q.event_date, 'balance',
            v_event, 'quotes', q.id::text || ':balance')
    on conflict (source_module, source_ref) where source_module is not null do nothing;
  end if;

  -- back off immediately: the GUC is transaction-local, and leaving it on would
  -- hand the rest of this transaction a free pass through both money guards
  perform set_config('levyam.finance_posting', '', true);
end; $$;

-- Runs AFTER the existing quotes_contracts_confirm trigger (alphabetical
-- firing order: confirm < plan_money), so the quote is already confirmed and
-- its event projected when the plan is written.
create or replace function quotes.plan_money_on_sign()
returns trigger language plpgsql security definer
set search_path = quotes, public
as $$
begin
  if new.status = 'signed' and old.status is distinct from 'signed' then
    perform quotes.plan_money_for_quote(new.quote_id);
  end if;
  return new;
end; $$;

drop trigger if exists quotes_contracts_plan_money on quotes.contracts;
create trigger quotes_contracts_plan_money
  after update on quotes.contracts
  for each row execute function quotes.plan_money_on_sign();

-- ---------------------------------------------------------------------
--  Marking a quote PAID settles its plan: every open expectation fulfills
--  and posts income with provenance — money moves into finance without a
--  human re-typing it. (The finance UI pass makes the manual 'events'
--  income category derived-only so it can't be typed twice — docs §3b.)
-- ---------------------------------------------------------------------
create or replace function quotes.settle_on_paid()
returns trigger language plpgsql security definer
set search_path = quotes, finance, public
as $$
declare
  exp         record;
  v_entry     uuid;
  v_remaining numeric(12,2);
  v_seq       int;
begin
  if new.status = 'paid' and old.status is distinct from 'paid' then
    perform set_config('levyam.finance_posting', 'on', true);
    for exp in
      select * from finance.expected
      where source_module = 'quotes'
        and source_ref in (new.id::text || ':deposit', new.id::text || ':balance')
        and status = 'open'
      order by due_date nulls last
      for update
    loop
      -- Settle only what is still OWED. Before partial payments existed this
      -- posted exp.amount unconditionally, so a deposit already part-paid
      -- through record_payment() would post a second time at its FULL value
      -- when the quote flipped to 'paid' — double-counting the income.
      v_remaining := exp.amount - exp.paid_amount;
      -- Already fully paid but still flagged open (an audited owner edit can
      -- leave it that way): settle the STATUS and move on. Skipping outright
      -- left it in the open list and reconciliation's overdue check forever,
      -- reported as overdue for 0 ₪.
      if v_remaining <= 0 then
        update finance.expected set status = 'fulfilled' where id = exp.id;
        continue;
      end if;

      -- Own ':pN' slot in the same grammar record_payment() uses, so a
      -- settlement following a partial payment cannot collide with it.
      select count(*) + 1 into v_seq
        from finance.entries
       where source_module = 'quotes'
         and source_ref like 'expected:' || exp.id || '%';

      insert into finance.entries
        (kind, category, amount, entry_date, note, source_module, source_ref, event_id)
      values
        ('income', exp.category, v_remaining, coalesce(new.paid_date, current_date),
         exp.reason || ' — ' || new.customer_name || ' (' || new.quote_number || ')',
         'quotes', 'expected:' || exp.id || ':p' || v_seq, exp.event_id)
      -- No `on conflict do nothing` any more. With a counted ':pN' ref the value
      -- is fresh by construction, so the conflict arm could only fire on a state
      -- that entries_guard makes impossible — and its silent outcome was the bad
      -- one: v_entry stays null, the expectation stays open, and a quote already
      -- marked `paid` quietly has no income posted against it. Idempotency now
      -- rests on `status = 'open'` plus the cursor's FOR UPDATE lock (both above)
      -- and on the `continue when v_remaining <= 0` guard, so a genuine unique
      -- violation here means a real invariant broke and must fail loudly —
      -- matching how record_payment() treats the same impossible case.
      returning id into v_entry;
      update finance.expected
      set status = 'fulfilled', fulfilled_by = v_entry, paid_amount = exp.amount
      where id = exp.id;
    end loop;
    perform set_config('levyam.finance_posting', '', true);
  end if;
  return new;
end; $$;

drop trigger if exists quotes_quotes_settle on quotes.quotes;
create trigger quotes_quotes_settle
  after update on quotes.quotes
  for each row execute function quotes.settle_on_paid();

-- ---------------------------------------------------------------------
--  Backfill — every projector ships one (docs §6 rule 3). Idempotent.
--  Projects ALL existing quotes; creates expectations only for signed,
--  unpaid, FUTURE events (auto-posting the past would double-count the
--  manual finance entries the owner already typed — history stays manual).
--  Callable by events.manage holders from the app, or as postgres from the
--  SQL editor / management API.
-- ---------------------------------------------------------------------
create or replace function quotes.backfill_events()
returns jsonb language plpgsql security definer
set search_path = quotes, events, finance, core, public
as $$
declare
  q           quotes.quotes%rowtype;
  v_projected int := 0;
  v_planned   int := 0;
begin
  if auth.uid() is not null and not core.has_permission('events.manage') then
    raise exception 'permission denied';
  end if;

  for q in select * from quotes.quotes loop
    perform quotes.project_quote(q);
    v_projected := v_projected + 1;

    if q.event_confirmed and q.status <> 'paid'
       and q.event_date is not null and q.event_date >= current_date
       and exists (select 1 from quotes.contracts c
                   where c.quote_id = q.id and c.status = 'signed') then
      perform quotes.plan_money_for_quote(q.id);
      v_planned := v_planned + 1;
    end if;
  end loop;

  return jsonb_build_object('projected', v_projected, 'money_planned', v_planned);
end; $$;

-- Internal helpers are not client-callable; the guarded backfill is.
revoke execute on function quotes.project_quote(quotes.quotes) from public, authenticated, anon;
revoke execute on function quotes.plan_money_for_quote(uuid)   from public, authenticated, anon;
revoke execute on function quotes.backfill_events()             from public;
grant  execute on function quotes.backfill_events() to authenticated;
-- Internal helper used by the projection triggers; kept executable by
-- `authenticated` because the non-definer triggers call it as the invoker.
revoke all    on function quotes.try_time(text) from public;
grant  execute on function quotes.try_time(text) to authenticated;

-- =====================================================================
--  SEED DATA (idempotent — safe to re-run)
-- =====================================================================

-- Registered DISABLED: permissions need the module key (FK), but the launcher
-- must not show a tile until the Phase 2 calendar UI exists (my_modules()
-- filters on enabled).
insert into core.modules (key, label, icon, enabled, sort) values
  ('events', 'יומן ואירועים', '📅', false, 25)
on conflict (key) do nothing;

insert into core.permissions (key, module, action, label) values
  ('events.view',   'events', 'view',   'צפייה ביומן ובאירועים'),
  ('events.manage', 'events', 'manage', 'יצירה ועריכה של אירועים'),
  ('events.tasks',  'events', 'tasks',  'סימון וניהול משימות הכנה')
on conflict (key) do nothing;

-- owner + manager: everything; staff: see the calendar + work the prep tasks
insert into core.role_permissions (role_id, permission_id)
select r.id, p.id from core.roles r join core.permissions p
  on p.key in ('events.view','events.manage','events.tasks')
where r.key in ('owner','manager')
on conflict do nothing;

insert into core.role_permissions (role_id, permission_id)
select r.id, p.id from core.roles r join core.permissions p
  on p.key in ('events.view','events.tasks')
where r.key = 'staff'
on conflict do nothing;

-- =====================================================================
-- schema/42_pos_platform.sql
-- =====================================================================
-- =====================================================================
--  Lev Yam platform — POS PLATFORM LAYER
--  Run in the Supabase SQL editor AFTER 40_events.sql (the event_id FK
--  below needs events.events). Then add `pos` under Settings → API →
--  Exposed schemas.
--
--  Design: docs/plans/pos-module.md. 10_pos.sql stays the LIVE tool's
--  schema — pos.html keeps working untouched through the parity trial.
--  This file is additive only:
--    * `pos` schema for platform-side functions (tables stay in `public`
--      until cut-over — the live tool writes them by name).
--    * pos_bills.event_id — attach a bill to a spine event (P&L).
--    * AUTHENTICATED RLS via core.has_permission() alongside the existing
--      anon policies (today's live posture; dropping anon = cut-over task).
--    * Permission checks inside the shared SECURITY DEFINER RPCs for
--      authenticated callers (anon = pos.html keeps today's behavior).
--    * pos.close_day(date) — the business-day posting rule: one finance
--      row per leg (cash/card income, food/labor expense), idempotent,
--      corrections posted as delta rows (never edits).
--    * Seeds: the 8 real pos.* permission keys (mirroring pos.html's
--      ROLE_PERMS) replacing the Phase-0 placeholders, granted per role.
-- =====================================================================

create schema if not exists pos;

-- ---------------------------------------------------------------------
--  1) Spine attachment: bills can belong to an event (optional)
-- ---------------------------------------------------------------------
alter table public.pos_bills add column if not exists event_id uuid references events.events(id);
create index if not exists pos_bills_event_idx on public.pos_bills (event_id)
  where event_id is not null;

-- ---------------------------------------------------------------------
--  2) RLS for platform users (anon policies from 10_pos.sql stay put)
--     view    → read the floor & bills
--     order   → work tables (open/edit/sync carts)
--     manage  → touch paid bills directly (archive, attach event)
--     costs_* → log expenses of that kind; manage may fix/delete
-- ---------------------------------------------------------------------
drop policy if exists "pos_tables_select_auth" on public.pos_tables;
drop policy if exists "pos_tables_write_auth"  on public.pos_tables;
-- (select ...) wrapper = one InitPlan eval per statement, not per row (MODULE-TEMPLATE.md §1)
create policy "pos_tables_select_auth" on public.pos_tables for select to authenticated
  using ((select core.has_permission('pos.view')));
create policy "pos_tables_write_auth" on public.pos_tables for all to authenticated
  using ((select core.has_permission('pos.order')))
  with check ((select core.has_permission('pos.order')));

drop policy if exists "pos_bills_select_auth" on public.pos_bills;
drop policy if exists "pos_bills_write_auth"  on public.pos_bills;
create policy "pos_bills_select_auth" on public.pos_bills for select to authenticated
  using ((select core.has_permission('pos.view')));
create policy "pos_bills_write_auth" on public.pos_bills for update to authenticated
  using ((select core.has_permission('pos.manage')))
  with check ((select core.has_permission('pos.manage')));

drop policy if exists "pos_bill_items_select_auth" on public.pos_bill_items;
create policy "pos_bill_items_select_auth" on public.pos_bill_items for select to authenticated
  using ((select core.has_permission('pos.view')));

drop policy if exists "pos_expenses_select_auth" on public.pos_expenses;
drop policy if exists "pos_expenses_insert_auth" on public.pos_expenses;
drop policy if exists "pos_expenses_write_auth"  on public.pos_expenses;
-- raw expense rows carry labor (payroll) amounts — reports-level only; the
-- ops view reads expenses through pos_day_report, which strips labor/money
create policy "pos_expenses_select_auth" on public.pos_expenses for select to authenticated
  using ((select core.has_permission('pos.reports')));
-- kind is 'food' | 'labor' → permission key 'pos.costs_food' / 'pos.costs_labor'
-- (references the row's kind column, so it stays a per-row eval by design)
create policy "pos_expenses_insert_auth" on public.pos_expenses for insert to authenticated
  with check (core.has_permission('pos.costs_' || kind));
create policy "pos_expenses_write_auth" on public.pos_expenses for delete to authenticated
  using ((select core.has_permission('pos.manage')));

grant select, insert, update, delete on public.pos_tables   to authenticated;
grant select, update                 on public.pos_bills    to authenticated;
grant select                         on public.pos_bill_items to authenticated;
grant select, insert, delete         on public.pos_expenses to authenticated;
-- NOTE: the v_sales_* views are deliberately NOT granted to authenticated —
-- they are plain (owner-rights) views over pos_bills and would bypass the
-- pos.reports money gate; the permission-aware pos_day_report RPC is the API.

-- ---------------------------------------------------------------------
--  3) The shared RPCs learn platform permissions.
--     Redefined (same signatures 10_pos.sql declares) with a guard that
--     only binds AUTHENTICATED callers — anon (pos.html + its in-app PIN)
--     keeps today's behavior until cut-over.
-- ---------------------------------------------------------------------
create or replace function pos.require(p_perm text)
returns void language plpgsql
set search_path = core, public as $$
begin
  if auth.role() = 'authenticated' and not core.has_permission(p_perm) then
    raise exception 'אין הרשאה (%)', p_perm;
  end if;
end; $$;

create or replace function public.pos_close_table(p_bill jsonb, p_items jsonb)
returns void language plpgsql security definer set search_path = public, pos as $$
declare
  v_id       text    := p_bill->>'id';
  v_oh       numeric := coalesce((p_bill->>'oh_charge')::numeric, 0);
  v_extras   numeric := coalesce((p_bill->>'extras_total')::numeric, 0);
  v_discount numeric := coalesce((p_bill->>'discount')::numeric, 0);
  v_grand    numeric := coalesce((p_bill->>'grand_total')::numeric, 0);
  v_tip      numeric := coalesce((p_bill->>'tip')::numeric, 0);
  v_cash     numeric := coalesce((p_bill->>'cash_paid')::numeric, 0);
  v_card     numeric := coalesce((p_bill->>'card_paid')::numeric, 0);
begin
  perform pos.require('pos.order');
  -- plan invariant #1, enforced where the money lands: totals must be
  -- internally consistent (these bills feed pos.close_day → finance)
  if v_grand <> v_oh + v_extras - v_discount then
    raise exception 'חשבון לא עקבי: סה״כ (%) שונה מ-בית פתוח (%) + תוספות (%) − הנחה (%)', v_grand, v_oh, v_extras, v_discount;
  end if;
  if v_cash + v_card <> v_grand + v_tip then
    raise exception 'חשבון לא עקבי: מזומן + אשראי (%) שונה מסה״כ + טיפ (%)', v_cash + v_card, v_grand + v_tip;
  end if;
  insert into public.pos_bills (
    id, table_num, name, status, closed_by, guests_adults, guests_children,
    pricing_mode, opened_at, paid_at, items_count,
    oh_charge, extras_total, menu_value, discount, grand_total, tip, cash_paid, card_paid, items
  ) values (
    v_id,
    (p_bill->>'table_num')::int, p_bill->>'name',
    coalesce(p_bill->>'status','paid'), p_bill->>'closed_by',
    coalesce((p_bill->>'guests_adults')::int,0),
    coalesce((p_bill->>'guests_children')::int,0),
    coalesce(p_bill->>'pricing_mode','open_house'),
    (p_bill->>'opened_at')::timestamptz,
    coalesce((p_bill->>'paid_at')::timestamptz, now()),
    coalesce((p_bill->>'items_count')::int,0),
    coalesce((p_bill->>'oh_charge')::numeric,0),
    coalesce((p_bill->>'extras_total')::numeric,0),
    coalesce((p_bill->>'menu_value')::numeric,0),
    coalesce((p_bill->>'discount')::numeric,0),
    coalesce((p_bill->>'grand_total')::numeric,0),
    coalesce((p_bill->>'tip')::numeric,0),
    coalesce((p_bill->>'cash_paid')::numeric,0),
    coalesce((p_bill->>'card_paid')::numeric,0),
    coalesce(p_bill->'items','[]'::jsonb)
  )
  on conflict (id) do update set
    status=excluded.status, paid_at=excluded.paid_at,
    cash_paid=excluded.cash_paid, card_paid=excluded.card_paid,
    discount=excluded.discount, tip=excluded.tip,
    grand_total=excluded.grand_total, items=excluded.items;

  delete from public.pos_bill_items where bill_id = v_id;
  insert into public.pos_bill_items
    (bill_id, table_num, paid_at, item_name, category, is_open_house, is_custom, unit_price, qty)
  select v_id, (p_bill->>'table_num')::int,
         coalesce((p_bill->>'paid_at')::timestamptz, now()),
         it->>'item_name', it->>'category',
         coalesce((it->>'is_open_house')::boolean,false),
         coalesce((it->>'is_custom')::boolean,false),
         coalesce((it->>'unit_price')::numeric,0),
         coalesce((it->>'qty')::int,0)
  from jsonb_array_elements(coalesce(p_items,'[]'::jsonb)) as it;

  delete from public.pos_tables where id = v_id;
end; $$;

create or replace function public.pos_reopen_bill(p_id text, p_num int)
returns void language plpgsql security definer set search_path = public, pos as $$
begin
  perform pos.require('pos.order');
  insert into public.pos_tables (id, num, name, guests_adults, guests_children, pricing_mode, opened_at, items)
  select b.id, p_num, b.name, b.guests_adults, b.guests_children, b.pricing_mode, b.opened_at, b.items
  from public.pos_bills b where b.id = p_id;
  delete from public.pos_bills where id = p_id;
end; $$;

create or replace function public.pos_mark_item(p_id text, p_item_id text, p_ready boolean)
returns void language plpgsql security definer set search_path = public, pos as $$
begin
  perform pos.require('pos.kitchen');
  update public.pos_tables t
  set items = coalesce((
        select jsonb_agg(
          case when e->>'id' = p_item_id
               then e || jsonb_build_object('done',
                      case when p_ready then coalesce((e->>'sent')::int, 0)
                                        else coalesce((e->>'served')::int, 0) end)
               else e end)
        from jsonb_array_elements(t.items) e), '[]'::jsonb),
      updated_at = now()
  where t.id = p_id;
end; $$;

-- Day report: authenticated callers without pos.reports get the OPS view —
-- money fields stripped IN THE DB (revenue/cash/card/tips/discounts/avg_bill
-- + labor). Anon (pos.html) keeps the full payload; its manager password
-- gates client-side, today's live behavior.
create or replace function public.pos_day_report(p_date date)
returns jsonb language plpgsql security definer set search_path = public, pos, core as $$
declare
  rep jsonb;
begin
  perform pos.require('pos.analytics');
  select jsonb_build_object(
    'date', p_date,
    'summary', (select jsonb_build_object(
        'bills',     count(*),
        'covers',    coalesce(sum(headcount), 0),
        'revenue',   coalesce(sum(grand_total), 0),
        'cash',      coalesce(sum(cash_paid), 0),
        'card',      coalesce(sum(card_paid), 0),
        'tips',      coalesce(sum(tip), 0),
        'discounts', coalesce(sum(discount), 0),
        'avg_bill',  coalesce(round(avg(grand_total), 0), 0),
        'avg_minutes', coalesce(round(avg(duration_minutes), 0), 0)
      ) from public.pos_bills
      where status = 'paid' and (paid_at at time zone 'Asia/Jerusalem')::date = p_date),
    'food',  (select coalesce(sum(amount), 0) from public.pos_expenses where business_date = p_date and kind = 'food'),
    'labor', (select coalesce(sum(amount), 0) from public.pos_expenses where business_date = p_date and kind = 'labor'),
    'items', coalesce((select jsonb_agg(jsonb_build_object(
               'name', item_name, 'category', category, 'units', units, 'value', menu_value))
             from (select item_name, category, sum(qty) as units, sum(line_total) as menu_value
                   from public.pos_bill_items
                   where (paid_at at time zone 'Asia/Jerusalem')::date = p_date
                   group by item_name, category order by sum(qty) desc) itm), '[]'::jsonb),
    'expenses', coalesce((select jsonb_agg(jsonb_build_object(
               'id', id, 'kind', kind, 'amount', amount, 'note', note, 'by', created_by, 'at', created_at)
               order by created_at)
             from public.pos_expenses where business_date = p_date), '[]'::jsonb)
  ) into rep;

  if auth.role() = 'authenticated' and not core.has_permission('pos.reports') then
    -- ops view is an ALLOWLIST: money fields never materialize for non-reports
    -- callers, so a summary field added later is private by default
    rep = jsonb_set(rep, '{summary}', jsonb_build_object(
      'bills',       rep #> '{summary,bills}',
      'covers',      rep #> '{summary,covers}',
      'avg_minutes', rep #> '{summary,avg_minutes}'));
    rep = rep - 'labor';
    rep = jsonb_set(rep, '{expenses}', coalesce(
      (select jsonb_agg(e) from jsonb_array_elements(rep->'expenses') e where e->>'kind' <> 'labor'),
      '[]'::jsonb));
    if not core.has_permission('pos.costs_food') then
      rep = rep - 'food';
      rep = jsonb_set(rep, '{expenses}', '[]'::jsonb);
    end if;
  end if;
  return rep;
end; $$;

-- ---------------------------------------------------------------------
--  4) pos.close_day — the business day posts to finance (docs §3b/§5).
--     One row per leg: income 'pos' cash / card (method inside source_ref
--     — the posting unique index has no payment_method), expenses
--     'pos_food' / 'pos_labor'. Idempotent: re-running an unchanged day
--     posts nothing. A changed day (late void, added expense) posts a
--     DELTA row 'pos:<date>:<leg>:rN' — derived rows are never edited.
--     Card income posts under payment_method 'grow' (the card terminal).
-- ---------------------------------------------------------------------
create or replace function pos.close_day(p_date date)
returns jsonb
language plpgsql security definer
set search_path = pos, public, finance, core as $$
declare
  v_cash  numeric; v_card numeric; v_food numeric; v_labor numeric;
  leg record;
  posted jsonb := '[]'::jsonb;
  v_current numeric; v_n int; v_delta numeric; v_ref text; v_entry uuid;
begin
  if not core.has_permission('pos.manage') then
    raise exception 'אין הרשאה (pos.manage)';
  end if;

  -- Income = grand_total per bill (net of discount, BEFORE tip — tips never
  -- post). Per-bill split: the card leg is capped at the bill's revenue
  -- (card overpayment = card tip), the cash leg is the remainder — so
  -- cash + card = revenue exactly, both legs non-negative.
  select coalesce(sum(least(card_paid, grand_total)), 0),
         coalesce(sum(grand_total - least(card_paid, grand_total)), 0)
    into v_card, v_cash
  from public.pos_bills
  where status = 'paid' and (paid_at at time zone 'Asia/Jerusalem')::date = p_date;

  select coalesce(sum(amount) filter (where kind = 'food'), 0),
         coalesce(sum(amount) filter (where kind = 'labor'), 0)
    into v_food, v_labor
  from public.pos_expenses where business_date = p_date;

  perform set_config('levyam.finance_posting', 'on', true);
  for leg in
    select * from (values
      ('cash',  'income',  'pos',       v_cash),
      ('card',  'income',  'pos',       v_card),
      ('food',  'expense', 'pos_food',  v_food),
      ('labor', 'expense', 'pos_labor', v_labor)
    ) as t(leg, kind, category, amount)
  loop
    v_ref := 'pos:' || p_date || ':' || leg.leg;
    select coalesce(sum(amount), 0), count(*) into v_current, v_n
    from finance.entries
    where source_module = 'pos'
      and (source_ref = v_ref or source_ref like v_ref || ':r%');

    v_delta := leg.amount - v_current;
    if v_delta = 0 then continue; end if;

    insert into finance.entries
      (kind, category, amount, payment_method, entry_date, note, source_module, source_ref)
    values (
      leg.kind, leg.category, v_delta,
      case leg.leg when 'cash' then 'cash' when 'card' then 'grow' else null end,
      p_date,
      case when v_n = 0 then 'סגירת יום ' || to_char(p_date, 'DD.MM')
           else 'תיקון סגירת יום ' || to_char(p_date, 'DD.MM') end,
      'pos',
      case when v_n = 0 then v_ref else v_ref || ':r' || (v_n + 1) end
    )
    returning id into v_entry;

    posted = posted || jsonb_build_object(
      'leg', leg.leg, 'amount', v_delta, 'entry_id', v_entry,
      'correction', v_n > 0);
  end loop;
  perform set_config('levyam.finance_posting', '', true);

  return jsonb_build_object(
    'date', p_date,
    'cash', v_cash, 'card', v_card, 'food', v_food, 'labor', v_labor,
    'posted', posted);
end; $$;

grant usage on schema pos to authenticated;
grant execute on function pos.close_day(date) to authenticated;
grant execute on function public.pos_close_table(jsonb, jsonb) to authenticated;
grant execute on function public.pos_reopen_bill(text, int)    to authenticated;
grant execute on function public.pos_mark_item(text, text, bool) to authenticated;
grant execute on function public.pos_day_report(date)          to authenticated;

-- ---------------------------------------------------------------------
--  SEED DATA — moved to 45_pos_seeds.sql (2026-07-15). This file targets
--  pre-cutover public.pos_* tables and cannot run on a post-43 database,
--  so the seeds (module row, permission keys, role grants) live in their
--  own always-runnable file. On a FRESH replay, run 45 after this file.
-- ---------------------------------------------------------------------

-- =====================================================================
-- schema/43_pos_cutover.sql
-- =====================================================================
-- =====================================================================
--  Lev Yam platform — POS CUT-OVER & HARDENING
--  Run in the Supabase SQL editor AFTER 42_pos_platform.sql, once pos.html
--  has been redirected to /app/pos (anon access is dropped here — pos.html
--  can no longer use it). Idempotent where Postgres allows (schema moves
--  are a no-op on re-run; DROP FUNCTION/POLICY use IF EXISTS).
--
--  Design: docs/plans/pos-cutover-hardening.md. This file:
--    1) Moves pos_tables/pos_bills/pos_bill_items/pos_expenses (+ the
--       v_sales_* views) from `public` into the `pos` schema — closes the
--       "known consolidation debt" (ARCHITECTURE.md §5).
--    2) Drops the anon RLS policies + grants from 10_pos.sql — the last
--       anon/no-JWT path into the platform is gone (ARCHITECTURE.md
--       invariant 1: RLS + authenticated JWT is the only gate).
--    3) Re-defines the shared RPCs in `pos` (schema-qualifying every
--       pos_* table reference — function bodies don't follow a table's
--       ALTER ... SET SCHEMA the way views/policies/grants do) and drops
--       their old `public.*` counterparts.
--    4) created_by/closed_by hardened via BEFORE INSERT triggers reading
--       auth.jwt() — the client-submitted value is now ignored, not just
--       defaulted.
--    5) pos_close_table recomputes item prices, the open-house charge, and
--       extras_total (sum of the now-validated lines) server-side against a
--       hardcoded mirror of menu.ts, rejecting a mismatch on any of the three
--       (validation only — menu.ts stays the source of truth; no menu-as-data
--       table/admin UI in this initiative; custom items keep their client-
--       declared price uncontested, the documented escape hatch).
--    6) pos.range_report(from, to) — one aggregate query replacing the
--       client's per-day RPC fan-out.
-- =====================================================================

-- ---------------------------------------------------------------------
--  1) Schema move (guarded — ALTER ... SET SCHEMA errors, not no-ops,
--     if the relation is already there, unlike DROP/CREATE OR REPLACE)
-- ---------------------------------------------------------------------
do $$ begin
  if exists (select 1 from pg_tables where schemaname = 'public' and tablename = 'pos_tables') then
    alter table public.pos_tables set schema pos;
  end if;
  if exists (select 1 from pg_tables where schemaname = 'public' and tablename = 'pos_bills') then
    alter table public.pos_bills set schema pos;
  end if;
  if exists (select 1 from pg_tables where schemaname = 'public' and tablename = 'pos_bill_items') then
    alter table public.pos_bill_items set schema pos;
  end if;
  if exists (select 1 from pg_tables where schemaname = 'public' and tablename = 'pos_expenses') then
    alter table public.pos_expenses set schema pos;
  end if;
  if exists (select 1 from pg_views where schemaname = 'public' and viewname = 'v_sales_daily') then
    alter view public.v_sales_daily set schema pos;
  end if;
  if exists (select 1 from pg_views where schemaname = 'public' and viewname = 'v_item_sales') then
    alter view public.v_item_sales set schema pos;
  end if;
  if exists (select 1 from pg_views where schemaname = 'public' and viewname = 'v_category_sales') then
    alter view public.v_category_sales set schema pos;
  end if;
  if exists (select 1 from pg_views where schemaname = 'public' and viewname = 'v_sales_hourly') then
    alter view public.v_sales_hourly set schema pos;
  end if;
end $$;

-- ---------------------------------------------------------------------
--  2) Drop anon policies + grants (tables/views moved with their
--     policies and grants intact — this strips the anon ones only)
-- ---------------------------------------------------------------------
drop policy if exists "pos_tables anon"     on pos.pos_tables;
drop policy if exists "pos_bills anon"      on pos.pos_bills;
drop policy if exists "pos_bill_items anon" on pos.pos_bill_items;
drop policy if exists "pos_expenses anon"   on pos.pos_expenses;

revoke all on pos.pos_tables, pos.pos_bills, pos.pos_bill_items, pos.pos_expenses from anon;
revoke all on pos.v_sales_daily, pos.v_item_sales, pos.v_category_sales, pos.v_sales_hourly from anon;
-- ...and the same default-privilege leftovers for `authenticated`. These tables
-- were born in `public`, where Supabase's default privileges grant ALL to
-- anon/authenticated, and ACLs travel with the object through the `set schema`
-- above. 44_initplan_sweep.sql:64 already cleared exactly these leftovers off
-- the four v_sales_* VIEWS on 2026-07-15 — the TABLES twin was missed, and
-- that is why this survived: TRUNCATE is NOT governed by RLS, so every policy
-- below was bypassable and any signed-in staff account could wipe the billing
-- history in one statement. Found live on prod + staging by
-- supabase/tests/audit-grants.mjs 2026-08-12, revoked on both the same day.
-- The privileges the app actually uses are granted in 42_pos_platform.sql.
revoke truncate, trigger, references
  on pos.pos_tables, pos.pos_bills, pos.pos_bill_items, pos.pos_expenses from authenticated;
-- MAINTAIN is PG17+. Every tier is on 17 today (config.toml pins major_version 17;
-- both cloud projects reported 17.6 on 2026-08-12), but naming it unguarded would
-- make this whole file a syntax error on an older or restored instance — which
-- would abort the migration and leave TRUNCATE granted. Failing open on the
-- privilege is the one outcome this statement exists to prevent, so it is guarded.
do $$
begin
  if current_setting('server_version_num')::int >= 170000 then
    execute 'revoke maintain on pos.pos_tables, pos.pos_bills, pos.pos_bill_items, pos.pos_expenses from authenticated';
  end if;
end $$;

-- ---------------------------------------------------------------------
--  3) Drop the old public-schema RPCs (bodies hardcode public.pos_* —
--     dead the moment the tables above move; replaced in `pos` below)
-- ---------------------------------------------------------------------
drop function if exists public.pos_close_table(jsonb, jsonb);
drop function if exists public.pos_reopen_bill(text, int);
drop function if exists public.pos_mark_item(text, text, bool);
drop function if exists public.pos_day_report(date);

-- ---------------------------------------------------------------------
--  4) Helpers
-- ---------------------------------------------------------------------
-- Permission guard. Anon is gone from pos.* entirely now, so this is a
-- plain check (no more "only enforce for authenticated" carve-out).
create or replace function pos.require(p_perm text)
returns void language plpgsql
set search_path = core, public as $$
begin
  if not core.has_permission(p_perm) then
    raise exception 'אין הרשאה (%)', p_perm;
  end if;
end; $$;

-- Open-house cover charge — mirrors menu.ts OH = { adult: 75, child: 60, family: 60 }
-- (family rate applies to everyone once headcount > 4).
create or replace function pos.oh_charge(p_adults int, p_children int)
returns numeric language sql immutable as $$
  select case when (coalesce(p_adults, 0) + coalesce(p_children, 0)) > 4
    then (coalesce(p_adults, 0) + coalesce(p_children, 0)) * 60
    else coalesce(p_adults, 0) * 75 + coalesce(p_children, 0) * 60
  end
$$;

-- Menu item price mirror (validation only — menu.ts is still the source
-- of truth; keep the two in sync by hand until menu-as-data lands).
-- Returns null for anything not on the menu (custom items are the
-- deliberate escape hatch and are not price-checked here).
create or replace function pos.menu_price(p_name text)
returns numeric language sql immutable as $$
  select case p_name
    when 'טחינה וחמוצים' then 15
    when 'לבנה'          then 20
    when 'סלט כרוב'      then 20
    when 'סלט טבולה'     then 20
    when 'עלי גפן'       then 25
    when 'כרוב ממולא'    then 25
    when 'צלחת ממולאים'  then 45
    when 'זעתר'          then 20
    when 'פיצה'          then 25
    when 'תרד'           then 30
    when 'אספרסו / שחור' then 5
    when 'קפה עם חלב'    then 8
    when 'תה בכוס'       then 8
    when 'קנקן תה'       then 15
    when 'אבטיח טרי'     then 25
    when 'מתוקים'        then 15
    when 'מנת דג'        then 80
    when 'צ''יפס'        then 30
    when 'ארוחת בוקר'    then 65
    when 'עסקית דג'      then 110
    else null
  end
$$;

-- ---------------------------------------------------------------------
--  5) RPCs, moved into `pos` and schema-qualified throughout
-- ---------------------------------------------------------------------
create or replace function pos.pos_close_table(p_bill jsonb, p_items jsonb)
returns void language plpgsql security definer set search_path = pos, public as $$
declare
  v_id       text    := p_bill->>'id';
  v_oh       numeric := coalesce((p_bill->>'oh_charge')::numeric, 0);
  v_extras   numeric := coalesce((p_bill->>'extras_total')::numeric, 0);
  v_discount numeric := coalesce((p_bill->>'discount')::numeric, 0);
  v_grand    numeric := coalesce((p_bill->>'grand_total')::numeric, 0);
  v_tip      numeric := coalesce((p_bill->>'tip')::numeric, 0);
  v_cash     numeric := coalesce((p_bill->>'cash_paid')::numeric, 0);
  v_card     numeric := coalesce((p_bill->>'card_paid')::numeric, 0);
  v_adults   int     := coalesce((p_bill->>'guests_adults')::int, 0);
  v_children int     := coalesce((p_bill->>'guests_children')::int, 0);
  v_computed_extras numeric;
begin
  perform pos.require('pos.order');

  -- server-side price validation: any non-custom line must match the menu
  -- price mirror; custom items are the deliberate no-price-check escape hatch
  -- (lateral join computes menu_price() once per row, not once per operand)
  if exists (
    select 1 from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) it
    cross join lateral (select pos.menu_price(it->>'item_name') as price) m
    where not coalesce((it->>'is_custom')::boolean, false)
      and m.price is not null
      and m.price <> coalesce((it->>'unit_price')::numeric, 0)
  ) then
    raise exception 'מחיר פריט אינו תואם לתפריט';
  end if;

  -- open-house cover charge must match the guest counts (only when billed as open-house)
  if coalesce(p_bill->>'pricing_mode', 'open_house') = 'open_house'
     and v_oh <> pos.oh_charge(v_adults, v_children) then
    raise exception 'סכום בית פתוח (%) אינו תואם למספר הסועדים', v_oh;
  end if;

  -- extras_total must actually be the sum of the (now price-validated) lines —
  -- without this, per-item price checks are cosmetic: a forger could still
  -- submit any extras_total/grand_total as long as it's internally consistent.
  -- Mirrors tableTotals() in logic.ts: open-house mode bills only the non-OH
  -- (is_open_house=false) lines as "extras"; a-la-carte mode bills everything.
  select coalesce(sum(coalesce((it->>'qty')::int, 0) * coalesce((it->>'unit_price')::numeric, 0)), 0)
    into v_computed_extras
  from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) it
  where coalesce(p_bill->>'pricing_mode', 'open_house') <> 'open_house'
     or not coalesce((it->>'is_open_house')::boolean, false);

  if v_extras <> v_computed_extras then
    raise exception 'סכום התוספות (%) אינו תואם לפריטים שהוזמנו (%)', v_extras, v_computed_extras;
  end if;

  -- plan invariant #1, enforced where the money lands: totals must be
  -- internally consistent (these bills feed pos.close_day → finance)
  if v_grand <> v_oh + v_extras - v_discount then
    raise exception 'חשבון לא עקבי: סה״כ (%) שונה מ-בית פתוח (%) + תוספות (%) − הנחה (%)', v_grand, v_oh, v_extras, v_discount;
  end if;
  if v_cash + v_card <> v_grand + v_tip then
    raise exception 'חשבון לא עקבי: מזומן + אשראי (%) שונה מסה״כ + טיפ (%)', v_cash + v_card, v_grand + v_tip;
  end if;

  insert into pos.pos_bills (
    id, table_num, name, status, closed_by, guests_adults, guests_children,
    pricing_mode, opened_at, paid_at, items_count,
    oh_charge, extras_total, menu_value, discount, grand_total, tip, cash_paid, card_paid, items
  ) values (
    v_id,
    (p_bill->>'table_num')::int, p_bill->>'name',
    coalesce(p_bill->>'status','paid'), p_bill->>'closed_by',
    v_adults, v_children,
    coalesce(p_bill->>'pricing_mode','open_house'),
    (p_bill->>'opened_at')::timestamptz,
    coalesce((p_bill->>'paid_at')::timestamptz, now()),
    coalesce((p_bill->>'items_count')::int,0),
    v_oh, v_extras,
    coalesce((p_bill->>'menu_value')::numeric,0),
    v_discount, v_grand, v_tip, v_cash, v_card,
    coalesce(p_bill->'items','[]'::jsonb)
  )
  on conflict (id) do update set
    status=excluded.status, paid_at=excluded.paid_at,
    cash_paid=excluded.cash_paid, card_paid=excluded.card_paid,
    discount=excluded.discount, tip=excluded.tip,
    grand_total=excluded.grand_total, items=excluded.items;

  delete from pos.pos_bill_items where bill_id = v_id;
  insert into pos.pos_bill_items
    (bill_id, table_num, paid_at, item_name, category, is_open_house, is_custom, unit_price, qty)
  select v_id, (p_bill->>'table_num')::int,
         coalesce((p_bill->>'paid_at')::timestamptz, now()),
         it->>'item_name', it->>'category',
         coalesce((it->>'is_open_house')::boolean,false),
         coalesce((it->>'is_custom')::boolean,false),
         coalesce((it->>'unit_price')::numeric,0),
         coalesce((it->>'qty')::int,0)
  from jsonb_array_elements(coalesce(p_items,'[]'::jsonb)) as it;

  delete from pos.pos_tables where id = v_id;
end; $$;

create or replace function pos.pos_reopen_bill(p_id text, p_num int)
returns void language plpgsql security definer set search_path = pos, public as $$
begin
  perform pos.require('pos.order');
  insert into pos.pos_tables (id, num, name, guests_adults, guests_children, pricing_mode, opened_at, items)
  select b.id, p_num, b.name, b.guests_adults, b.guests_children, b.pricing_mode, b.opened_at, b.items
  from pos.pos_bills b where b.id = p_id;
  delete from pos.pos_bills where id = p_id;
end; $$;

create or replace function pos.pos_mark_item(p_id text, p_item_id text, p_ready boolean)
returns void language plpgsql security definer set search_path = pos, public as $$
begin
  perform pos.require('pos.kitchen');
  update pos.pos_tables t
  set items = coalesce((
        select jsonb_agg(
          case when e->>'id' = p_item_id
               then e || jsonb_build_object('done',
                      case when p_ready then coalesce((e->>'sent')::int, 0)
                                        else coalesce((e->>'served')::int, 0) end)
               else e end)
        from jsonb_array_elements(t.items) e), '[]'::jsonb),
      updated_at = now()
  where t.id = p_id;
end; $$;

-- ---------------------------------------------------------------------
--  6) Day / range report — shared core so the two entry points can't
--     drift (both apply the same pos.reports/pos.costs_food money-
--     stripping allowlist).
-- ---------------------------------------------------------------------
create or replace function pos.report_for_range(p_from date, p_to date)
returns jsonb language plpgsql security definer set search_path = pos, core as $$
declare
  rep       jsonb;
  v_reports boolean;
  v_food    boolean;
begin
  perform pos.require('pos.analytics');
  -- checked once up front so every field below can skip its query outright
  -- when the caller isn't entitled to see it, rather than compute-then-redact
  v_reports := core.has_permission('pos.reports');
  v_food    := core.has_permission('pos.costs_food');

  select jsonb_build_object(
    'date', case when p_from = p_to then p_from else null end,
    'from', p_from, 'to', p_to,
    -- ops view is an ALLOWLIST: non-reports callers get exactly these 3
    -- fields computed, nothing money-shaped is ever in scope to leak later
    'summary', (select case when v_reports then jsonb_build_object(
        'bills',     count(*),
        'covers',    coalesce(sum(headcount), 0),
        'revenue',   coalesce(sum(grand_total), 0),
        'cash',      coalesce(sum(cash_paid), 0),
        'card',      coalesce(sum(card_paid), 0),
        'tips',      coalesce(sum(tip), 0),
        'discounts', coalesce(sum(discount), 0),
        'avg_bill',  coalesce(round(avg(grand_total), 0), 0),
        'avg_minutes', coalesce(round(avg(duration_minutes), 0), 0))
      else jsonb_build_object(
        'bills', count(*), 'covers', coalesce(sum(headcount), 0),
        'avg_minutes', coalesce(round(avg(duration_minutes), 0), 0)) end
      from pos.pos_bills
      where status = 'paid' and (paid_at at time zone 'Asia/Jerusalem')::date between p_from and p_to),
    'food',  case when v_food    then (select coalesce(sum(amount), 0) from pos.pos_expenses
                where business_date between p_from and p_to and kind = 'food') end,
    'labor', case when v_reports then (select coalesce(sum(amount), 0) from pos.pos_expenses
                where business_date between p_from and p_to and kind = 'labor') end,
    'items', coalesce((select jsonb_agg(jsonb_build_object(
               'name', item_name, 'category', category, 'units', units, 'value', menu_value))
             from (select item_name, category, sum(qty) as units, sum(line_total) as menu_value
                   from pos.pos_bill_items
                   where (paid_at at time zone 'Asia/Jerusalem')::date between p_from and p_to
                   group by item_name, category order by sum(qty) desc) itm), '[]'::jsonb),
    'expenses', case when p_from <> p_to or not (v_reports or v_food) then '[]'::jsonb
      else coalesce((select jsonb_agg(jsonb_build_object(
               'id', id, 'kind', kind, 'amount', amount, 'note', note, 'by', created_by, 'at', created_at)
               order by created_at)
             from pos.pos_expenses
             where business_date = p_from and (v_reports or kind <> 'labor')), '[]'::jsonb) end
  ) into rep;

  -- absent, not null — a field the query never ran for can't leak later
  if not v_food    then rep = rep - 'food';  end if;
  if not v_reports then rep = rep - 'labor'; end if;
  return rep;
end; $$;

create or replace function pos.pos_day_report(p_date date)
returns jsonb language sql security definer set search_path = pos as $$
  select pos.report_for_range(p_date, p_date);
$$;

-- Replaces the client's per-day fan-out (app-src fetchRangeReport): one
-- aggregate query, no 92-day client cap, no all-or-nothing across N RPCs.
create or replace function pos.range_report(p_from date, p_to date)
returns jsonb language sql security definer set search_path = pos as $$
  select pos.report_for_range(p_from, p_to);
$$;

-- ---------------------------------------------------------------------
--  7) pos.close_day — same posting rule, schema-qualified references
--     updated for the table move (logic unchanged from 42_pos_platform.sql)
-- ---------------------------------------------------------------------
create or replace function pos.close_day(p_date date)
returns jsonb
language plpgsql security definer
set search_path = pos, finance, core as $$
declare
  v_cash  numeric; v_card numeric; v_food numeric; v_labor numeric;
  leg record;
  posted jsonb := '[]'::jsonb;
  v_current numeric; v_n int; v_delta numeric; v_ref text; v_entry uuid;
begin
  if not core.has_permission('pos.manage') then
    raise exception 'אין הרשאה (pos.manage)';
  end if;

  select coalesce(sum(least(card_paid, grand_total)), 0),
         coalesce(sum(grand_total - least(card_paid, grand_total)), 0)
    into v_card, v_cash
  from pos.pos_bills
  where status = 'paid' and (paid_at at time zone 'Asia/Jerusalem')::date = p_date;

  select coalesce(sum(amount) filter (where kind = 'food'), 0),
         coalesce(sum(amount) filter (where kind = 'labor'), 0)
    into v_food, v_labor
  from pos.pos_expenses where business_date = p_date;

  perform set_config('levyam.finance_posting', 'on', true);
  for leg in
    select * from (values
      ('cash',  'income',  'pos',       v_cash),
      ('card',  'income',  'pos',       v_card),
      ('food',  'expense', 'pos_food',  v_food),
      ('labor', 'expense', 'pos_labor', v_labor)
    ) as t(leg, kind, category, amount)
  loop
    v_ref := 'pos:' || p_date || ':' || leg.leg;
    select coalesce(sum(amount), 0), count(*) into v_current, v_n
    from finance.entries
    where source_module = 'pos'
      and (source_ref = v_ref or source_ref like v_ref || ':r%');

    v_delta := leg.amount - v_current;
    if v_delta = 0 then continue; end if;

    insert into finance.entries
      (kind, category, amount, payment_method, entry_date, note, source_module, source_ref)
    values (
      leg.kind, leg.category, v_delta,
      case leg.leg when 'cash' then 'cash' when 'card' then 'grow' else null end,
      p_date,
      case when v_n = 0 then 'סגירת יום ' || to_char(p_date, 'DD.MM')
           else 'תיקון סגירת יום ' || to_char(p_date, 'DD.MM') end,
      'pos',
      case when v_n = 0 then v_ref else v_ref || ':r' || (v_n + 1) end
    )
    returning id into v_entry;

    posted = posted || jsonb_build_object(
      'leg', leg.leg, 'amount', v_delta, 'entry_id', v_entry,
      'correction', v_n > 0);
  end loop;
  perform set_config('levyam.finance_posting', '', true);

  return jsonb_build_object(
    'date', p_date,
    'cash', v_cash, 'card', v_card, 'food', v_food, 'labor', v_labor,
    'posted', posted);
end; $$;

-- ---------------------------------------------------------------------
--  8) created_by / closed_by hardened from the JWT — the client-
--     submitted value is now always overridden, never trusted. Fixes
--     the anon-only gap noted in pos-module.md §8a; pos_bills.closed_by
--     was never actually populated by the platform port (buildBillPayload
--     doesn't send it) so this also starts giving it real values.
-- ---------------------------------------------------------------------
-- one trigger, dispatched by table — pos_expenses.created_by and
-- pos_bills.closed_by are the same "stamp the actor" idiom on two columns
create or replace function pos.set_actor_from_jwt()
returns trigger language plpgsql as $$
declare v_email text := coalesce(auth.jwt()->>'email', 'לא ידוע');
begin
  if TG_TABLE_NAME = 'pos_expenses' then
    new.created_by := v_email;
  else
    new.closed_by := v_email;
  end if;
  return new;
end; $$;

drop trigger if exists pos_expenses_created_by on pos.pos_expenses;
create trigger pos_expenses_created_by before insert on pos.pos_expenses
for each row execute function pos.set_actor_from_jwt();

drop trigger if exists pos_bills_closed_by on pos.pos_bills;
create trigger pos_bills_closed_by before insert on pos.pos_bills
for each row execute function pos.set_actor_from_jwt();

-- superseded by pos.set_actor_from_jwt() above (first cut of this migration
-- created one trigger function per column; consolidated on /simplify review)
drop function if exists pos.set_expense_created_by();
drop function if exists pos.set_bill_closed_by();

-- ---------------------------------------------------------------------
--  9) Grants — authenticated only; anon has no path left into pos.*
-- ---------------------------------------------------------------------
-- revoke-before-grant on every function: Postgres grants EXECUTE to PUBLIC (which
-- includes anon) on creation, so a bare grant leaves an anon path into pos.* —
-- the very thing this cut-over closed at the table level. Found live on prod AND
-- staging by supabase/tests/audit-grants.mjs on 2026-08-12, fixed on both.
revoke all on function pos.pos_reopen_bill(text, int)      from public;
revoke all on function pos.pos_mark_item(text, text, bool) from public;
revoke all on function pos.pos_day_report(date)            from public;
revoke all on function pos.range_report(date, date)        from public;
grant execute on function pos.pos_close_table(jsonb, jsonb)   to authenticated;
grant execute on function pos.pos_reopen_bill(text, int)      to authenticated;
grant execute on function pos.pos_mark_item(text, text, bool) to authenticated;
grant execute on function pos.pos_day_report(date)            to authenticated;
grant execute on function pos.range_report(date, date)        to authenticated;
grant execute on function pos.close_day(date)                 to authenticated;
-- Internal helpers — reached only through the definer functions above, but kept
-- executable by `authenticated` so no indirect non-definer call path can break.
revoke all on function pos.require(text)                from public;
grant execute on function pos.require(text)             to authenticated;
revoke all on function pos.oh_charge(integer, integer)  from public;
grant execute on function pos.oh_charge(integer, integer) to authenticated;
revoke all on function pos.report_for_range(date, date) from public;
grant execute on function pos.report_for_range(date, date) to authenticated;

-- =====================================================================
-- schema/44_initplan_sweep.sql
-- =====================================================================
-- =====================================================================
--  Lev Yam platform — H4: RLS initplan sweep, POS apply (one-shot)
--  Run ONCE in the Supabase SQL editor, AFTER 43_pos_cutover.sql.
--
--  The H4 sweep wraps every policy's permission calls as
--  (select core.has_permission(...)) / (select auth.uid()) so the planner
--  evaluates them once per statement (InitPlan) instead of once per row.
--  Behavior is unchanged; supabase/tests/rls_matrix.sql must pass
--  identically before and after.
--
--  Every schema file was updated with the wrapped form, and all of them are
--  drop-then-create re-runnable — so to apply the sweep to prod, RE-RUN THE
--  MODULE FILES THEMSELVES: 00_core.sql, 01_passkeys.sql, 20_finance.sql,
--  21_finance_spine.sql, 30_quotes.sql, 40_events.sql.
--
--  The ONE exception is POS: 42_pos_platform.sql predates the cut-over and
--  targets public.pos_* tables that no longer exist there (43 moved them,
--  policies included, into the `pos` schema), so a re-run can't reach them.
--  This file re-states ONLY the pos policies at their current home. New
--  modules must be born wrapped (MODULE-TEMPLATE.md §1) — do NOT extend
--  this file.
--
--  pos_expenses_insert_auth (per-row pos.costs_<kind> check by design) is
--  intentionally untouched.
-- =====================================================================

drop policy if exists "pos_tables_select_auth" on pos.pos_tables;
create policy "pos_tables_select_auth" on pos.pos_tables for select to authenticated
  using ((select core.has_permission('pos.view')));
drop policy if exists "pos_tables_write_auth" on pos.pos_tables;
create policy "pos_tables_write_auth" on pos.pos_tables for all to authenticated
  using ((select core.has_permission('pos.order')))
  with check ((select core.has_permission('pos.order')));

drop policy if exists "pos_bills_select_auth" on pos.pos_bills;
create policy "pos_bills_select_auth" on pos.pos_bills for select to authenticated
  using ((select core.has_permission('pos.view')));
drop policy if exists "pos_bills_write_auth" on pos.pos_bills;
create policy "pos_bills_write_auth" on pos.pos_bills for update to authenticated
  using ((select core.has_permission('pos.manage')))
  with check ((select core.has_permission('pos.manage')));

drop policy if exists "pos_bill_items_select_auth" on pos.pos_bill_items;
create policy "pos_bill_items_select_auth" on pos.pos_bill_items for select to authenticated
  using ((select core.has_permission('pos.view')));

drop policy if exists "pos_expenses_select_auth" on pos.pos_expenses;
create policy "pos_expenses_select_auth" on pos.pos_expenses for select to authenticated
  using ((select core.has_permission('pos.reports')));
drop policy if exists "pos_expenses_write_auth" on pos.pos_expenses;
create policy "pos_expenses_write_auth" on pos.pos_expenses for delete to authenticated
  using ((select core.has_permission('pos.manage')));

-- ---------------------------------------------------------------------
--  v_sales_* grant pin-down (checked while writing the H1 suite): verified
--  on prod 2026-07-15 that authenticated has NO select on these views —
--  only stray meaningless default-privilege leftovers (TRUNCATE/REFERENCES/
--  TRIGGER) from their public-schema birth. This revoke clears that noise
--  and pins the intended state: the views are not security_invoker, so any
--  future select grant would bypass the pos.reports RLS gate — the H1 suite
--  asserts the denial permanently. The platform reads reports via the
--  permission-checked pos.pos_day_report()/pos.range_report() RPCs only.
-- ---------------------------------------------------------------------
revoke all on pos.v_sales_daily, pos.v_item_sales, pos.v_category_sales, pos.v_sales_hourly
  from authenticated;

-- =====================================================================
-- schema/45_pos_seeds.sql
-- =====================================================================
-- =====================================================================
--  Lev Yam platform — POS seeds: module row, permission keys, role grants
--  Idempotent; safe to re-run in the Supabase SQL editor at any time.
--
--  Lives in its own file (2026-07-15, users-permissions-suite review find):
--  these seeds used to sit at the bottom of 42_pos_platform.sql, but that
--  file targets pre-cutover public.pos_* tables and ABORTS on any post-43
--  database long before reaching its seed section — leaving the pos seeds
--  with no runnable apply path. This file touches only core.* tables, so it
--  runs anywhere. It is the source of truth for the pos permission matrix
--  (docs/plans/pos-module.md §4, as amended by the viewer decision below):
--    owner+manager → all 8 · staff → chef-level · viewer → none
-- =====================================================================

-- insert-or-rename: 00_core.sql no longer seeds a placeholder pos module row
-- (2026-07-15 seed reconciliation), so this file owns the row on a fresh DB
-- (and the upsert renames the English-labelled placeholder on an old one)
insert into core.modules (key, label, icon, sort) values ('pos', 'קופה', '🧾', 20)
on conflict (key) do update set label = excluded.label;

-- all 8 keys seeded HERE (self-sufficient; 00_core.sql's Phase-0 placeholder
-- copies of view/reports had English labels — the updates rename them)
insert into core.permissions (key, module, action, label) values
  ('pos.view',        'pos', 'view',        'כניסה לקופה'),
  ('pos.order',       'pos', 'order',       'פתיחת שולחנות, הזמנות ותשלום'),
  ('pos.kitchen',     'pos', 'kitchen',     'מסך מטבח וסימון מנות מוכנות'),
  ('pos.analytics',   'pos', 'analytics',   'דוח יום תפעולי (ללא כספים)'),
  ('pos.costs_food',  'pos', 'costs_food',  'רישום הוצאות מזון וקבלות'),
  ('pos.costs_labor', 'pos', 'costs_labor', 'רישום הוצאות עבודה'),
  ('pos.reports',     'pos', 'reports',     'דוח יום מלא (כולל כספים)'),
  ('pos.manage',      'pos', 'manage',      'סגירת יום, ביטולים והגדרות')
on conflict (key) do nothing;
update core.permissions set label = 'כניסה לקופה'            where key = 'pos.view';
update core.permissions set label = 'דוח יום מלא (כולל כספים)' where key = 'pos.reports';

-- retire the Phase-0 placeholders (never used by any UI)
delete from core.role_permissions rp using core.permissions p
  where rp.permission_id = p.id and p.key in ('pos.create_bill','pos.refund');
delete from core.permissions where key in ('pos.create_bill','pos.refund');

-- re-grant pos.* from scratch (delete + insert keeps re-runs deterministic)
delete from core.role_permissions rp using core.permissions p
  where rp.permission_id = p.id and p.module = 'pos';

insert into core.role_permissions (role_id, permission_id)
select r.id, p.id from core.roles r join core.permissions p on p.module = 'pos'
where r.key in ('owner','manager')
on conflict do nothing;

insert into core.role_permissions (role_id, permission_id)
select r.id, p.id from core.roles r join core.permissions p
  on p.key in ('pos.view','pos.order','pos.kitchen','pos.analytics','pos.costs_food')
where r.key = 'staff'
on conflict do nothing;

-- viewer: NO grants — owner decision 2026-07-15 (users-permissions-suite kickoff):
-- viewer is an empty "no access until granted" placeholder, not read-only POS.
-- The original locked matrix gave it pos.view; prod had already dropped it and
-- the owner confirmed prod is the intended state. The delete-then-insert
-- reconcile above already leaves viewer with nothing; rls_matrix.sql asserts it.

-- =====================================================================
-- schema/46_pos_expenses_tracking.sql
-- =====================================================================
-- =====================================================================
-- 46_pos_expenses_tracking.sql — POS ops v2, PR B (#6 expenses upgrade)
--
-- Adds receipt + paid tracking to pos.pos_expenses and opens the itemized
-- expense list in the report to the full selected date range (#4/#6).
--
--   1) new columns: has_receipt (flag), paid_on (nullable date)
--   2) update path via SECURITY DEFINER RPCs (no blanket UPDATE policy):
--        set_expense_receipt — cost-permission for the expense's kind (or manage)
--        set_expense_paid    — pos.manage only
--   3) report_for_range() — expense objects gain has_receipt/paid_on and the
--      itemized list now spans the range (was single-day only)
--
-- Re-runnable; apply in the Supabase SQL editor after 43/45.
-- Paid-date is operational only — finance posting stays on business_date.
-- =====================================================================

-- ---------------------------------------------------------------------
--  1) Columns
-- ---------------------------------------------------------------------
alter table pos.pos_expenses add column if not exists has_receipt boolean not null default false;
alter table pos.pos_expenses add column if not exists paid_on     date;  -- null = unpaid

-- ---------------------------------------------------------------------
--  2) Update RPCs — the only write path to these columns. SECURITY
--     DEFINER (runs as owner, bypasses RLS) but each self-checks the
--     caller's permission, same idiom as pos_close_table / close_day.
--     No UPDATE policy/grant exists on pos_expenses, so direct updates
--     stay blocked for every role.
-- ---------------------------------------------------------------------

-- Receipt flag: whoever may log that kind of cost may tick its receipt
-- (food → pos.costs_food, labor → pos.costs_labor); managers may tick either.
create or replace function pos.set_expense_receipt(p_id bigint, p_has_receipt boolean)
returns void language plpgsql security definer set search_path = pos, core as $$
declare v_kind text;
begin
  select kind into v_kind from pos.pos_expenses where id = p_id;
  if v_kind is null then raise exception 'הוצאה לא נמצאה'; end if;
  if not (core.has_permission('pos.costs_' || v_kind) or core.has_permission('pos.manage')) then
    raise exception 'אין הרשאה';
  end if;
  update pos.pos_expenses set has_receipt = p_has_receipt where id = p_id;
end; $$;

-- Mark paid: managers only. p_paid_on = null clears it (back to unpaid).
create or replace function pos.set_expense_paid(p_id bigint, p_paid_on date)
returns void language plpgsql security definer set search_path = pos, core as $$
begin
  perform pos.require('pos.manage');
  update pos.pos_expenses set paid_on = p_paid_on where id = p_id;
end; $$;

-- Edit an expense's name + amount. Amount is financially sensitive (feeds the
-- day's food/labor sum → finance), so this is managers only, like delete.
create or replace function pos.set_expense(p_id bigint, p_note text, p_amount numeric)
returns void language plpgsql security definer set search_path = pos, core as $$
begin
  perform pos.require('pos.manage');
  if p_amount is null or p_amount <= 0 then
    raise exception 'סכום לא תקין';
  end if;
  update pos.pos_expenses set note = nullif(btrim(p_note), ''), amount = p_amount where id = p_id;
end; $$;

-- Postgres grants EXECUTE to PUBLIC on new functions by default. anon has no
-- USAGE on `pos` today, so these aren't reachable — but Phase 4 (public QR menu
-- sourced from POS items) is a plausible reason to expose this schema later, and
-- these are writers. Revoke explicitly first, then grant only to authenticated
-- (same posture as 40_events.sql; a PUBLIC-execute hole was closed once already).
revoke all on function pos.set_expense_receipt(bigint, boolean) from public, anon;
revoke all on function pos.set_expense_paid(bigint, date)       from public, anon;
revoke all on function pos.set_expense(bigint, text, numeric)   from public, anon;

grant execute on function pos.set_expense_receipt(bigint, boolean) to authenticated;
grant execute on function pos.set_expense_paid(bigint, date)       to authenticated;
grant execute on function pos.set_expense(bigint, text, numeric)   to authenticated;

-- ---------------------------------------------------------------------
--  3) report_for_range() — supersedes the 43 version. Two changes:
--     * expense objects carry has_receipt + paid_on
--     * the itemized expense list spans the range (dropped the
--       single-day-only guard); permission gate unchanged.
--     pos_day_report()/range_report() delegate here, so both inherit it.
-- ---------------------------------------------------------------------
create or replace function pos.report_for_range(p_from date, p_to date)
returns jsonb language plpgsql security definer set search_path = pos, core as $$
declare
  rep       jsonb;
  v_reports boolean;
  v_food    boolean;
begin
  perform pos.require('pos.analytics');
  v_reports := core.has_permission('pos.reports');
  v_food    := core.has_permission('pos.costs_food');

  select jsonb_build_object(
    'date', case when p_from = p_to then p_from else null end,
    'from', p_from, 'to', p_to,
    'summary', (select case when v_reports then jsonb_build_object(
        'bills',     count(*),
        'covers',    coalesce(sum(headcount), 0),
        'revenue',   coalesce(sum(grand_total), 0),
        'cash',      coalesce(sum(cash_paid), 0),
        'card',      coalesce(sum(card_paid), 0),
        'tips',      coalesce(sum(tip), 0),
        'discounts', coalesce(sum(discount), 0),
        'avg_bill',  coalesce(round(avg(grand_total), 0), 0),
        'avg_minutes', coalesce(round(avg(duration_minutes), 0), 0))
      else jsonb_build_object(
        'bills', count(*), 'covers', coalesce(sum(headcount), 0),
        'avg_minutes', coalesce(round(avg(duration_minutes), 0), 0)) end
      from pos.pos_bills
      where status = 'paid' and (paid_at at time zone 'Asia/Jerusalem')::date between p_from and p_to),
    'food',  case when v_food    then (select coalesce(sum(amount), 0) from pos.pos_expenses
                where business_date between p_from and p_to and kind = 'food') end,
    'labor', case when v_reports then (select coalesce(sum(amount), 0) from pos.pos_expenses
                where business_date between p_from and p_to and kind = 'labor') end,
    'items', coalesce((select jsonb_agg(jsonb_build_object(
               'name', item_name, 'category', category, 'units', units, 'value', menu_value))
             from (select item_name, category, sum(qty) as units, sum(line_total) as menu_value
                   from pos.pos_bill_items
                   where (paid_at at time zone 'Asia/Jerusalem')::date between p_from and p_to
                   group by item_name, category order by sum(qty) desc) itm), '[]'::jsonb),
    -- Itemized expenses across the whole range (was single-day only). Same
    -- permission gate: reports sees all, food-only sees non-labor.
    'expenses', case when not (v_reports or v_food) then '[]'::jsonb
      else coalesce((select jsonb_agg(jsonb_build_object(
               'id', id, 'kind', kind, 'amount', amount, 'note', note,
               'by', created_by, 'at', created_at, 'business_date', business_date,
               'has_receipt', has_receipt, 'paid_on', paid_on)
               order by business_date, created_at)
             from pos.pos_expenses
             where business_date between p_from and p_to and (v_reports or kind <> 'labor')), '[]'::jsonb) end
  ) into rep;

  if not v_food    then rep = rep - 'food';  end if;
  if not v_reports then rep = rep - 'labor'; end if;
  return rep;
end; $$;

-- =====================================================================
-- schema/47_pos_payments.sql
-- =====================================================================
-- =====================================================================
--  47_pos_payments.sql — POS split / partial payments + attributed
--  discounts + checkout item voids.  (PR C of POS operations v2)
--
--    1) pos.pos_payments      — money taken against a bill, over time
--    2) pos.pos_item_voids    — audit trail for items removed at checkout
--    3) pos_bills.discount_kind / discount_reason — every discount is attributed
--    4) RPCs: add / edit / void a payment, void an item, read open payments
--    5) pos_close_table  — derives cash/card FROM payments (no longer trusts
--       the client), allocates the tip across payments, and refuses to close
--       a discounted bill that has no attribution
--    6) pos.close_day    — cash/card legs now come from payments taken THAT
--       DAY (so the drawer reconciles daily), net of the tip portion
--
--  Re-runnable; apply in the Supabase SQL editor after 43/45/46.
--  Plan: docs/plans/pos-split-payments.md
-- =====================================================================

-- ---------------------------------------------------------------------
--  1) Tables
-- ---------------------------------------------------------------------
-- bill_id is pos_tables.id while the bill is open and the same id on
-- pos_bills once closed, so payments survive the close and a re-open.
-- No FK: the bill row does not exist yet while the table is open.
create table if not exists pos.pos_payments (
  id       bigint generated always as identity primary key,
  bill_id  text    not null,
  method   text    not null check (method in ('cash', 'card')),
  amount   numeric not null check (amount > 0),
  tip_part numeric not null default 0 check (tip_part >= 0),  -- portion that is tip, not revenue
  note     text,
  taken_by text,                                              -- stamped from the JWT
  taken_at timestamptz not null default now(),
  constraint pos_payments_tip_le_amount check (tip_part <= amount)
);
create index if not exists pos_payments_bill_idx  on pos.pos_payments (bill_id);
create index if not exists pos_payments_taken_idx on pos.pos_payments (taken_at);

create table if not exists pos.pos_item_voids (
  id         bigint generated always as identity primary key,
  bill_id    text    not null,
  item_name  text    not null,
  qty        numeric not null,
  unit_price numeric not null default 0,
  was_fired  boolean not null default false,  -- kitchen had already been sent it
  reason     text,
  voided_by  text,
  voided_at  timestamptz not null default now()
);
create index if not exists pos_item_voids_bill_idx on pos.pos_item_voids (bill_id);

-- Locked down: RLS on, NO policies and NO grants. Every read and write goes
-- through the security-definer RPCs below, which check permissions themselves.
alter table pos.pos_payments   enable row level security;
alter table pos.pos_item_voids enable row level security;
revoke all on pos.pos_payments, pos.pos_item_voids from anon, authenticated;

-- ---------------------------------------------------------------------
--  2) Discount attribution on the bill
-- ---------------------------------------------------------------------
alter table pos.pos_bills add column if not exists discount_kind   text;
alter table pos.pos_bills add column if not exists discount_reason text;

do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'pos_bills_discount_kind_chk') then
    alter table pos.pos_bills add constraint pos_bills_discount_kind_chk
      check (discount_kind is null
             or discount_kind in ('family_friends', 'staff', 'service', 'other'));
  end if;
end $$;

-- ---------------------------------------------------------------------
--  3) Payment RPCs
-- ---------------------------------------------------------------------
-- A bill is "open" while its row still exists in pos_tables. Payments may only
-- be edited/voided while open — changing a closed bill's money requires an
-- explicit re-open, so booked money never changes silently.
create or replace function pos.bill_is_open(p_bill_id text)
returns boolean language sql stable set search_path = pos as $$
  select exists (select 1 from pos.pos_tables where id = p_bill_id);
$$;

-- Taking money is floor work: whoever may run a table may record a payment.
create or replace function pos.add_payment(p_bill_id text, p_method text, p_amount numeric, p_note text default null)
returns bigint language plpgsql security definer set search_path = pos, core, public as $$
declare v_id bigint;
begin
  perform pos.require('pos.order');
  -- payments may only be added to an OPEN table; a standalone add against a
  -- closed bill would still be counted by post_day (which sums by taken_at,
  -- not bill status) — an off-books drawer entry. Closing records its own
  -- payment inside pos_close_table while the table row still exists.
  if not pos.bill_is_open(p_bill_id) then
    raise exception 'החשבון סגור — לא ניתן להוסיף תשלום';
  end if;
  if p_amount is null or p_amount <= 0    then raise exception 'סכום לא תקין'; end if;
  if p_method not in ('cash', 'card')     then raise exception 'אמצעי תשלום לא תקין'; end if;
  insert into pos.pos_payments (bill_id, method, amount, note, taken_by)
  values (p_bill_id, p_method, p_amount, nullif(btrim(p_note), ''),
          coalesce(auth.jwt()->>'email', 'לא ידוע'))
  returning id into v_id;
  return v_id;
end; $$;

create or replace function pos.edit_payment(p_id bigint, p_method text, p_amount numeric, p_note text default null)
returns void language plpgsql security definer set search_path = pos, core, public as $$
declare v_bill text;
begin
  perform pos.require('pos.manage');
  select bill_id into v_bill from pos.pos_payments where id = p_id;
  if v_bill is null then raise exception 'תשלום לא נמצא'; end if;
  if not pos.bill_is_open(v_bill) then
    raise exception 'החשבון סגור — יש לפתוח אותו מחדש כדי לשנות תשלומים';
  end if;
  if p_amount is null or p_amount <= 0 then raise exception 'סכום לא תקין'; end if;
  if p_method not in ('cash', 'card')  then raise exception 'אמצעי תשלום לא תקין'; end if;
  update pos.pos_payments
     set method = p_method, amount = p_amount, note = nullif(btrim(p_note), '')
   where id = p_id;
end; $$;

create or replace function pos.void_payment(p_id bigint)
returns void language plpgsql security definer set search_path = pos, core, public as $$
declare v_bill text;
begin
  perform pos.require('pos.manage');
  select bill_id into v_bill from pos.pos_payments where id = p_id;
  if v_bill is null then raise exception 'תשלום לא נמצא'; end if;
  if not pos.bill_is_open(v_bill) then
    raise exception 'החשבון סגור — יש לפתוח אותו מחדש כדי לשנות תשלומים';
  end if;
  delete from pos.pos_payments where id = p_id;
end; $$;

-- Removing an item the kitchen already cooked destroys an incurred cost, so it
-- needs a manager; removing something never sent is ordinary floor correction.
create or replace function pos.void_item(
  p_bill_id text, p_name text, p_qty numeric,
  p_unit_price numeric, p_was_fired boolean, p_reason text default null)
returns void language plpgsql security definer set search_path = pos, core, public as $$
begin
  if coalesce(p_was_fired, false) then
    perform pos.require('pos.manage');
  else
    perform pos.require('pos.order');
  end if;
  insert into pos.pos_item_voids (bill_id, item_name, qty, unit_price, was_fired, reason, voided_by)
  values (p_bill_id, p_name, coalesce(p_qty, 0), coalesce(p_unit_price, 0),
          coalesce(p_was_fired, false), nullif(btrim(p_reason), ''),
          coalesce(auth.jwt()->>'email', 'לא ידוע'));
end; $$;

-- Payments for every currently-open table, keyed by bill_id — one round trip
-- for the floor grid and the table view's balance-due.
create or replace function pos.open_payments()
returns jsonb language plpgsql security definer set search_path = pos, core as $$
begin
  perform pos.require('pos.order');
  return coalesce((
    select jsonb_object_agg(bill_id, arr) from (
      select p.bill_id, jsonb_agg(jsonb_build_object(
               'id', p.id, 'method', p.method, 'amount', p.amount,
               'note', p.note, 'by', p.taken_by, 'at', p.taken_at)
             order by p.taken_at, p.id) as arr
      from pos.pos_payments p
      join pos.pos_tables t on t.id = p.bill_id
      group by p.bill_id) x), '{}'::jsonb);
end; $$;

-- ---------------------------------------------------------------------
--  4) pos_close_table — supersedes the 43 version.
--     * p_payments records the closing payment(s) atomically — an array of
--       {method, amount, note}, so a split cash+card close is one tx with
--       any partial payments already taken while the table was open
--     * cash/card are DERIVED from pos_payments (client values ignored)
--     * the bill's tip is allocated across payments, newest first, so
--       close_day can post revenue net of tips
--     * a discount must carry an attribution
--     Everything else (price validation, OH charge, extras cross-check,
--     internal consistency) is unchanged from 43.
-- ---------------------------------------------------------------------
-- the 2-arg signature must go, or a 2-arg call becomes ambiguous against the
-- new 3-arg default-bearing one; drop the 3-arg too so re-running this file can
-- rename the third parameter (p_payment → p_payments) via create-or-replace
drop function if exists pos.pos_close_table(jsonb, jsonb);
drop function if exists pos.pos_close_table(jsonb, jsonb, jsonb);

create or replace function pos.pos_close_table(p_bill jsonb, p_items jsonb, p_payments jsonb default '[]'::jsonb)
returns void language plpgsql security definer set search_path = pos, public as $$
declare
  v_id       text    := p_bill->>'id';
  v_oh       numeric := coalesce((p_bill->>'oh_charge')::numeric, 0);
  v_extras   numeric := coalesce((p_bill->>'extras_total')::numeric, 0);
  v_discount numeric := coalesce((p_bill->>'discount')::numeric, 0);
  v_grand    numeric := coalesce((p_bill->>'grand_total')::numeric, 0);
  v_tip      numeric := coalesce((p_bill->>'tip')::numeric, 0);
  v_kind     text    := nullif(btrim(p_bill->>'discount_kind'), '');
  v_reason   text    := nullif(btrim(p_bill->>'discount_reason'), '');
  v_adults   int     := coalesce((p_bill->>'guests_adults')::int, 0);
  v_children int     := coalesce((p_bill->>'guests_children')::int, 0);
  v_cash     numeric;
  v_card     numeric;
  v_pcount   int;
  v_left     numeric;
  v_computed_extras numeric;
  r          record;
begin
  perform pos.require('pos.order');
  -- this close writes several payment rows + tip_part updates; suppress the
  -- per-row auto re-post (48) so they don't each fire — we re-post once at the
  -- end instead. No-op until 48 is applied.
  perform set_config('levyam.suppress_repost', 'on', true);

  -- every discount is attributed — enforced here, not just in the UI, because
  -- "nothing from the side" is only true if the database refuses the alternative
  if v_discount > 0 then
    if v_kind is null then
      raise exception 'יש לציין את סיבת ההנחה';
    end if;
    if v_kind = 'other' and v_reason is null then
      raise exception 'יש לפרט את סיבת ההנחה';
    end if;
  end if;

  -- server-side price validation: any non-custom line must match the menu
  -- price mirror; custom items are the deliberate no-price-check escape hatch
  if exists (
    select 1 from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) it
    cross join lateral (select pos.menu_price(it->>'item_name') as price) m
    where not coalesce((it->>'is_custom')::boolean, false)
      and m.price is not null
      and m.price <> coalesce((it->>'unit_price')::numeric, 0)
  ) then
    raise exception 'מחיר פריט אינו תואם לתפריט';
  end if;

  if coalesce(p_bill->>'pricing_mode', 'open_house') = 'open_house'
     and v_oh <> pos.oh_charge(v_adults, v_children) then
    raise exception 'סכום בית פתוח (%) אינו תואם למספר הסועדים', v_oh;
  end if;

  select coalesce(sum(coalesce((it->>'qty')::int, 0) * coalesce((it->>'unit_price')::numeric, 0)), 0)
    into v_computed_extras
  from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) it
  where coalesce(p_bill->>'pricing_mode', 'open_house') <> 'open_house'
     or not coalesce((it->>'is_open_house')::boolean, false);

  if v_extras <> v_computed_extras then
    raise exception 'סכום התוספות (%) אינו תואם לפריטים שהוזמנו (%)', v_extras, v_computed_extras;
  end if;

  if v_grand <> v_oh + v_extras - v_discount then
    raise exception 'חשבון לא עקבי: סה״כ (%) שונה מ-בית פתוח (%) + תוספות (%) − הנחה (%)', v_grand, v_oh, v_extras, v_discount;
  end if;

  -- record the closing payment(s) before deriving — one row per array entry
  insert into pos.pos_payments (bill_id, method, amount, note, taken_by)
  select v_id,
         coalesce(pmt->>'method', 'cash'),
         (pmt->>'amount')::numeric,
         nullif(btrim(pmt->>'note'), ''),
         coalesce(auth.jwt()->>'email', 'לא ידוע')
  from jsonb_array_elements(coalesce(p_payments, '[]'::jsonb)) pmt
  where coalesce((pmt->>'amount')::numeric, 0) > 0
    and coalesce(pmt->>'method', 'cash') in ('cash', 'card');

  -- allocate the bill's tip across its payments, newest first, so that
  -- (amount - tip_part) is exactly the revenue collected by each payment
  update pos.pos_payments set tip_part = 0 where bill_id = v_id;
  v_left := v_tip;
  for r in select id, amount from pos.pos_payments
            where bill_id = v_id order by taken_at desc, id desc loop
    exit when v_left <= 0;
    update pos.pos_payments set tip_part = least(v_left, r.amount) where id = r.id;
    v_left := v_left - least(v_left, r.amount);
  end loop;

  -- cash/card come from the recorded payments — the client no longer gets to
  -- assert what was collected. BACKWARD COMPAT: a legacy client (pre-split-
  -- payments) records no payments and instead sends cash_paid/card_paid in the
  -- payload; when there are zero recorded payments, trust those so the deployed
  -- POS keeps closing tables until the new client ships.
  select coalesce(sum(amount) filter (where method = 'cash'), 0),
         coalesce(sum(amount) filter (where method = 'card'), 0),
         count(*)
    into v_cash, v_card, v_pcount
  from pos.pos_payments where bill_id = v_id;

  if v_pcount = 0 then
    v_cash := coalesce((p_bill->>'cash_paid')::numeric, 0);
    v_card := coalesce((p_bill->>'card_paid')::numeric, 0);
  end if;

  if v_cash + v_card <> v_grand + v_tip then
    raise exception 'חשבון לא עקבי: תשלומים שנרשמו (%) שונים מסה״כ + טיפ (%)', v_cash + v_card, v_grand + v_tip;
  end if;

  insert into pos.pos_bills (
    id, table_num, name, status, closed_by, guests_adults, guests_children,
    pricing_mode, opened_at, paid_at, items_count,
    oh_charge, extras_total, menu_value, discount, discount_kind, discount_reason,
    grand_total, tip, cash_paid, card_paid, items
  ) values (
    v_id,
    (p_bill->>'table_num')::int, p_bill->>'name',
    coalesce(p_bill->>'status','paid'), p_bill->>'closed_by',
    v_adults, v_children,
    coalesce(p_bill->>'pricing_mode','open_house'),
    (p_bill->>'opened_at')::timestamptz,
    coalesce((p_bill->>'paid_at')::timestamptz, now()),
    coalesce((p_bill->>'items_count')::int,0),
    v_oh, v_extras,
    coalesce((p_bill->>'menu_value')::numeric,0),
    v_discount, v_kind, v_reason,
    v_grand, v_tip, v_cash, v_card,
    coalesce(p_bill->'items','[]'::jsonb)
  )
  on conflict (id) do update set
    status=excluded.status, paid_at=excluded.paid_at,
    cash_paid=excluded.cash_paid, card_paid=excluded.card_paid,
    discount=excluded.discount, discount_kind=excluded.discount_kind,
    discount_reason=excluded.discount_reason, tip=excluded.tip,
    grand_total=excluded.grand_total, items=excluded.items;

  delete from pos.pos_bill_items where bill_id = v_id;
  insert into pos.pos_bill_items
    (bill_id, table_num, paid_at, item_name, category, is_open_house, is_custom, unit_price, qty)
  select v_id, (p_bill->>'table_num')::int,
         coalesce((p_bill->>'paid_at')::timestamptz, now()),
         it->>'item_name', it->>'category',
         coalesce((it->>'is_open_house')::boolean,false),
         coalesce((it->>'is_custom')::boolean,false),
         coalesce((it->>'unit_price')::numeric,0),
         coalesce((it->>'qty')::int,0)
  from jsonb_array_elements(coalesce(p_items,'[]'::jsonb)) as it;

  delete from pos.pos_tables where id = v_id;

  -- Re-post every already-booked day this bill touches. Usually that's just
  -- today (a no-op — today isn't booked yet). But a reopened past bill can carry
  -- payments on a past, booked day, and the tip_part reallocation above
  -- (suppressed, so it didn't fire the row trigger) changed their revenue. The
  -- bill's own paid_at day is included too: a legacy/fallback close records NO
  -- payment rows (post_day reads its revenue straight off the bill, 47), and the
  -- pos_bills insert was suppressed with everything else — so without paid_at
  -- here a fallback close onto a booked day would never re-post. repost_if_posted
  -- is defined in 48; the reference resolves at call time. Then lift the suppress.
  for r in
    select distinct d from (
      select (taken_at at time zone 'Asia/Jerusalem')::date as d
      from pos.pos_payments where bill_id = v_id
      union
      select (coalesce((p_bill->>'paid_at')::timestamptz, now()) at time zone 'Asia/Jerusalem')::date
    ) days loop
    perform pos.repost_if_posted(r.d);
  end loop;
  perform set_config('levyam.suppress_repost', '', true);
end; $$;

-- ---------------------------------------------------------------------
--  5) close_day — cash/card now derived from payments taken THAT DAY
--     (net of the tip portion) instead of from bills closed that day, so
--     a deposit taken Monday counts on Monday and the drawer reconciles.
--     Split in two: pos.post_day() holds the posting logic with no
--     permission check (PR E's automatic re-post calls it), and
--     pos.close_day() is the thin permission-checked manual entry point.
-- ---------------------------------------------------------------------
-- pos.post_day() is authored in 55_finance_reconciliation.sql and ONLY there.
-- It used to live here, carrying its own copy of the four leg definitions and
-- the two-source legacy revenue read. 55 lifted that computation into
-- pos.day_expected_legs() so the source_ref grammar and the leg list have one
-- author, and PR C then added the pinned-day refusal to post_day itself. A copy
-- left here would be restored by any re-run of this file — and that copy would
-- happily overwrite an owner correction on a pinned day, which is exactly the
-- failure the pin exists to prevent.

create or replace function pos.close_day(p_date date)
returns jsonb language plpgsql security definer set search_path = pos, core as $$
begin
  perform pos.require('pos.manage');
  return pos.post_day(p_date);
end; $$;

-- ---------------------------------------------------------------------
--  5b) report_for_range — supersedes the 46 version, adding a discount
--      breakdown by attribution (family & friends visible as its own
--      number). Reports-permission only; stripped for ops callers. Kept
--      here (not 46) because it references discount_kind, added above.
-- ---------------------------------------------------------------------
create or replace function pos.report_for_range(p_from date, p_to date)
returns jsonb language plpgsql security definer set search_path = pos, core as $$
declare
  rep       jsonb;
  v_reports boolean;
  v_food    boolean;
begin
  perform pos.require('pos.analytics');
  v_reports := core.has_permission('pos.reports');
  v_food    := core.has_permission('pos.costs_food');

  select jsonb_build_object(
    'date', case when p_from = p_to then p_from else null end,
    'from', p_from, 'to', p_to,
    'summary', (select case when v_reports then jsonb_build_object(
        'bills',     count(*),
        'covers',    coalesce(sum(headcount), 0),
        'revenue',   coalesce(sum(grand_total), 0),
        'cash',      coalesce(sum(cash_paid), 0),
        'card',      coalesce(sum(card_paid), 0),
        'tips',      coalesce(sum(tip), 0),
        'discounts', coalesce(sum(discount), 0),
        'avg_bill',  coalesce(round(avg(grand_total), 0), 0),
        'avg_minutes', coalesce(round(avg(duration_minutes), 0), 0))
      else jsonb_build_object(
        'bills', count(*), 'covers', coalesce(sum(headcount), 0),
        'avg_minutes', coalesce(round(avg(duration_minutes), 0), 0)) end
      from pos.pos_bills
      where status = 'paid' and (paid_at at time zone 'Asia/Jerusalem')::date between p_from and p_to),
    'food',  case when v_food    then (select coalesce(sum(amount), 0) from pos.pos_expenses
                where business_date between p_from and p_to and kind = 'food') end,
    'labor', case when v_reports then (select coalesce(sum(amount), 0) from pos.pos_expenses
                where business_date between p_from and p_to and kind = 'labor') end,
    -- discounts broken out by attribution — governance visibility
    'discounts_by_kind', case when v_reports then (
        select coalesce(jsonb_object_agg(k, s), '{}'::jsonb) from (
          select coalesce(discount_kind, 'unattributed') as k, sum(discount) as s
          from pos.pos_bills
          where status = 'paid' and coalesce(discount, 0) > 0
            and (paid_at at time zone 'Asia/Jerusalem')::date between p_from and p_to
          group by 1) d) end,
    'items', coalesce((select jsonb_agg(jsonb_build_object(
               'name', item_name, 'category', category, 'units', units, 'value', menu_value))
             from (select item_name, category, sum(qty) as units, sum(line_total) as menu_value
                   from pos.pos_bill_items
                   where (paid_at at time zone 'Asia/Jerusalem')::date between p_from and p_to
                   group by item_name, category order by sum(qty) desc) itm), '[]'::jsonb),
    'expenses', case when not (v_reports or v_food) then '[]'::jsonb
      else coalesce((select jsonb_agg(jsonb_build_object(
               'id', id, 'kind', kind, 'amount', amount, 'note', note,
               'by', created_by, 'at', created_at, 'business_date', business_date,
               'has_receipt', has_receipt, 'paid_on', paid_on)
               order by business_date, created_at)
             from pos.pos_expenses
             where business_date between p_from and p_to and (v_reports or kind <> 'labor')), '[]'::jsonb) end
  ) into rep;

  if not v_food    then rep = rep - 'food';  end if;
  if not v_reports then rep = rep - 'labor' - 'discounts_by_kind'; end if;
  return rep;
end; $$;

-- ---------------------------------------------------------------------
--  6) Grants — functions are EXECUTE-to-PUBLIC by default; revoke first,
--     then grant only to authenticated (see PR B: this bit us once).
--     post_day's revoke moved to 55 alongside its definition — revoking a
--     function this file no longer creates would fail on a fresh install.
-- ---------------------------------------------------------------------
revoke all on function pos.bill_is_open(text)                                   from public, anon;
revoke all on function pos.add_payment(text, text, numeric, text)               from public, anon;
revoke all on function pos.edit_payment(bigint, text, numeric, text)            from public, anon;
revoke all on function pos.void_payment(bigint)                                 from public, anon;
revoke all on function pos.void_item(text, text, numeric, numeric, boolean, text) from public, anon;
revoke all on function pos.open_payments()                                      from public, anon;
revoke all on function pos.pos_close_table(jsonb, jsonb, jsonb)                 from public, anon;
revoke all on function pos.close_day(date)                                      from public, anon;

grant execute on function pos.add_payment(text, text, numeric, text)               to authenticated;
grant execute on function pos.edit_payment(bigint, text, numeric, text)            to authenticated;
grant execute on function pos.void_payment(bigint)                                 to authenticated;
grant execute on function pos.void_item(text, text, numeric, numeric, boolean, text) to authenticated;
grant execute on function pos.open_payments()                                      to authenticated;
grant execute on function pos.pos_close_table(jsonb, jsonb, jsonb)                 to authenticated;
grant execute on function pos.close_day(date)                                      to authenticated;

-- =====================================================================
-- schema/48_pos_day_lifecycle.sql
-- =====================================================================
-- =====================================================================
--  48_pos_day_lifecycle.sql — write-to-books + automatic re-post.
--  (PR E of POS operations v2)
--
--  The first write to the books stays manual (pos.close_day, a manager
--  action). After that, any change to a booked day's money re-runs the
--  posting automatically and writes the correcting delta, so the books
--  never drift. Builds on pos.post_day (PR C — the permission-free
--  posting core).
--
--  Re-runnable; apply in the Supabase SQL editor after 47.
--  Plan: docs/plans/pos-day-lifecycle.md
--
--  AMENDED by PR C of the finance books-integrity initiative
--  (docs/plans/finance-books-integrity.md): a day can now be PINNED, which
--  stops the automatic re-post from overwriting an owner correction. The pin
--  table lives here rather than in 56_finance_override.sql for two reasons —
--  it belongs next to the re-post logic that honours it, and 55's
--  reconciliation reads it, so a file numbered after 55 could not create it
--  without breaking a fresh install.
-- =====================================================================

-- ---------------------------------------------------------------------
--  1) Has this day already been written to the books?
-- ---------------------------------------------------------------------
-- The one place that encodes the finance source_ref grammar authored by
-- pos.post_day (47): 'pos:<date>:<leg>[:r<n>]'. Both readers below LIKE against
-- this prefix, so the format lives in a single spot.
create or replace function pos.day_ref_prefix(p_date date)
returns text language sql immutable as $$ select 'pos:' || p_date || ':'; $$;

create or replace function pos.day_is_posted(p_date date)
returns boolean language sql stable security definer set search_path = pos, finance as $$
  select exists (
    select 1 from finance.entries
    where source_module = 'pos' and source_ref like pos.day_ref_prefix(p_date) || '%');
$$;

-- ---------------------------------------------------------------------
--  1b) PINS — "stop recomputing this day" (PR C of finance books-integrity).
--
--  An owner correction deliberately parts the books from what POS would
--  recompute. Without a pin, the next edit to any of the day's bills,
--  payments or expenses fires the trigger below and the correcting delta is
--  written straight back out — so "the owner can override anything" would be
--  a feature that quietly does not work. A pin freezes the day: the automatic
--  re-post skips it, and pos.post_day() refuses it outright.
--
--  A pin is deliberately VISIBLE, never silent: finance.reconciliation()
--  (55) lists every pinned day so one frozen months ago cannot decay into
--  invisible drift.
-- ---------------------------------------------------------------------
create table if not exists pos.day_pins (
  business_date date primary key,
  reason        text not null default '',
  pinned_by     uuid default auth.uid() references auth.users(id),
  pinned_at     timestamptz not null default now()
);

-- Internal, same posture as day_is_posted: called by the trigger path (running
-- as whichever staff member edited an expense, who holds no finance permission)
-- and by the definer-rights reconciliation report. Revoked from every client.
create or replace function pos.day_is_pinned(p_date date)
returns boolean language sql stable security definer set search_path = pos as $$
  select exists (select 1 from pos.day_pins where business_date = p_date);
$$;

-- Re-post a day, but only if it has already been booked (the first post is a
-- deliberate manual act). post_day writes only the delta, so this is a no-op
-- when nothing changed.
--
-- A pinned day is skipped SILENTLY — that is precisely what the pin asks for,
-- and this runs inside a trigger on someone else's expense edit: raising here
-- would abort an unrelated write by a staff member who cannot even see the
-- books. The loud refusal belongs on the manual path, and lives in
-- pos.post_day() (55) so every caller gets it by default.
create or replace function pos.repost_if_posted(p_date date)
returns void language plpgsql security definer set search_path = pos, finance, core as $$
begin
  if p_date is not null and pos.day_is_posted(p_date) and not pos.day_is_pinned(p_date) then
    perform pos.post_day(p_date);
  end if;
end; $$;

-- ---------------------------------------------------------------------
--  2) Auto re-post trigger — fires on every table post_day reads:
--     payments (revenue, new bills), expenses (food/labor), AND pos_bills
--     (revenue for LEGACY / fallback-close bills that have no payment rows —
--     see the two-source revenue read in pos.post_day, 47). Keyed by the
--     table's own date column (business_date / taken_at / paid_at).
--     Suppressed inside pos_close_table (which does its own single re-post
--     at the end, covering the bill's paid_at day too) so a multi-row close
--     doesn't fan out.
-- ---------------------------------------------------------------------
create or replace function pos.autorepost()
returns trigger language plpgsql security definer set search_path = pos, finance, core as $$
declare d_old date; d_new date;
begin
  if coalesce(current_setting('levyam.suppress_repost', true), '') = 'on' then
    return null;
  end if;

  if TG_TABLE_NAME = 'pos_expenses' then
    if TG_OP <> 'INSERT' then d_old := OLD.business_date; end if;
    if TG_OP <> 'DELETE' then d_new := NEW.business_date; end if;
  elsif TG_TABLE_NAME = 'pos_bills' then
    if TG_OP <> 'INSERT' then d_old := (OLD.paid_at at time zone 'Asia/Jerusalem')::date; end if;
    if TG_OP <> 'DELETE' then d_new := (NEW.paid_at at time zone 'Asia/Jerusalem')::date; end if;
  else -- pos_payments
    if TG_OP <> 'INSERT' then d_old := (OLD.taken_at at time zone 'Asia/Jerusalem')::date; end if;
    if TG_OP <> 'DELETE' then d_new := (NEW.taken_at at time zone 'Asia/Jerusalem')::date; end if;
  end if;

  perform pos.repost_if_posted(d_new);
  if d_old is distinct from d_new then perform pos.repost_if_posted(d_old); end if;
  return null;
end; $$;

drop trigger if exists pos_payments_autorepost on pos.pos_payments;
create trigger pos_payments_autorepost after insert or update or delete on pos.pos_payments
for each row execute function pos.autorepost();

drop trigger if exists pos_expenses_autorepost on pos.pos_expenses;
create trigger pos_expenses_autorepost after insert or update or delete on pos.pos_expenses
for each row execute function pos.autorepost();

-- pos_bills: a payment-less bill's money lives on the bill, so a close (insert),
-- reopen (delete), or money-changing edit must re-post its paid_at day. INSERT/
-- DELETE always fire; UPDATE fires only when a revenue-relevant column moves —
-- so the bulk archived_at "clear day" sweep (which post_day ignores) doesn't
-- trigger a storm of no-op re-posts.
drop trigger if exists pos_bills_autorepost_id on pos.pos_bills;
create trigger pos_bills_autorepost_id after insert or delete on pos.pos_bills
for each row execute function pos.autorepost();

drop trigger if exists pos_bills_autorepost_upd on pos.pos_bills;
create trigger pos_bills_autorepost_upd after update on pos.pos_bills
for each row when (
  old.status      is distinct from new.status      or
  old.grand_total is distinct from new.grand_total or
  old.cash_paid   is distinct from new.cash_paid    or
  old.card_paid   is distinct from new.card_paid    or
  old.paid_at     is distinct from new.paid_at
) execute function pos.autorepost();

-- ---------------------------------------------------------------------
--  3) Day posting status for the report badge.
-- ---------------------------------------------------------------------
create or replace function pos.day_status(p_date date)
returns jsonb language plpgsql security definer set search_path = pos, finance, core as $$
declare v_pin pos.day_pins%rowtype;
begin
  perform pos.require('pos.reports');
  select * into v_pin from pos.day_pins where business_date = p_date;
  return jsonb_build_object(
    'posted', pos.day_is_posted(p_date),
    -- corrections carry a ':r<n>' suffix on the source_ref (post_day)
    'corrected', exists (
      select 1 from finance.entries
      where source_module = 'pos' and source_ref like pos.day_ref_prefix(p_date) || '%:r%'),
    -- pinned: the books hold an owner correction and POS must stop recomputing
    'pinned', v_pin.business_date is not null,
    'pin_reason', v_pin.reason);
end; $$;

-- ---------------------------------------------------------------------
--  4) Grants — day_status is client-callable (reports holders); the rest
--     are internal (triggers run as the definer owner). Revoke the
--     PUBLIC-execute default first (see PR B).
-- ---------------------------------------------------------------------
revoke all on function pos.day_ref_prefix(date)    from public, anon, authenticated;
revoke all on function pos.day_is_posted(date)     from public, anon, authenticated;
revoke all on function pos.day_is_pinned(date)     from public, anon, authenticated;
revoke all on function pos.repost_if_posted(date)  from public, anon, authenticated;
revoke all on function pos.autorepost()            from public, anon, authenticated;
revoke all on function pos.day_status(date)        from public, anon;
grant  execute on function pos.day_status(date)    to authenticated;

-- ---------------------------------------------------------------------
--  5) Pins — RLS + grants.
--     Read: anyone who can already see the day's money, from either side
--     (a POS manager reading the day report, or a finance reader looking at
--     the reconciliation list) — a pin is never a secret.
--     Write: finance.override only (owner), seeded in 56_finance_override.sql.
--     The permission key is just a string here, so this file stays applicable
--     before 56 has run — the policy simply denies until the seed lands.
-- ---------------------------------------------------------------------
alter table pos.day_pins enable row level security;

drop policy if exists "pos_day_pins_read"  on pos.day_pins;
drop policy if exists "pos_day_pins_write" on pos.day_pins;

-- (select …) wrapper = one InitPlan eval per statement, not per row (MODULE-TEMPLATE.md §1)
create policy "pos_day_pins_read" on pos.day_pins for select to authenticated
  using ((select core.has_permission('pos.reports') or core.has_permission('finance.view')));
create policy "pos_day_pins_write" on pos.day_pins for all to authenticated
  using ((select core.has_permission('finance.override')))
  with check ((select core.has_permission('finance.override')));

revoke all on pos.day_pins from anon, authenticated;
-- business_date/reason only: pinned_by and pinned_at are stamped by their
-- defaults, and a client that could write them could forge who froze a day.
grant select on pos.day_pins to authenticated;
grant insert (business_date, reason) on pos.day_pins to authenticated;
grant update (reason)                on pos.day_pins to authenticated;
grant delete on pos.day_pins to authenticated;

-- =====================================================================
-- schema/49_pos_kitchen.sql
-- =====================================================================
-- ---------------------------------------------------------------------
--  49_pos_kitchen.sql — kitchen "mark ready" becomes per-unit
--
--  Owner request (2026-07-28): when a line has several units in the kitchen,
--  each "מוכן ✓" tap should mark ONE unit ready, not clear the whole line.
--  So pos_mark_item moves `done` by a single unit instead of jumping it to
--  `sent` (ready) / `served` (undo). Signature is unchanged (text, text, bool)
--  — p_ready=true advances one unit, p_ready=false steps one back — so no
--  client arity change. Read-modify-write stays server-side and clamped
--  (served ≤ done ≤ sent) so it can't clobber a waiter editing the same table
--  or drift out of the qty→sent→done→served pipeline.
--
--  Plan: docs/plans/pos-menu-kitchen.md (PR 1). Supersedes the whole-line
--  version in 43_pos_cutover.sql.
-- ---------------------------------------------------------------------
create or replace function pos.pos_mark_item(p_id text, p_item_id text, p_ready boolean)
returns void language plpgsql security definer set search_path = pos, public as $$
begin
  perform pos.require('pos.kitchen');
  update pos.pos_tables t
  set items = coalesce((
        select jsonb_agg(
          case when e->>'id' = p_item_id
               then e || jsonb_build_object('done',
                      case
                        -- one more unit ready, never past what's been sent
                        when p_ready then least(coalesce((e->>'sent')::int, 0),
                                                coalesce((e->>'done')::int, 0) + 1)
                        -- one unit back, never below what's already been served (carried out)
                        else greatest(coalesce((e->>'served')::int, 0),
                                      coalesce((e->>'done')::int, 0) - 1)
                      end)
               else e end)
        from jsonb_array_elements(t.items) e), '[]'::jsonb),
      updated_at = now()
  where t.id = p_id;
end; $$;

-- =====================================================================
-- schema/50_storage.sql
-- =====================================================================
-- =====================================================================
--  Lev Yam platform — STORAGE posture (repo source of truth, H7 2026-07-15;
--  the signed file, shared-quote stage 6, 2026-12-23)
--  Idempotent; safe to re-run in the Supabase SQL editor.
--
--  One private bucket: quotes-docs — signed contracts as files: the PDF/HTML
--  snapshots imported from the legacy quotes app, and the signed file Lev Yam
--  uploads when a contract is signed on paper (68_quotes_signing.sql). Legal
--  records, so (ARCHITECTURE.md §2 "sensitive artifacts get the strictest
--  storage"):
--    * read only by a holder of quotes.contracts AND quotes.view — the same
--      pair that reads the signing record (a signed file is the whole quote);
--    * written only as a new file, by the same pair, at
--      '<quote id>/signed-<13-digit ms>.<pdf|jpg|png>', for a quote whose
--      contract exists and is not signed yet; a PDF, JPEG or PNG of up to 10 MB;
--    * never overwritten or deleted by a client: there is no update or delete
--      policy (an upsert needs one, so it is refused too). Only service_role
--      (dashboard, Edge Functions) reaches past these.
--  Policies live HERE (and supabase/tests/rls_matrix.sql checks them) — never
--  in the dashboard. Each is scoped to bucket_id = 'quotes-docs'; the public
--  events-public bucket (58_events_public.sql) carries its own.
-- =====================================================================

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('quotes-docs', 'quotes-docs', false, 10485760, array['application/pdf', 'image/jpeg', 'image/png'])
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "quotes_docs_select" on storage.objects;
create policy "quotes_docs_select" on storage.objects for select to authenticated
  using (bucket_id = 'quotes-docs'
         and (select core.has_permission('quotes.contracts'))
         and (select core.has_permission('quotes.view')));

drop policy if exists "quotes_docs_insert" on storage.objects;
create policy "quotes_docs_insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'quotes-docs'
              and (select core.has_permission('quotes.contracts'))
              and (select core.has_permission('quotes.view'))
              and name ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/signed-[0-9]{13}\.(pdf|jpg|png)$'
              -- compared as text: a name is never cast, whatever it holds
              and exists (select 1 from quotes.contracts c
                          where c.quote_id::text = split_part(objects.name, '/', 1) and c.status <> 'signed'));

-- =====================================================================
-- schema/51_pos_menu.sql
-- =====================================================================
-- =====================================================================
--  51_pos_menu.sql — POS menu-as-data (PR 2 of the pos-menu-kitchen initiative)
--
--  The menu stops being a code literal (app-src/src/modules/pos/menu.ts) and
--  becomes owner-editable DB rows. This is the single source of truth for
--  categories, items, prices (HE/AR), add-ons, and meals; it retires the
--  hand-kept pos.menu_price() literal mirror (its price validation now reads
--  these tables) and feeds Phase 4's QR menu later.
--
--  Open house is retired going forward (owner 2026-07-28): no menu row carries
--  an open-house flag, new bills are always à-la-carte. History is untouched —
--  pricing_mode/oh_charge/is_open_house columns and pos.oh_charge() stay so a
--  reopened legacy bill still settles; new bills simply never use them.
--
--  Plan: docs/plans/pos-menu-kitchen.md. Seed = the August 2026 printed menu
--  (owner-confirmed prices) + the four hot drinks carried POS-only.
-- =====================================================================

-- ── 1) Tables ────────────────────────────────────────────────────────
create table if not exists pos.menu_categories (
  id         text primary key,                        -- stable slug ('salads', 'meals'…)
  name_he    text not null,
  name_ar    text not null,
  sort       int  not null default 0,
  pos_only   boolean not null default false,          -- sold at the POS but off the printed menu (drinks)
  active     boolean not null default true,
  updated_at timestamptz not null default now(),
  updated_by text
);

create table if not exists pos.menu_items (
  id          text primary key,                       -- stable slug
  category_id text not null references pos.menu_categories(id),
  name_he     text not null,
  name_ar     text not null,
  price       numeric not null default 0 check (price >= 0),
  sort        int  not null default 0,
  is_meal     boolean not null default false,         -- a combo: composition drives the picker + kitchen
  composition jsonb,                                  -- meals only: { includes:[…], slots:[{…,options:[…]}] }
  active      boolean not null default true,
  updated_at  timestamptz not null default now(),
  updated_by  text,
  constraint menu_items_meal_has_composition check (not is_meal or composition is not null)
);
create index if not exists menu_items_category_idx on pos.menu_items (category_id);
-- price validation (pos.menu_price) looks an item up by name — keep active names unique
-- so the lookup is unambiguous, and a duplicate name fails closed at edit time.
create unique index if not exists menu_items_name_active_idx on pos.menu_items (name_he) where active;

-- ── 2) Audit: stamp updated_at / updated_by from the JWT on write ─────
create or replace function pos.touch_menu_actor()
returns trigger language plpgsql security definer set search_path = pos, public as $$
begin
  new.updated_at := now();
  new.updated_by := coalesce(auth.jwt()->>'email', 'לא ידוע');
  return new;
end; $$;
drop trigger if exists menu_categories_touch on pos.menu_categories;
create trigger menu_categories_touch before insert or update on pos.menu_categories
for each row execute function pos.touch_menu_actor();
drop trigger if exists menu_items_touch on pos.menu_items;
create trigger menu_items_touch before insert or update on pos.menu_items
for each row execute function pos.touch_menu_actor();

-- ── 3) RLS: everyone who can see the POS reads the menu; only pos.menu writes ──
alter table pos.menu_categories enable row level security;
alter table pos.menu_items      enable row level security;
revoke all on pos.menu_categories, pos.menu_items from anon, authenticated;
grant select, insert, update, delete on pos.menu_categories, pos.menu_items to authenticated;

drop policy if exists menu_categories_read  on pos.menu_categories;
drop policy if exists menu_categories_write on pos.menu_categories;
drop policy if exists menu_items_read       on pos.menu_items;
drop policy if exists menu_items_write      on pos.menu_items;
-- (select …) wrapping keeps has_permission out of the per-row initplan (H4 sweep)
create policy menu_categories_read  on pos.menu_categories for select to authenticated
  using ((select core.has_permission('pos.view')));
create policy menu_categories_write on pos.menu_categories for all to authenticated
  using ((select core.has_permission('pos.menu'))) with check ((select core.has_permission('pos.menu')));
create policy menu_items_read  on pos.menu_items for select to authenticated
  using ((select core.has_permission('pos.view')));
create policy menu_items_write on pos.menu_items for all to authenticated
  using ((select core.has_permission('pos.menu'))) with check ((select core.has_permission('pos.menu')));

-- ── 4) Permission: pos.menu (owner + manager) ────────────────────────
insert into core.permissions (key, module, action, label) values
  ('pos.menu', 'pos', 'menu', 'עריכת תפריט — מנות, מחירים וקטגוריות')
on conflict (key) do nothing;
insert into core.role_permissions (role_id, permission_id)
select r.id, p.id from core.roles r join core.permissions p on p.key = 'pos.menu'
where r.key in ('owner', 'manager')
on conflict do nothing;

-- ── 5) Retire the literal price mirror → read the menu table ─────────
-- Same contract as before: price for a known item by its Hebrew name, NULL for
-- anything not on the menu (custom lines stay the deliberate no-check escape
-- hatch). Meals validate on their own top-line price; their components are not
-- separate priced lines. `stable` (reads a table) instead of `immutable`.
create or replace function pos.menu_price(p_name text)
returns numeric language sql stable set search_path = pos as $$
  select price from pos.menu_items where name_he = p_name and active limit 1
$$;
revoke all on function pos.menu_price(text) from public, anon, authenticated;

-- ── 6) Seed: the August 2026 menu (owner-confirmed) ──────────────────
insert into pos.menu_categories (id, name_he, name_ar, sort, pos_only) values
  ('salads', 'פתיחים וסלטים',      'مقبلات وسلطات',   10, false),
  ('sea',    'מהים',               'من البحر',        20, false),
  ('mahashi','הממולאים של אסרא',    'محاشي إسراء',     30, false),
  ('taboon', 'מאפים מהטאבון',       'مخبوزات من الطابون', 40, false),
  ('sweets', 'מתוקים',             'حلويات',          50, false),
  ('meals',  'ארוחות',             'وجبات',           60, false),
  ('drinks', 'שתייה חמה',          'مشروبات ساخنة',   80, true)
on conflict (id) do update set
  name_he = excluded.name_he, name_ar = excluded.name_ar,
  sort = excluded.sort, pos_only = excluded.pos_only;

insert into pos.menu_items (id, category_id, name_he, name_ar, price, sort, is_meal, composition) values
  -- פתיחים וסלטים
  ('tahini',   'salads', 'טחינה וחמוצים', 'طحينة ومخللات', 15, 10, false, null),
  ('labneh',   'salads', 'לבנה',          'لبنة',          20, 20, false, null),
  ('cabbage',  'salads', 'סלט כרוב',      'سلطة ملفوف',    27, 30, false, null),
  ('tabbouleh','salads', 'סלט טבולה',     'تبولة',         27, 40, false, null),
  ('salad_veg','salads', 'סלט ירקות',     'سلطة خضار',     32, 50, false, null),
  ('jarjir',   'salads', 'סלט ג׳רג׳יר',   'سلطة جرجير',    32, 60, false, null),
  ('hummus',   'salads', 'החומוס של רמי', 'حمّص رامي',     33, 70, false, null),
  ('chips',    'salads', 'צ׳יפס',         'بطاطس مقلية',   30, 80, false, null),
  -- מהים
  ('fish',     'sea',    'מנת דג',        'وجبة سمك',      80, 10, false, null),
  ('shrimp',   'sea',    'שרימפס',        'جمبري',         65, 20, false, null),
  -- הממולאים של אסרא
  ('vine_leaves',   'mahashi', 'עלי גפן',       'ورق عنب',      30, 10, false, null),
  ('stuffed_cabbage','mahashi','מלפוף',         'ملفوف محشي',   30, 20, false, null),
  ('stuffed_plate', 'mahashi', 'צלחת ממולאים',  'صحن محاشي',    54, 30, false, null),
  -- מאפים מהטאבון
  ('pastry_zaatar',  'taboon', 'מאפה זעתר',        'معجنة زعتر',        20, 10, false, null),
  ('pastry_pizza',   'taboon', 'מאפה פיצה',        'معجنة بيتزا',       28, 20, false, null),
  ('pastry_spinach', 'taboon', 'מאפה תרד וגבינה',  'معجنة سبانخ وجبنة', 32, 30, false, null),
  ('pita',           'taboon', 'פיתה בעבודת יד',   'خبز بيتا يدوي',      8, 40, false, null),
  -- מתוקים
  ('watermelon', 'sweets', 'אבטיח טרי',        'بطيخ طازج', 25, 10, false, null),
  ('cookies',    'sweets', 'עוגיות בעבודת יד', 'كعك بيتي',  15, 20, false, null),
  -- ארוחות (meals) — composition.includes = the FIXED dishes (display / kitchen);
  -- all guest CHOICES live in pos.menu_option_groups (52_pos_menu_options.sql).
  ('meal_breakfast', 'meals', 'ארוחת בוקר של הדוקטור', 'فطور الدكتور', 65, 10, true,
    jsonb_build_object('includes', jsonb_build_array())),
  ('meal_hummus', 'meals', 'ארוחת חומוס', 'وجبة حمّص', 55, 20, true,
    jsonb_build_object('includes', jsonb_build_array(
      jsonb_build_object('name_he','מנת חומוס','name_ar','صحن حمّص'),
      jsonb_build_object('name_he','סלט ירקות','name_ar','سلطة خضار'),
      jsonb_build_object('name_he','טחינה וחמוצים','name_ar','طحينة ومخللات')))),
  ('meal_chef', 'meals', 'ארוחת השף', 'وجبة الشيف', 75, 30, true,
    jsonb_build_object('includes', jsonb_build_array(
      jsonb_build_object('name_he','מיקס ממולאים','name_ar','تشكيلة محاشي'),
      jsonb_build_object('name_he','טחינה וחמוצים','name_ar','طحينة ومخللات')))),
  ('meal_fisherman', 'meals', 'ארוחת הדייג', 'وجبة الصيّاد', 110, 40, true,
    jsonb_build_object('includes', jsonb_build_array(
      jsonb_build_object('name_he','מנת דג','name_ar','وجبة سمك'),
      jsonb_build_object('name_he','צ׳יפס','name_ar','بطاطس مقلية')))),
  -- שתייה חמה (POS-only, carried from the previous menu)
  ('drink_espresso',    'drinks', 'אספרסו / שחור', 'إسبريسو / قهوة سوداء', 5,  10, false, null),
  ('drink_coffee_milk', 'drinks', 'קפה עם חלב',    'قهوة بحليب',           8,  20, false, null),
  ('drink_tea_cup',     'drinks', 'תה בכוס',       'شاي بكوب',             8,  30, false, null),
  ('drink_tea_pot',     'drinks', 'קנקן תה',       'إبريق شاي',            15, 40, false, null)
on conflict (id) do update set
  category_id = excluded.category_id, name_he = excluded.name_he, name_ar = excluded.name_ar,
  price = excluded.price, sort = excluded.sort,
  is_meal = excluded.is_meal, composition = excluded.composition;

-- =====================================================================
-- schema/52_pos_menu_options.sql
-- =====================================================================
-- =====================================================================
--  52_pos_menu_options.sql — per-item option groups (PR 2b)
--
--  Owner feedback (2026-07-29): add-ons are not standalone items — they are
--  OPTIONS on an item, and meals use the same mechanism. An item (or meal)
--  carries option groups of three kinds:
--    choice — pick one (breakfast spread לבנה|טחינה, main שקשוקה|חביתה)
--    count  — a quantity min..max with `included` free units, each extra priced
--             (hummus pita: 1 free, extra +₪5; breakfast pita 0–1 free)
--    add    — optional add(s), each priced (egg +₪5, olives +₪5)
--
--  Meals keep their FIXED dishes in pos.menu_items.composition.includes (display /
--  kitchen), and move all guest CHOICES here. The standalone add-on items are gone
--  (removed from 51's seed). Line price = base + Σ selected option deltas; the
--  close-path validates that server-side (see the pos_close_table change below).
--
--  Plan: docs/plans/pos-menu-kitchen.md.
-- =====================================================================

-- ── 1) Tables ────────────────────────────────────────────────────────
create table if not exists pos.menu_option_groups (
  id         text primary key,
  item_id    text not null references pos.menu_items(id) on delete cascade,
  name_he    text not null,
  name_ar    text not null,
  kind       text not null check (kind in ('choice', 'count', 'add')),
  min_sel    int  not null default 0,     -- choice: 1 = required; add: 0; count: min qty
  max_sel    int  not null default 1,     -- choice: 1; add: N allowed; count: max qty
  included   int  not null default 0,     -- count only: free units before per-unit pricing
  sort       int  not null default 0,
  updated_at timestamptz not null default now(),
  updated_by text,
  constraint menu_option_groups_sel_chk check (max_sel >= min_sel and included >= 0)
);
create index if not exists menu_option_groups_item_idx on pos.menu_option_groups (item_id);

create table if not exists pos.menu_options (
  id          text primary key,
  group_id    text not null references pos.menu_option_groups(id) on delete cascade,
  name_he     text not null,
  name_ar     text not null,
  price_delta numeric not null default 0 check (price_delta >= 0), -- per selection (count: per unit)
  sort        int  not null default 0
);
create index if not exists menu_options_group_idx on pos.menu_options (group_id);

-- ── 2) Audit trigger (reuse the menu actor stamp from 51) ────────────
drop trigger if exists menu_option_groups_touch on pos.menu_option_groups;
create trigger menu_option_groups_touch before insert or update on pos.menu_option_groups
for each row execute function pos.touch_menu_actor();

-- ── 3) RLS: read with pos.view, write with pos.menu (same as the menu) ──
alter table pos.menu_option_groups enable row level security;
alter table pos.menu_options       enable row level security;
revoke all on pos.menu_option_groups, pos.menu_options from anon, authenticated;
grant select, insert, update, delete on pos.menu_option_groups, pos.menu_options to authenticated;

drop policy if exists menu_option_groups_read  on pos.menu_option_groups;
drop policy if exists menu_option_groups_write on pos.menu_option_groups;
drop policy if exists menu_options_read        on pos.menu_options;
drop policy if exists menu_options_write       on pos.menu_options;
create policy menu_option_groups_read  on pos.menu_option_groups for select to authenticated
  using ((select core.has_permission('pos.view')));
create policy menu_option_groups_write on pos.menu_option_groups for all to authenticated
  using ((select core.has_permission('pos.menu'))) with check ((select core.has_permission('pos.menu')));
create policy menu_options_read  on pos.menu_options for select to authenticated
  using ((select core.has_permission('pos.view')));
create policy menu_options_write on pos.menu_options for all to authenticated
  using ((select core.has_permission('pos.menu'))) with check ((select core.has_permission('pos.menu')));

-- (server-side price validation lives in 53_pos_close_options.sql: pos.option_charge
--  computes an option's effective charge, and the close path validates each line.)

-- ── 4) Seed: item options + meal option groups ───────────────────────
-- egg / olives as options on the items that offer them
insert into pos.menu_option_groups (id, item_id, name_he, name_ar, kind, min_sel, max_sel, included, sort) values
  ('g_hummus_add',  'hummus',         'תוספות', 'إضافات', 'add',   0, 1, 0, 10),
  ('g_hummus_pita', 'hummus',         'פיתה',   'خبز',    'count', 0, 4, 1, 20),  -- like the meal: 1 free, extras +₪5
  ('g_spinach_add', 'pastry_spinach', 'תוספות', 'إضافات', 'add',   0, 1, 0, 10),
  ('g_pizza_add',   'pastry_pizza',   'תוספות', 'إضافات', 'add',   0, 1, 0, 10)
on conflict (id) do update set item_id = excluded.item_id, name_he = excluded.name_he,
  name_ar = excluded.name_ar, kind = excluded.kind, min_sel = excluded.min_sel,
  max_sel = excluded.max_sel, included = excluded.included, sort = excluded.sort;
insert into pos.menu_options (id, group_id, name_he, name_ar, price_delta, sort) values
  ('o_hummus_egg',   'g_hummus_add',  'תוספת ביצה',  'إضافة بيضة',  5, 10),
  ('o_hummus_pita',  'g_hummus_pita', 'פיתה',        'خبز',         5, 20),
  ('o_spinach_egg',  'g_spinach_add', 'תוספת ביצה',  'إضافة بيضة',  5, 10),
  ('o_pizza_olives', 'g_pizza_add',   'תוספת זיתים', 'إضافة زيتون', 5, 10)
on conflict (id) do update set group_id = excluded.group_id, name_he = excluded.name_he,
  name_ar = excluded.name_ar, price_delta = excluded.price_delta, sort = excluded.sort;

-- meal choices (fixed meal dishes stay in menu_items.composition.includes)
insert into pos.menu_option_groups (id, item_id, name_he, name_ar, kind, min_sel, max_sel, included, sort) values
  -- ארוחת בוקר של הדוקטור
  ('g_bf_main',   'meal_breakfast', 'עיקרית', 'الطبق الرئيسي', 'choice', 1, 1, 0, 10),
  ('g_bf_salad',  'meal_breakfast', 'סלט',    'سلطة',          'choice', 1, 1, 0, 20),
  ('g_bf_spread', 'meal_breakfast', 'ממרח',   'إضافة',         'choice', 1, 1, 0, 30),
  ('g_bf_pita',   'meal_breakfast', 'פיתה',   'خبز',           'count',  0, 4, 1, 40),  -- 1 free, extras +₪5
  -- ארוחת חומוס
  ('g_hm_add',    'meal_hummus',    'תוספות', 'إضافات', 'add',   0, 1, 0, 10),
  ('g_hm_pita',   'meal_hummus',    'פיתה',   'خبز',    'count', 0, 4, 1, 20),
  -- ארוחת השף
  ('g_chef_salad',  'meal_chef', 'סלט',  'سلطة',  'choice', 1, 1, 0, 10),
  ('g_chef_pastry', 'meal_chef', 'מאפה', 'معجنة', 'choice', 1, 1, 0, 20),
  -- ארוחת הדייג
  ('g_fish_salad', 'meal_fisherman', 'סלט', 'سلطة', 'choice', 1, 1, 0, 10)
on conflict (id) do update set item_id = excluded.item_id, name_he = excluded.name_he,
  name_ar = excluded.name_ar, kind = excluded.kind, min_sel = excluded.min_sel,
  max_sel = excluded.max_sel, included = excluded.included, sort = excluded.sort;

insert into pos.menu_options (id, group_id, name_he, name_ar, price_delta, sort) values
  ('o_bf_shakshuka', 'g_bf_main',  'שקשוקה',    'شكشوكة',   0, 10),
  ('o_bf_omelet',    'g_bf_main',  'חביתה',     'عجة',      0, 20),
  ('o_bf_omelet_veg','g_bf_main',  'חביתת ירק', 'عجة خضار', 0, 30),
  ('o_bf_salad_cab', 'g_bf_salad', 'סלט כרוב',   'سلطة ملفوف', 0, 10),
  ('o_bf_salad_tab', 'g_bf_salad', 'סלט טבולה',  'تبولة',      0, 20),
  ('o_bf_salad_veg', 'g_bf_salad', 'סלט ירקות',  'سلطة خضار',  0, 30),
  ('o_bf_salad_jar', 'g_bf_salad', 'סלט ג׳רג׳יר','سلطة جرجير', 0, 40),
  ('o_bf_labneh',    'g_bf_spread','לבנה',   'لبنة',           0, 10),
  ('o_bf_tahini',    'g_bf_spread','טחינה',  'طحينة',          0, 20),
  ('o_bf_pita',      'g_bf_pita',  'פיתה',   'خبز',            5, 10),
  ('o_hm_egg',       'g_hm_add',   'תוספת ביצה', 'إضافة بيضة', 5, 10),
  ('o_hm_pita',      'g_hm_pita',  'פיתה',   'خبز',            5, 10),
  ('o_chef_salad_cab', 'g_chef_salad', 'סלט כרוב',   'سلطة ملفوف', 0, 10),
  ('o_chef_salad_tab', 'g_chef_salad', 'סלט טבולה',  'تبولة',      0, 20),
  ('o_chef_salad_veg', 'g_chef_salad', 'סלט ירקות',  'سلطة خضار',  0, 30),
  ('o_chef_salad_jar', 'g_chef_salad', 'סלט ג׳רג׳יר','سلطة جرجير', 0, 40),
  ('o_chef_zaatar',  'g_chef_pastry', 'מאפה זעתר',       'معجنة زعتر',        0, 10),
  ('o_chef_pizza',   'g_chef_pastry', 'מאפה פיצה',       'معجنة بيتزا',       0, 20),
  ('o_chef_spinach', 'g_chef_pastry', 'מאפה תרד וגבינה', 'معجنة سبانخ وجبنة', 0, 30),
  ('o_fish_salad_cab', 'g_fish_salad', 'סלט כרוב',   'سلطة ملفوف', 0, 10),
  ('o_fish_salad_tab', 'g_fish_salad', 'סלט טבולה',  'تبولة',      0, 20),
  ('o_fish_salad_veg', 'g_fish_salad', 'סלט ירקות',  'سلطة خضار',  0, 30),
  ('o_fish_salad_jar', 'g_fish_salad', 'סלט ג׳רג׳יר','سلطة جرجير', 0, 40)
on conflict (id) do update set group_id = excluded.group_id, name_he = excluded.name_he,
  name_ar = excluded.name_ar, price_delta = excluded.price_delta, sort = excluded.sort;

-- =====================================================================
-- schema/53_pos_close_options.sql
-- =====================================================================
-- =====================================================================
--  53_pos_close_options.sql — option-aware price validation on close (PR 2b)
--
--  With per-item options (52), a line's unit_price is base + Σ option deltas, so
--  the close path can no longer validate `unit_price == menu_price(name)`. This
--  file adds:
--    * pos.option_charge(option_id, qty) — the effective charge of one selected
--      option (count kind: only units beyond `included` are charged);
--    * pos.assert_line_prices(p_items) — validates every non-custom line's
--      unit_price against base + its options, rejecting unknown option ids
--      (tampering) and price mismatches;
--  and redefines pos.pos_close_table to call assert_line_prices in place of the
--  old inline base-only check. The rest of the function is byte-identical to
--  47_pos_payments.sql (money path unchanged).
--
--  Plan: docs/plans/pos-menu-kitchen.md.
-- =====================================================================

-- Effective charge of one selected option. NULL if the id is unknown — an
-- unknown option on a line is tampering, which assert_line_prices rejects.
create or replace function pos.option_charge(p_id text, p_qty int)
returns numeric language sql stable set search_path = pos as $$
  select case g.kind
    when 'count' then greatest(0, coalesce(p_qty, 0) - g.included) * o.price_delta
    else o.price_delta   -- choice / add: one delta per selection
  end
  from pos.menu_options o
  join pos.menu_option_groups g on g.id = o.group_id
  where o.id = p_id
$$;
revoke all on function pos.option_charge(text, int) from public, anon, authenticated;

-- Server-side price guard: each non-custom line's unit_price must equal its base
-- menu price plus the charges of its selected options. Custom items and items not
-- on the menu (menu_price NULL) stay the deliberate no-check escape hatch.
create or replace function pos.assert_line_prices(p_items jsonb)
returns void language plpgsql stable set search_path = pos as $$
declare
  it     jsonb;
  v_base numeric;
  v_opts numeric;
begin
  for it in select value from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) loop
    if coalesce((it->>'is_custom')::boolean, false) then continue; end if;
    v_base := pos.menu_price(it->>'item_name');
    if v_base is null then continue; end if;
    -- reject any selected option whose id isn't in the menu (tampered price)
    if exists (
      select 1 from jsonb_array_elements(coalesce(it->'options', '[]'::jsonb)) o
      where pos.option_charge(o->>'id', coalesce((o->>'qty')::int, 1)) is null
    ) then
      raise exception 'תוספת לא מוכרת בפריט %', it->>'item_name';
    end if;
    select coalesce(sum(pos.option_charge(o->>'id', coalesce((o->>'qty')::int, 1))), 0)
      into v_opts
    from jsonb_array_elements(coalesce(it->'options', '[]'::jsonb)) o;
    if v_base + v_opts <> coalesce((it->>'unit_price')::numeric, 0) then
      raise exception 'מחיר פריט אינו תואם לתפריט (%)', it->>'item_name';
    end if;
  end loop;
end; $$;
revoke all on function pos.assert_line_prices(jsonb) from public, anon, authenticated;

create or replace function pos.pos_close_table(p_bill jsonb, p_items jsonb, p_payments jsonb default '[]'::jsonb)
returns void language plpgsql security definer set search_path = pos, public as $$
declare
  v_id       text    := p_bill->>'id';
  v_oh       numeric := coalesce((p_bill->>'oh_charge')::numeric, 0);
  v_extras   numeric := coalesce((p_bill->>'extras_total')::numeric, 0);
  v_discount numeric := coalesce((p_bill->>'discount')::numeric, 0);
  v_grand    numeric := coalesce((p_bill->>'grand_total')::numeric, 0);
  v_tip      numeric := coalesce((p_bill->>'tip')::numeric, 0);
  v_kind     text    := nullif(btrim(p_bill->>'discount_kind'), '');
  v_reason   text    := nullif(btrim(p_bill->>'discount_reason'), '');
  v_adults   int     := coalesce((p_bill->>'guests_adults')::int, 0);
  v_children int     := coalesce((p_bill->>'guests_children')::int, 0);
  v_cash     numeric;
  v_card     numeric;
  v_pcount   int;
  v_left     numeric;
  v_computed_extras numeric;
  r          record;
begin
  perform pos.require('pos.order');
  -- this close writes several payment rows + tip_part updates; suppress the
  -- per-row auto re-post (48) so they don't each fire — we re-post once at the
  -- end instead. No-op until 48 is applied.
  perform set_config('levyam.suppress_repost', 'on', true);

  -- every discount is attributed — enforced here, not just in the UI, because
  -- "nothing from the side" is only true if the database refuses the alternative
  if v_discount > 0 then
    if v_kind is null then
      raise exception 'יש לציין את סיבת ההנחה';
    end if;
    if v_kind = 'other' and v_reason is null then
      raise exception 'יש לפרט את סיבת ההנחה';
    end if;
  end if;

  -- server-side price validation: each non-custom line's unit_price must equal
  -- its base menu price plus its selected options' charges (52/53). Custom items
  -- and off-menu items stay the deliberate no-price-check escape hatch.
  perform pos.assert_line_prices(p_items);

  if coalesce(p_bill->>'pricing_mode', 'open_house') = 'open_house'
     and v_oh <> pos.oh_charge(v_adults, v_children) then
    raise exception 'סכום בית פתוח (%) אינו תואם למספר הסועדים', v_oh;
  end if;

  select coalesce(sum(coalesce((it->>'qty')::int, 0) * coalesce((it->>'unit_price')::numeric, 0)), 0)
    into v_computed_extras
  from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) it
  where coalesce(p_bill->>'pricing_mode', 'open_house') <> 'open_house'
     or not coalesce((it->>'is_open_house')::boolean, false);

  if v_extras <> v_computed_extras then
    raise exception 'סכום התוספות (%) אינו תואם לפריטים שהוזמנו (%)', v_extras, v_computed_extras;
  end if;

  if v_grand <> v_oh + v_extras - v_discount then
    raise exception 'חשבון לא עקבי: סה״כ (%) שונה מ-בית פתוח (%) + תוספות (%) − הנחה (%)', v_grand, v_oh, v_extras, v_discount;
  end if;

  -- record the closing payment(s) before deriving — one row per array entry
  insert into pos.pos_payments (bill_id, method, amount, note, taken_by)
  select v_id,
         coalesce(pmt->>'method', 'cash'),
         (pmt->>'amount')::numeric,
         nullif(btrim(pmt->>'note'), ''),
         coalesce(auth.jwt()->>'email', 'לא ידוע')
  from jsonb_array_elements(coalesce(p_payments, '[]'::jsonb)) pmt
  where coalesce((pmt->>'amount')::numeric, 0) > 0
    and coalesce(pmt->>'method', 'cash') in ('cash', 'card');

  -- allocate the bill's tip across its payments, newest first, so that
  -- (amount - tip_part) is exactly the revenue collected by each payment
  update pos.pos_payments set tip_part = 0 where bill_id = v_id;
  v_left := v_tip;
  for r in select id, amount from pos.pos_payments
            where bill_id = v_id order by taken_at desc, id desc loop
    exit when v_left <= 0;
    update pos.pos_payments set tip_part = least(v_left, r.amount) where id = r.id;
    v_left := v_left - least(v_left, r.amount);
  end loop;

  -- cash/card come from the recorded payments — the client no longer gets to
  -- assert what was collected. BACKWARD COMPAT: a legacy client (pre-split-
  -- payments) records no payments and instead sends cash_paid/card_paid in the
  -- payload; when there are zero recorded payments, trust those so the deployed
  -- POS keeps closing tables until the new client ships.
  select coalesce(sum(amount) filter (where method = 'cash'), 0),
         coalesce(sum(amount) filter (where method = 'card'), 0),
         count(*)
    into v_cash, v_card, v_pcount
  from pos.pos_payments where bill_id = v_id;

  if v_pcount = 0 then
    v_cash := coalesce((p_bill->>'cash_paid')::numeric, 0);
    v_card := coalesce((p_bill->>'card_paid')::numeric, 0);
  end if;

  if v_cash + v_card <> v_grand + v_tip then
    raise exception 'חשבון לא עקבי: תשלומים שנרשמו (%) שונים מסה״כ + טיפ (%)', v_cash + v_card, v_grand + v_tip;
  end if;

  insert into pos.pos_bills (
    id, table_num, name, status, closed_by, guests_adults, guests_children,
    pricing_mode, opened_at, paid_at, items_count,
    oh_charge, extras_total, menu_value, discount, discount_kind, discount_reason,
    grand_total, tip, cash_paid, card_paid, items
  ) values (
    v_id,
    (p_bill->>'table_num')::int, p_bill->>'name',
    coalesce(p_bill->>'status','paid'), p_bill->>'closed_by',
    v_adults, v_children,
    coalesce(p_bill->>'pricing_mode','open_house'),
    (p_bill->>'opened_at')::timestamptz,
    coalesce((p_bill->>'paid_at')::timestamptz, now()),
    coalesce((p_bill->>'items_count')::int,0),
    v_oh, v_extras,
    coalesce((p_bill->>'menu_value')::numeric,0),
    v_discount, v_kind, v_reason,
    v_grand, v_tip, v_cash, v_card,
    coalesce(p_bill->'items','[]'::jsonb)
  )
  on conflict (id) do update set
    status=excluded.status, paid_at=excluded.paid_at,
    cash_paid=excluded.cash_paid, card_paid=excluded.card_paid,
    discount=excluded.discount, discount_kind=excluded.discount_kind,
    discount_reason=excluded.discount_reason, tip=excluded.tip,
    grand_total=excluded.grand_total, items=excluded.items;

  delete from pos.pos_bill_items where bill_id = v_id;
  insert into pos.pos_bill_items
    (bill_id, table_num, paid_at, item_name, category, is_open_house, is_custom, unit_price, qty)
  select v_id, (p_bill->>'table_num')::int,
         coalesce((p_bill->>'paid_at')::timestamptz, now()),
         it->>'item_name', it->>'category',
         coalesce((it->>'is_open_house')::boolean,false),
         coalesce((it->>'is_custom')::boolean,false),
         coalesce((it->>'unit_price')::numeric,0),
         coalesce((it->>'qty')::int,0)
  from jsonb_array_elements(coalesce(p_items,'[]'::jsonb)) as it;

  delete from pos.pos_tables where id = v_id;

  -- Re-post every already-booked day this bill touches. Usually that's just
  -- today (a no-op — today isn't booked yet). But a reopened past bill can carry
  -- payments on a past, booked day, and the tip_part reallocation above
  -- (suppressed, so it didn't fire the row trigger) changed their revenue. The
  -- bill's own paid_at day is included too: a legacy/fallback close records NO
  -- payment rows (post_day reads its revenue straight off the bill, 47), and the
  -- pos_bills insert was suppressed with everything else — so without paid_at
  -- here a fallback close onto a booked day would never re-post. repost_if_posted
  -- is defined in 48; the reference resolves at call time. Then lift the suppress.
  for r in
    select distinct d from (
      select (taken_at at time zone 'Asia/Jerusalem')::date as d
      from pos.pos_payments where bill_id = v_id
      union
      select (coalesce((p_bill->>'paid_at')::timestamptz, now()) at time zone 'Asia/Jerusalem')::date
    ) days loop
    perform pos.repost_if_posted(r.d);
  end loop;
  perform set_config('levyam.suppress_repost', '', true);
end; $$;

-- =====================================================================
-- schema/54_finance_categories.sql
-- =====================================================================
-- =====================================================================
--  54_finance_categories.sql — finance categories-as-data (PR A of the
--  finance books-integrity initiative).
--
--  The category taxonomy stops being a hardcoded CHECK constraint declared
--  three times across two files (20_finance.sql inline + re-declared, then
--  21_finance_spine.sql again for the POS categories) and mirrored a fourth
--  time client-side in app-src/src/modules/finance/categories.ts. It becomes
--  owner-editable rows, and this table is the single source of truth for:
--
--    * which categories exist, per kind, and their HE/AR labels;
--    * which of them are DERIVED-ONLY — `owned_by_module` non-null means a
--      module posting function is the one writer and humans are locked out.
--      finance.entries_guard() now reads that column instead of carrying its
--      own array literal.
--
--  It also closes a real hole: finance.expected.category was free text with
--  no constraint at all, so plan and actual could name different categories
--  for the same money. Both tables now carry a composite FK that enforces
--  the category exists AND matches the row's income/expense sense.
--
--  Re-runnable; apply after 53. Plan: docs/plans/finance-books-integrity.md
-- =====================================================================

-- ---------------------------------------------------------------------
--  1) The table
--     (kind, key) is the natural key — a surrogate id keeps the FKs below
--     composite while still allowing the same slug under both kinds later
--     (an 'other' expense as well as an 'other' income).
-- ---------------------------------------------------------------------
create table if not exists finance.categories (
  id              uuid primary key default gen_random_uuid(),
  kind            text not null check (kind in ('income','expense')),
  key             text not null,                       -- stable slug; posting functions reference it
  label_he        text not null,
  label_ar        text not null,
  owned_by_module text references core.modules(key) on update cascade,
  active          boolean not null default true,       -- archived: hidden from pickers, history stays valid
  sort            int not null default 0,
  updated_at      timestamptz not null default now(),
  updated_by      text,
  unique (kind, key)
  -- The label and slug CHECKs are added AFTER the adopt step below, NOT VALID —
  -- see the comment there. Declaring them inline would let a single malformed
  -- legacy row abort the whole migration on a live ledger.
);

-- No extra index: unique (kind, key) already serves the FK checks and the guard
-- lookup, and the only app query is an unfiltered `order by kind, sort` over a
-- table that holds dozens of rows. A partial `where active` index could not
-- serve it anyway.

-- Audit stamp from the JWT, same pattern as pos.menu (51_pos_menu.sql).
create or replace function finance.touch_category_actor()
returns trigger language plpgsql security definer set search_path = finance, public as $$
begin
  new.updated_at := now();
  new.updated_by := coalesce(auth.jwt()->>'email', 'לא ידוע');
  return new;
end; $$;
revoke all on function finance.touch_category_actor() from public;

drop trigger if exists finance_categories_touch on finance.categories;
create trigger finance_categories_touch before insert or update on finance.categories
for each row execute function finance.touch_category_actor();

-- ---------------------------------------------------------------------
--  2) Seed — every category valid today (so no historical row is orphaned
--     by the FKs below), plus the real-world gaps confirmed by the owner at
--     kickoff: rent, utilities, insurance, taxes, payment fees, event costs
--     and donations. Labels carry over verbatim from the module dictionary
--     (app-src/src/modules/finance/i18n.ts) so nothing renames itself.
--
--     'makrer' keeps its slug (history references it) but gets a clearer label:
--     it reads as מקרר / برّاد — the fridge — i.e. drinks income, which is still
--     live, so it seeds ACTIVE. The slug is deliberately NOT renamed; renaming a
--     key would silently re-file every historical row under it.
--
--     Note the seeds use ON CONFLICT DO NOTHING throughout: re-running this file
--     must never stomp a label the owner has since edited in the admin UI.
-- ---------------------------------------------------------------------
insert into finance.categories (kind, key, label_he, label_ar, owned_by_module, active, sort) values
  -- expenses — operations
  ('expense', 'equipment',     'ציוד',                 'معدات',                    null,     true,  10),
  ('expense', 'inventory',     'מלאי',                 'مخزون',                    null,     true,  20),
  ('expense', 'maintenance',   'תחזוקה',               'صيانة',                    null,     true,  30),
  ('expense', 'suppliers',     'ספקים',                'موردون',                   null,     true,  40),
  ('expense', 'marketing',     'שיווק',                'تسويق',                    null,     true,  50),
  -- expenses — overhead (new)
  ('expense', 'rent',          'שכירות',               'إيجار',                    null,     true,  60),
  ('expense', 'utilities',     'חשמל ומים',            'كهرباء ومياه',             null,     true,  70),
  ('expense', 'insurance',     'ביטוח',                'تأمين',                    null,     true,  80),
  ('expense', 'taxes',         'מסים ומע״מ',           'ضرائب وقيمة مضافة',        null,     true,  90),
  ('expense', 'payment_fees',  'עמלות סליקה ובנק',     'عمولات الدفع والبنك',      null,     true, 100),
  -- expenses — people
  ('expense', 'salaries',      'משכורות',              'رواتب',                    null,     true, 110),
  ('expense', 'or_prati',      'אור פרטי',             'أور خاص',                  null,     true, 120),
  ('expense', 'nimer',         'נימר',                 'نمر',                      null,     true, 130),
  -- expenses — events (new)
  ('expense', 'event_costs',   'עלויות אירועים',       'تكاليف المناسبات',         null,     true, 140),
  -- expenses — module-written
  ('expense', 'pos_food',      'POS — מזון',           'POS — طعام',               'pos',    true, 200),
  ('expense', 'pos_labor',     'POS — שכר יומי',       'POS — أجر يومي',           'pos',    true, 210),
  -- income
  ('income',  'bookings',      'הזמנות',               'حجوزات',                   null,     true,  10),
  ('income',  'donations',     'תרומות ומענקים',       'تبرعات ومنح',              null,     true,  20),
  ('income',  'other',         'אחר',                  'أخرى',                     null,     true,  30),
  ('income',  'makrer',        'מקרר ושתייה',          'برّاد ومشروبات',           null,     true,  40),
  -- income — module-written
  ('income',  'events',        'אירועים',              'مناسبات',                  'quotes', true, 200),
  ('income',  'pos',           'POS — יום מכירות',     'POS — يوم مبيعات',         'pos',    true, 210)
on conflict (kind, key) do nothing;

-- ---------------------------------------------------------------------
--  3) Adopt orphans BEFORE the FKs land.
--     20_finance.sql shipped a placeholder taxonomy first (rent/utilities/
--     insurance/…) and replaced it with a NOT VALID constraint precisely so
--     live rows under retired names would survive. Those rows are still out
--     there. Anything referenced by a real row and not named above is
--     adopted as an INACTIVE category, so the FK resolves and history is
--     preserved — but nobody can file new money under it.
--
--     Idempotent: a second run finds nothing left to adopt.
-- ---------------------------------------------------------------------
--     Labels fall back to a placeholder when the legacy slug is blank:
--     finance.expected.category was unconstrained free text (the very hole this
--     file closes), so '' is possible and must not abort the migration.
insert into finance.categories (kind, key, label_he, label_ar, active, sort)
select s.kind,
       s.category,
       coalesce(nullif(btrim(s.category), ''), '(קטגוריה ללא שם)'),
       coalesce(nullif(btrim(s.category), ''), '(فئة بلا اسم)'),
       false, 900
from (
  select kind, category from finance.entries
  union
  select case direction when 'in' then 'income' else 'expense' end, category
  from finance.expected
) s
where not exists (
  select 1 from finance.categories c where c.kind = s.kind and c.key = s.category);

-- Both invariants land AFTER the adopt step and NOT VALID on purpose: a retired
-- legacy slug in some old prod row must not be able to fail this whole file, but
-- everything created from here on is held to them.
--   * key    — permanent (column grants make it non-updatable) and referenced by
--              posting functions, so its shape is an invariant, not a form hint.
--   * labels — ARCHITECTURE §7.5: anything user-facing exists in BOTH languages.
--              The admin form checks this too; this is the guard that holds.
alter table finance.categories drop constraint if exists finance_categories_key_check;
alter table finance.categories add constraint finance_categories_key_check
  check (key ~ '^[a-z][a-z0-9_]*$') not valid;

alter table finance.categories drop constraint if exists finance_categories_labels_check;
alter table finance.categories add constraint finance_categories_labels_check
  check (btrim(label_he) <> '' and btrim(label_ar) <> '') not valid;

-- ---------------------------------------------------------------------
--  4) One-writer-per-category, read from the table instead of a literal.
--     SECURITY DEFINER so the guard resolves ownership regardless of the
--     writer's read permissions (a finance.manage holder who somehow lacks
--     finance.view must still be blocked from a derived category, not
--     silently waved through because the lookup returned no row).
-- ---------------------------------------------------------------------
-- Both rules a category can impose on a manual write live here, so the taxonomy
-- owns them rather than each writing table re-deriving one of them:
--   * owned_by_module  → a module posting function is the one writer
--   * active = false   → archived; readable history, but no new MANUAL entry
--
-- Scope, precisely: this runs from finance.entries_guard(), which every posting
-- function short-circuits via the levyam.finance_posting GUC. The PLAN side has
-- its own guard below (finance.expected_guard), so a new expectation cannot be
-- filed under an archived category either. What archiving deliberately does NOT
-- do is block finance.record_payment() from fulfilling an expectation ALREADY
-- open under the category — that money was planned before the archive, and
-- refusing it would strand it with nowhere valid to file it.
-- Existence/kind-correctness is NOT this function's job — the composite FK
-- already rejects those, and duplicating it here would just fail differently.
create or replace function finance.assert_category_writable(p_kind text, p_key text)
returns void language plpgsql stable security definer set search_path = finance, public as $$
declare c record;
begin
  select owned_by_module, active into c
  from finance.categories where kind = p_kind and key = p_key;
  if not found then
    return;                       -- the FK will reject it a moment from now
  end if;
  if c.owned_by_module is not null then
    raise exception 'הקטגוריה "%" נרשמת אוטומטית על ידי מודול (%) — לא ניתן להזין אותה ידנית', p_key, c.owned_by_module;
  end if;
  if not c.active then
    raise exception 'הקטגוריה "%" בארכיון — לא ניתן לרשום אליה תנועות חדשות', p_key;
  end if;
end; $$;
-- revoking from `authenticated` alone leaves the implicit PUBLIC grant in
-- place — the escalation shape this repo has already been bitten by twice.
revoke all on function finance.assert_category_writable(text, text) from public;
grant execute on function finance.assert_category_writable(text, text) to authenticated;

-- The one-writer rule for a MODULE that is posting, rather than for a human
-- typing into the entries form. assert_category_writable() above answers "may a
-- person write here?" and its answer is no for every module-owned category —
-- correct for manual entry, wrong for record_payment(), because 'events' is
-- owned by quotes and every quotes deposit posts under it. The question here is
-- narrower: is this poster the module that OWNS the category?
--
-- Two deliberate differences from its sibling:
--   * the owner (finance.override) is exempt — owner decision 2026-08-12: the
--     owner may record a payment into any category, and finance.audit_log keeps
--     the receipt;
--   * `active` is NOT consulted. Archiving a category must never strand money
--     that was already planned under it (the carve-out documented above).
create or replace function finance.assert_category_writer(p_kind text, p_key text, p_module text)
returns void language plpgsql stable security definer
set search_path = finance, core, public as $$
declare c record;
begin
  if core.has_permission('finance.override') then
    return;
  end if;
  select owned_by_module into c
  from finance.categories where kind = p_kind and key = p_key;
  if not found then
    return;                       -- the FK will reject it a moment from now
  end if;
  if c.owned_by_module is not null and c.owned_by_module is distinct from p_module then
    raise exception 'הקטגוריה "%" שייכת למודול % — % אינו רשאי לרשום אליה',
      p_key, c.owned_by_module, p_module;
  end if;
end; $$;
-- No grant to `authenticated`, unlike its sibling: the only caller is
-- record_payment(), which is SECURITY DEFINER and runs as the owner. `finance`
-- is an API-exposed schema, so granting it would make this callable over
-- PostgREST by any signed-in account — turning it into an oracle that leaks
-- finance.categories.owned_by_module for arbitrary pairs and, by returning
-- silently, whether the caller holds finance.override.
revoke all on function finance.assert_category_writer(text, text, text) from public;

-- Authored here and ONLY here (21_finance_spine.sql's copy was retired with the
-- literal it carried) — the one-writer rule is data now, so a stale second copy
-- would protect the old slugs and silently miss every category added since.
create or replace function finance.entries_guard()
returns trigger language plpgsql as $$
begin
  if finance.is_posting() then      -- one reader, see 21_finance_spine.sql
    return coalesce(new, old);
  end if;
  if tg_op = 'INSERT' then
    if new.source_module is not null then
      raise exception 'רישום ממקור מודול (%.%) נכתב רק דרך פונקציית הרישום של אותו מודול', new.source_module, new.source_ref;
    end if;
    perform finance.assert_category_writable(new.kind, new.category);
    return new;
  end if;
  if old.source_module is not null then
    raise exception 'רישום שנוצר על ידי מודול (%) אינו ניתן לעריכה או מחיקה — תיקון נרשם כתנועת היפוך מאותו מודול', old.source_module;
  end if;
  if tg_op = 'UPDATE' and new.source_module is not null then
    raise exception 'לא ניתן להפוך רישום ידני לרישום ממקור מודול';
  end if;
  -- a legacy manual row whose category has since become module-owned or archived
  -- stays editable (fix its amount, its note); it just cannot MOVE into one
  if tg_op = 'UPDATE'
     and (new.category, new.kind) is distinct from (old.category, old.kind) then
    perform finance.assert_category_writable(new.kind, new.category);
  end if;
  return coalesce(new, old);
end; $$;

drop trigger if exists finance_entries_guard on finance.entries;
create trigger finance_entries_guard
  before insert or update or delete on finance.entries
  for each row execute function finance.entries_guard();

-- The same two rules on the PLAN side. Without this, `active = false` only ever
-- meant "no new manual ENTRY": a new finance.expected row could still be filed
-- under an archived category through the API, and would then post an entry
-- under it on fulfilment (record_payment runs behind the posting GUC, so the
-- entries guard never sees it). The UI never offered that — pickableCategories
-- lists active, non-module categories only — which is exactly why it needed to
-- be enforced in the database rather than left to the client.
--
-- Invoker rights, like entries_guard: the rules live in
-- finance.assert_category_writable(), which is already SECURITY DEFINER and so
-- can read the taxonomy for a caller who cannot.
create or replace function finance.expected_guard()
returns trigger language plpgsql as $$
declare
  -- NOT new.kind: that column is GENERATED STORED, and Postgres computes
  -- generated columns AFTER before-row triggers, so it is still null here. The
  -- mapping is therefore duplicated from the column's own expression below —
  -- pinned by an rls_matrix assertion, because if the two ever diverge this
  -- guard looks up a kind that matches no category and fails OPEN.
  -- NULL on DELETE, where `new` does not exist; only the DELETE branch runs then.
  v_kind text := case new.direction when 'in' then 'income' else 'expense' end;
begin
  -- A posting function is writing (quotes.plan_money_for_quote sets the GUC
  -- around its inserts). Keyed on the GUC and NOT on new.source_module: that
  -- column is client-writable — `grant insert on finance.expected` covers every
  -- column — so trusting it would let any finance.manage holder forge
  -- `source_module = 'quotes'` and file money under a derived-only category,
  -- the very thing entries_guard() makes impossible. It would also let them
  -- charge another module's drift badge and forge its "open the source" link.
  if finance.is_posting() then
    return coalesce(new, old);
  end if;
  -- A DELETE erases provenance just as effectively as re-tagging it, and it is
  -- the motion entries_guard() blocks on the ledger side. Without it a manager
  -- could delete a quotes-planned deposit — destroying the module's record of
  -- money it is owed AND silently clearing that expectation's overdue drift
  -- item, so the books stop reporting a problem that still exists. Cancelling
  -- is the supported way to retire one (status = 'cancelled'), which is what
  -- both the UI and quotes itself do; it keeps the row and its history.
  -- NOTE this branch runs BEFORE the owner bypass below, so not even the owner
  -- can delete a module-sourced expectation — deliberate, and the one place the
  -- owner is not exempt. The owner's power is to CORRECT the books, not to erase
  -- the fact that money was planned; cancelling records the same intent while
  -- leaving the audit trail (and finance.audit_log's snapshot) intact.
  if tg_op = 'DELETE' then
    if old.source_module is not null then
      raise exception 'צפי ממקור מודול (%) אינו ניתן למחיקה — יש לבטל אותו במקום זאת',
        old.source_module;
    end if;
    return old;
  end if;
  -- PROVENANCE IS MODULE-WRITTEN ONLY, the same rule entries_guard() enforces
  -- one screen up. Leaving it off the plan side left a laundering path into the
  -- ledger: finance.record_payment() copies the expectation's own source_module
  -- into the entry it posts, behind the GUC, so a finance.manage holder (manager,
  -- not owner) could insert an expectation tagged 'override' — the provenance
  -- PR C mints for owner-only corrections — fulfil it, and end up with a ledger
  -- row badged "תיקון בעלים" carrying their own note and amount. Worse, that row
  -- is then beyond repair: correction_target() unwraps 'expected:<uuid>' and
  -- casts split_part(...,2) to date, so the owner's own correction tool throws on
  -- exactly these rows. Nothing in the app inserts finance.expected at all (the
  -- only client write is ExpectedTab's status='cancelled'), so this costs no
  -- legitimate flow.
  if tg_op = 'INSERT' and new.source_module is not null then
    raise exception 'צפי ממקור מודול (%) נכתב רק דרך פונקציית הרישום של אותו מודול',
      new.source_module;
  end if;
  if tg_op = 'UPDATE' and new.source_module is distinct from old.source_module then
    raise exception 'לא ניתן לשנות את מקור הצפי';
  end if;
  -- No OPEN row may carry payment beyond its amount — whoever writes, owner
  -- included (this runs BEFORE the override exemption below, deliberately).
  -- record_payment CLOSES an overpaid row at the overpaid total, so open+
  -- overpaid is only reachable by editing amount below what was already
  -- collected, or re-opening an overpaid row without resetting it — and the
  -- state renders a negative "outstanding" in every place that derives one
  -- (open totals, the fulfil form's default, reconciliation's overdue math).
  if new.status = 'open' and new.paid_amount > new.amount then
    raise exception 'צפי פתוח לא יכול לשאת תשלום (%) הגבוה מסכומו (%) — יש לעדכן סכום וסטטוס יחד',
      new.paid_amount, new.amount;
  end if;
  -- H6 — MODULE-SOURCED ROWS ARE MODULE-OWNED (2026-08-12).
  -- The gap this closes: the early-return below let any finance.manage holder
  -- freely rewrite amount / due_date / reason / note / event_id / fulfilled_by /
  -- paid_amount on a QUOTES-created expectation, as long as they left the
  -- category alone — silently breaking the pairing with the signed quote, and
  -- (via fulfilled_by) letting them point an expectation at an arbitrary entry.
  --
  -- The owner is exempt by owner decision: quotes can get a deposit wrong and
  -- the owner must be able to correct it. Every such edit is recorded by
  -- finance.audit_log (21_finance_spine.sql §3c), so the power is auditable
  -- rather than absent. Managers may still move status — cancelling and
  -- fulfilling are the supported motions and are what the UI does.
  if tg_op = 'UPDATE' and old.source_module is not null then
    if core.has_permission('finance.override') then
      return new;                 -- owner override; the audit trigger records it
    end if;
    -- ALLOW-LIST, never a deny-list. The first version of this branch listed the
    -- ten columns it protected, and was already wrong on the day it was written:
    -- it missed `source_ref` — the quotes↔expectation pairing key. Because
    -- `grant ... on finance.expected` is table-wide with no column grants, this
    -- trigger is the ONLY gate, so a manager could repoint a quotes-planned
    -- deposit at another quote's ref: the UI's source links follow it, and when
    -- that other quote is signed, plan_money_for_quote's
    -- `on conflict (source_module, source_ref) do nothing` silently declines to
    -- plan it. Exactly the harm this guard exists to prevent.
    -- Naming what MAY change means a column added by a future migration is
    -- protected by default, and un-protecting one is a deliberate edit here.
    --   * `kind` MUST be excluded: it is GENERATED STORED, and Postgres computes
    --     generated columns AFTER before-row triggers, so new.kind is null here
    --     against a populated old.kind — comparing it would reject every update.
    --   * `updated_at` is excluded because same-timing triggers fire in name
    --     order (…_guard before …_touch), so the guard still sees whatever the
    --     client sent rather than the stamped value.
    if to_jsonb(new) - 'status' - 'kind' - 'updated_at'
       is distinct from
       to_jsonb(old) - 'status' - 'kind' - 'updated_at' then
      raise exception 'צפי ממקור מודול (%) — ניתן לעדכן רק את הסטטוס שלו', old.source_module;
    end if;
    -- ...and `status` alone is not a blank cheque. Marking a module expectation
    -- 'fulfilled' by hand, with no money recorded, reproduces exactly the defect
    -- partial payments was built to close — the row leaves the open list, the
    -- open-expected total, event_pnl and reconciliation's overdue check, with
    -- fulfilled_by null and no entry anywhere — just reached by a direct PATCH
    -- instead of through record_payment(). Fulfilment means money arrived, so it
    -- is allowed only once the money actually has. Cancelling stays free: it
    -- retires an expectation without claiming anything was paid.
    if new.status = 'fulfilled' and old.status <> 'fulfilled'
       and new.paid_amount < new.amount then
      raise exception 'צפי נסגר כ"שולם" רק דרך רישום תשלום — נרשמו % מתוך %',
        new.paid_amount, new.amount;
    end if;
    return new;
  end if;
  -- an UPDATE that leaves the category where it is has nothing to re-check:
  -- a legacy row whose category has since been archived stays editable
  if tg_op = 'UPDATE'
     and (new.category, new.direction) is not distinct from (old.category, old.direction) then
    return new;
  end if;
  -- Same two rules as the entries side, from the same function, so the taxonomy
  -- keeps owning them: archived → no new money, module-owned → module writes it.
  perform finance.assert_category_writable(v_kind, new.category);
  return new;
end; $$;

drop trigger if exists finance_expected_guard on finance.expected;
create trigger finance_expected_guard
  before insert or update or delete on finance.expected
  for each row execute function finance.expected_guard();

-- ---------------------------------------------------------------------
--  5) Retire the CHECK constraints; the table is the taxonomy now.
--     FKs are composite so they enforce kind-correctness too: an 'income'
--     row cannot claim an expense category. Added NOT VALID — the adopt step
--     above covers everything real, but a NOT VALID add never takes the
--     full-table lock a validating add would on a live prod ledger.
-- ---------------------------------------------------------------------
--     No ON UPDATE CASCADE on either FK: `key` is not client-updatable (see the
--     column grants below), so a slug can only change by deliberate migration —
--     and there it should fail loudly rather than silently re-file history.
--     Postgres also rejects ON UPDATE CASCADE outright on an FK containing a
--     generated column, which finance.expected's does.
--     drop-then-add (not a duplicate_object DO block) so re-running this file
--     converges on the definition here instead of keeping an older one.
alter table finance.entries drop constraint if exists finance_entries_category_check;

alter table finance.entries drop constraint if exists finance_entries_category_fk;
alter table finance.entries add constraint finance_entries_category_fk
  foreign key (kind, category) references finance.categories (kind, key) not valid;

-- finance.expected keys money by direction ('in'/'out'), not kind. A stored
-- generated column maps it, so the same composite FK applies and the category
-- can no longer disagree with the direction. (Verified on PG locally: a
-- generated column is usable as an FK referencing column, and an 'in' row
-- pointing at an expense category is rejected.)
alter table finance.expected add column if not exists kind text
  generated always as (case direction when 'in' then 'income' else 'expense' end) stored;

alter table finance.expected drop constraint if exists finance_expected_category_fk;
alter table finance.expected add constraint finance_expected_category_fk
  foreign key (kind, category) references finance.categories (kind, key) not valid;

-- Deletion protection comes free with the FKs above (NO ACTION): a category
-- with any entry or expectation cannot be deleted — archive it instead.
--
-- Both FKs are checked from the REFERENCING side whenever a category row is
-- deleted, which scans finance.entries / finance.expected. entries had only a
-- 2-value (kind) index and expected's generated `kind` had none, so that check
-- would seq-scan a growing ledger. The entries index also serves finance.report's
-- per-category aggregation.
create index if not exists finance_entries_category_idx  on finance.entries  (kind, category);
create index if not exists finance_expected_category_idx on finance.expected (kind, category);

-- ---------------------------------------------------------------------
--  6) RLS + grants.
--     Anyone who can see finance reads the taxonomy (the entries form needs
--     it); only finance.categories writes. Column-level grants are the real
--     guard on owned_by_module: module ownership is declared by the module
--     in this file, never by the admin UI, and `kind`/`key` are immutable
--     after creation because renaming a slug would silently re-file history.
-- ---------------------------------------------------------------------
alter table finance.categories enable row level security;

revoke all on finance.categories from anon, authenticated;
grant select on finance.categories to authenticated;
grant insert (kind, key, label_he, label_ar, active, sort) on finance.categories to authenticated;
grant update (label_he, label_ar, active, sort)            on finance.categories to authenticated;
grant delete on finance.categories to authenticated;

drop policy if exists "finance_categories_read"  on finance.categories;
drop policy if exists "finance_categories_write" on finance.categories;

-- (select …) wrapper = one InitPlan eval per statement, not per row (MODULE-TEMPLATE.md §1)
create policy "finance_categories_read" on finance.categories for select to authenticated
  using ((select core.has_permission('finance.view')));
create policy "finance_categories_write" on finance.categories for all to authenticated
  using ((select core.has_permission('finance.categories')))
  with check ((select core.has_permission('finance.categories')));

-- ---------------------------------------------------------------------
--  SEED DATA — permission (idempotent)
--  Owner-only, deliberately tighter than pos.menu (owner+manager): editing
--  the taxonomy reshapes every historical report, not just tomorrow's prices.
-- ---------------------------------------------------------------------
insert into core.permissions (key, module, action, label) values
  ('finance.categories', 'finance', 'categories', 'עריכת קטגוריות הכנסה והוצאה')
on conflict (key) do nothing;

insert into core.role_permissions (role_id, permission_id)
select r.id, p.id from core.roles r, core.permissions p
where r.key = 'owner' and p.key = 'finance.categories'
on conflict do nothing;

-- =====================================================================
-- schema/55_finance_reconciliation.sql
-- =====================================================================
-- =====================================================================
--  55_finance_reconciliation.sql — "are the books aligned?" (PR B of the
--  finance books-integrity initiative).
--
--  The first write of a POS day to the books is a deliberate manual act
--  (pos.close_day). If nobody presses it, the revenue simply is not in the
--  books and NOTHING says so. That already happened in production: the first
--  week of July 2026 was never posted and was found by hand during the POS
--  parity trial. This file makes that state visible instead of silent.
--
--  Four checks, all computed live (never a stored/dismissible flag — an
--  alert you can dismiss is an alert that lies):
--    1. unposted_day    — a day with real money that was never written
--    2. recompute_drift — a booked day whose recomputation differs from the
--                         books, i.e. the auto re-post (48) failed or was bypassed
--    3. overdue_expected— finance.expected still open past its due_date
--    4. pinned          — (PR C) a day the owner froze. Listed so the freeze
--                         stays visible; 'low' while it costs nothing,
--                         'medium' once money starts piling up outside it.
--
--  Each item carries the action that resolves it, so the UI never has to
--  encode "what do I do about this".
--
--  PERFORMANCE NOTE (measured, /simplify 2026-08-03): the first cut of this
--  file asked the question one day at a time — a per-day function call inside
--  a lateral, plus pos.day_is_posted() in a WHERE that the planner pushed down
--  into the union arms so it ran once per BILL rather than once per day. On 90
--  days of realistic volume that was 3,602 day_is_posted() calls and ~718ms per
--  request, on the hot path of a launcher badge. Everything below is therefore
--  SET-BASED: three grouped passes over the POS sources, one grouped pass over
--  the booked entries, joined. Same answers, ~45ms.
--
--  Re-runnable; apply after 54. Plan: docs/plans/finance-books-integrity.md
-- =====================================================================

-- ---------------------------------------------------------------------
--  1) The four legs a day WOULD post, computed without writing anything.
--
--     Lifted out of pos.post_day (47) so the two can never disagree: post_day
--     now consumes this, which keeps the leg definitions and the two-source
--     legacy revenue read authored in one place.
--
--     INTERNAL: security definer with NO permission check, revoked from every
--     client role — exactly like pos.post_day itself. It must be callable both
--     by the auto re-post trigger (which runs as whichever staff member edited
--     an expense) and by the reconciliation report (which runs for a finance
--     reader who may hold no POS permissions at all), so gating it on either
--     module's permission would break one of the two callers. The gate lives on
--     the public entry points. Deviation from the plan's standing rule
--     ("invoker, or definer WITH a has_permission check") recorded there.
--
--     Single-day shape, for post_day. The reconciliation report deliberately
--     does NOT call this per day — see the performance note above.
-- ---------------------------------------------------------------------
create or replace function pos.day_expected_legs(p_date date)
returns table (leg text, kind text, category text, amount numeric)
language plpgsql stable security definer set search_path = pos, finance, core as $$
declare
  v_cash numeric; v_card numeric; v_food numeric; v_labor numeric;
begin
  -- Revenue for the day, net of tips, from BOTH payment sources:
  --   * new bills record pos_payments rows — sum (amount − tip_part) by method,
  --     attributed to the day the payment was TAKEN (a deposit counts when taken).
  --   * LEGACY bills (closed before split-payments shipped) have NO payment rows;
  --     their money lives only on the bill. Fall back to the pre-PR-C grammar:
  --     card = least(card_paid, grand_total), cash = the rest of grand_total —
  --     which nets tips out at the grand-total level and reproduces the numbers
  --     those days were originally posted with. Without this second source,
  --     re-posting any historical day recomputes its revenue as ~0 and the
  --     auto re-post (48) wipes it from the books on the next expense edit.
  select coalesce(sum(p.amount - p.tip_part) filter (where p.method = 'cash'), 0),
         coalesce(sum(p.amount - p.tip_part) filter (where p.method = 'card'), 0)
    into v_cash, v_card
  from pos.pos_payments p
  where (p.taken_at at time zone 'Asia/Jerusalem')::date = p_date;

  select v_cash + coalesce(sum(b.grand_total - least(b.card_paid, b.grand_total)), 0),
         v_card + coalesce(sum(least(b.card_paid, b.grand_total)), 0)
    into v_cash, v_card
  from pos.pos_bills b
  where b.status = 'paid'
    and (b.paid_at at time zone 'Asia/Jerusalem')::date = p_date
    and not exists (select 1 from pos.pos_payments p where p.bill_id = b.id);

  select coalesce(sum(e.amount) filter (where e.kind = 'food'), 0),
         coalesce(sum(e.amount) filter (where e.kind = 'labor'), 0)
    into v_food, v_labor
  from pos.pos_expenses e where e.business_date = p_date;

  return query select * from (values
    ('cash',  'income',  'pos',       v_cash),
    ('card',  'income',  'pos',       v_card),
    ('food',  'expense', 'pos_food',  v_food),
    ('labor', 'expense', 'pos_labor', v_labor)
  ) as t(leg, kind, category, amount);
end; $$;

revoke all on function pos.day_expected_legs(date) from public;

-- The READER half of the source_ref grammar whose writer half is
-- pos.day_ref_prefix() (48): 'pos:<date>:<leg>[:r<n>]' — segment 3 is the leg.
-- Declared next to its counterpart's contract so the format has exactly two
-- named sites instead of a literal re-spelled at every comparison.
create or replace function pos.day_ref_leg(p_ref text)
returns text language sql immutable as $$ select split_part(p_ref, ':', 3); $$;
-- Pure string function over the caller's own argument, so a PUBLIC grant leaks
-- nothing — revoked anyway to match its writer half (day_ref_prefix, 48) and the
-- standing rule for this initiative. Every exception to that rule is one more
-- judgement call at the next review; the repo has shipped this bug twice.
revoke all on function pos.day_ref_leg(text) from public;

-- ---------------------------------------------------------------------
--  2) post_day now consumes the extracted computation instead of carrying
--     its own copy. Behaviour is unchanged — same legs, same order, same
--     source_ref grammar — which matters because pos.day_is_posted() and the
--     auto re-post both match against that grammar and would stop matching
--     history if it drifted by a single character.
--
--     Authored HERE and only here: 47_pos_payments.sql used to carry a copy,
--     which a re-run of that file would restore — silently reinstating a
--     post_day with no pinned-day refusal.
-- ---------------------------------------------------------------------
create or replace function pos.post_day(p_date date)
returns jsonb language plpgsql security definer
set search_path = pos, finance, core as $$
declare
  leg record;
  posted jsonb := '[]'::jsonb;
  amounts jsonb := '{}'::jsonb;   -- the cash/card/food/labor summary the close-day screen reads
  v_current numeric; v_n int; v_delta numeric; v_ref text; v_entry uuid;
begin
  -- A pinned day holds an owner correction (PR C). Refusing here rather than in
  -- pos.close_day() means every caller — the manual close, the reconciliation
  -- tab's fix button, anything added later — inherits the protection by
  -- default. The trigger path never reaches this: pos.repost_if_posted() (48)
  -- checks the pin first and skips silently, because it runs inside someone
  -- else's expense edit and must not abort it.
  if pos.day_is_pinned(p_date) then
    raise exception 'היום % נעול לאחר תיקון של הבעלים — יש לבטל את הנעילה לפני רישום מחדש', to_char(p_date, 'DD.MM.YYYY');
  end if;

  perform set_config('levyam.finance_posting', 'on', true);
  for leg in select * from pos.day_expected_legs(p_date)
  loop
    -- built from the legs themselves, so a fifth leg would appear automatically
    amounts := amounts || jsonb_build_object(leg.leg, leg.amount);

    v_ref := pos.day_ref_prefix(p_date) || leg.leg;
    select coalesce(sum(amount), 0), count(*) into v_current, v_n
    from finance.entries
    where source_module = 'pos'
      and (source_ref = v_ref or source_ref like v_ref || ':r%');

    v_delta := leg.amount - v_current;
    if v_delta = 0 then continue; end if;

    insert into finance.entries
      (kind, category, amount, payment_method, entry_date, note, source_module, source_ref)
    values (
      leg.kind, leg.category, v_delta,
      case leg.leg when 'cash' then 'cash' when 'card' then 'grow' else null end,
      p_date,
      case when v_n = 0 then 'סגירת יום ' || to_char(p_date, 'DD.MM')
           else 'תיקון סגירת יום ' || to_char(p_date, 'DD.MM') end,
      'pos',
      case when v_n = 0 then v_ref else v_ref || ':r' || (v_n + 1) end
    )
    returning id into v_entry;

    posted = posted || jsonb_build_object(
      'leg', leg.leg, 'amount', v_delta, 'entry_id', v_entry,
      'correction', v_n > 0);
  end loop;
  perform set_config('levyam.finance_posting', '', true);

  return jsonb_build_object('date', p_date, 'posted', posted) || amounts;
end; $$;

-- post_day is internal: no role may call it directly. The revoke lives with the
-- definition, which is this file — 47's grants block notes why it moved.
revoke all on function pos.post_day(date) from public, anon, authenticated;

-- ---------------------------------------------------------------------
--  3) The drift items, as ROWS.
--
--     Internal (no permission check, revoked from clients) so the two public
--     entry points below can share it: reconciliation() aggregates it to
--     jsonb, reconciliation_counts() counts it without ever building a payload.
--     That is what makes the badge query genuinely cheap rather than "the full
--     report with its result thrown away".
-- ---------------------------------------------------------------------
--     `severity` is a real output column, not something the count has to dig
--     back out of the jsonb: pinned days are listed but must NOT light the
--     badge (a pin is a deliberate state, not a problem, and a badge that
--     never clears is one nobody reads). reconciliation_counts() filters on it.
--     `modules` names who OWNS each item, so the launcher can badge that tile.
-- ---------------------------------------------------------------------
-- DROP first, not just `create or replace`: this function's OUT parameters
-- have changed twice now (severity, then modules), and Postgres refuses to
-- replace a function whose result row type differs — 42P13. Without this the
-- file applies cleanly to a fresh database and FAILS on every existing one,
-- which is the only place it actually matters. Nothing depends on it in the
-- catalog (string-bodied functions record no dependency), and the two callers
-- are recreated below in the same file.
drop function if exists finance.reconciliation_items(date);

create function finance.reconciliation_items(p_since date)
returns table (sort_key text, severity text, modules text[], item jsonb)
language sql stable security definer set search_path = finance, pos, core as $$
  with
  -- sargable bounds: compare the raw timestamp against Jerusalem midnight so
  -- the existing timestamptz indexes are usable (an `(x at time zone …)::date`
  -- predicate is an expression over the column and can never be)
  bounds as (select (p_since::timestamp at time zone 'Asia/Jerusalem') as from_ts),
  pay as (
    select (p.taken_at at time zone 'Asia/Jerusalem')::date as d,
           coalesce(sum(p.amount - p.tip_part) filter (where p.method = 'cash'), 0) as cash,
           coalesce(sum(p.amount - p.tip_part) filter (where p.method = 'card'), 0) as card
    from pos.pos_payments p, bounds where p.taken_at >= bounds.from_ts group by 1
  ),
  legacy as (
    select (b.paid_at at time zone 'Asia/Jerusalem')::date as d,
           coalesce(sum(b.grand_total - least(b.card_paid, b.grand_total)), 0) as cash,
           coalesce(sum(least(b.card_paid, b.grand_total)), 0) as card
    from pos.pos_bills b, bounds
    where b.status = 'paid' and b.paid_at >= bounds.from_ts
      and not exists (select 1 from pos.pos_payments p where p.bill_id = b.id)
    group by 1
  ),
  spend as (
    select e.business_date as d,
           coalesce(sum(e.amount) filter (where e.kind = 'food'), 0) as food,
           coalesce(sum(e.amount) filter (where e.kind = 'labor'), 0) as labor
    from pos.pos_expenses e where e.business_date >= p_since group by 1
  ),
  -- what the books already hold per day and leg, in one pass (no per-day
  -- correlated subquery, no LIKE on source_ref — the day comes from entry_date)
  booked as (
    select entry_date as d, pos.day_ref_leg(source_ref) as leg, sum(amount) as amt
    from finance.entries
    where source_module = 'pos' and entry_date >= p_since
      -- ONLY day-close postings. source_module='pos' is not sufficient: a
      -- finance.expected row carrying source_module='pos' would be fulfilled by
      -- record_payment() as 'expected:<uuid>', which parses to an empty leg,
      -- adds its date to posted_days, and turns a genuinely unposted day into a
      -- bogus four-leg drift item. Unreachable today (only quotes writes
      -- expectations) — pinned here so it stays that way.
      and source_ref like pos.day_ref_prefix(entry_date) || '%'
    group by 1, 2
  ),
  all_days as (
    select d from pay union select d from legacy
    union select d from spend union select d from booked
  ),
  expected as (
    select a.d,
           coalesce(pay.cash, 0) + coalesce(legacy.cash, 0) as cash,
           coalesce(pay.card, 0) + coalesce(legacy.card, 0) as card,
           coalesce(spend.food, 0)  as food,
           coalesce(spend.labor, 0) as labor
    from all_days a
    left join pay    on pay.d = a.d
    left join legacy on legacy.d = a.d
    left join spend  on spend.d = a.d
  ),
  posted_days as (select distinct d from booked),
  -- Per-leg comparison for EVERY day in the window, booked or not. It is
  -- deliberately not restricted to booked days: check 4 needs the deltas of a
  -- day that is pinned but was never posted, where `booked` holds nothing and
  -- the delta is therefore the day's entire takings. Check 2 applies the
  -- "booked" restriction itself.
  leg_delta as (
    select e.d, l.leg,
           (case l.leg when 'cash' then e.cash when 'card' then e.card
                       when 'food' then e.food else e.labor end)
           - coalesce(b.amt, 0) as delta
    from expected e
    cross join (values ('cash'), ('card'), ('food'), ('labor')) as l(leg)
    left join booked b on b.d = e.d and b.leg = l.leg
  ),
  -- rolled up per day: read by check 2 (unpinned ⇒ drift) and by check 4
  -- (pinned ⇒ how far the owner's correction currently holds the day apart)
  day_drift as (
    select ld.d,
           jsonb_agg(jsonb_build_object('leg', ld.leg, 'delta', ld.delta))
             filter (where ld.delta <> 0) as legs,
           -- MAGNITUDE: how much money is in the wrong place, summed over the
           -- legs. Not a net and not a P&L — a signed sum would add revenue
           -- legs (cash/card) to cost legs (food/labor), which carry the same
           -- sign here but the opposite meaning, and would report a drift of
           -- +100 cash / -100 card as "0", i.e. nothing wrong. The per-leg
           -- breakdown next to it in the UI carries the direction.
           coalesce(sum(abs(ld.delta)), 0) as total
    from leg_delta ld group by ld.d
  )
  -- 1) days with real money that were never written to the books
  select 'a:' || e.d, 'high', array['pos'], jsonb_build_object(
           'type', 'unposted_day', 'severity', 'high', 'business_date', e.d,
           'cash', e.cash, 'card', e.card, 'food', e.food, 'labor', e.labor,
           'revenue', e.cash + e.card, 'fix', 'post_day')
  from expected e
  where not exists (select 1 from posted_days pd where pd.d = e.d)
    -- TODAY IS NOT LATE. Posting a day is the deliberate end-of-service act, so
    -- the day currently being served has not failed to be posted — it simply is
    -- not over. Without this bound the first paid bill of every service lit both
    -- launcher badges red and the banner, and offered a one-click "post to
    -- books" that would have written a PARTIAL day into the ledger and left the
    -- rest of the service to arrive as re-post deltas. The alarm has to mean
    -- something, or it gets ignored on the day it is real.
    and e.d < (now() at time zone 'Asia/Jerusalem')::date
    -- a day whose money all nets to zero is not "unposted", it is empty
    and (e.cash + e.card + e.food + e.labor) <> 0
    -- ...and a PINNED day is not "unposted" either, it is frozen. Reporting it
    -- here would offer a "post to books" button that pos.post_day() refuses by
    -- design: the fix could never succeed, the item could never clear, and both
    -- launcher badges would stay lit forever. Check 4 reports it instead.
    and not exists (select 1 from pos.day_pins p where p.business_date = e.d)

  union all
  -- 2) a BOOKED day that no longer matches its recomputation. Should always be
  --    empty: the auto re-post (48) writes the correcting delta on every change.
  --    A non-zero here means that trigger failed or was bypassed.
  --    PINNED days are excluded and reported by branch 4 instead: on a pinned
  --    day the books are SUPPOSED to differ from the recomputation — that is
  --    what the owner's correction did — so listing it here would offer a "post
  --    to books" button that un-does the very correction the pin protects.
  select 'b:' || d.d, 'high', array['pos'], jsonb_build_object(
           'type', 'recompute_drift', 'severity', 'high', 'business_date', d.d,
           'legs', d.legs, 'total_delta', d.total, 'fix', 'post_day')
  from day_drift d
  -- non-null iff at least one leg drifted — the direct signal. Keyed on the
  -- legs and not on the total on purpose: the legs are what "drifted" MEANS,
  -- so this check cannot be broken by a later change to how `total` is rolled
  -- up (a signed one used to report +100 cash / −100 card as "0")
  where d.legs is not null
    -- BOOKED days only — leg_delta now spans every day, so an unposted day would
    -- otherwise surface here as well as in check 1
    and exists (select 1 from posted_days pd where pd.d = d.d)
    and not exists (select 1 from pos.day_pins p where p.business_date = d.d)

  union all
  -- 3) money that should have moved and did not
  select 'c:' || to_char(x.due_date, 'YYYY-MM-DD') || ':' || x.id,
         case when x.due_date < current_date - 30 then 'high' else 'medium' end,
         -- the module that CREATED this expectation owns it: a deposit from a
         -- signed quote is the quotes module's problem to chase, even though
         -- the payment itself is recorded in finance. Guarded by core.modules
         -- so a retired or misspelled provenance can never badge a tile that
         -- does not exist; a hand-created expectation belongs to nobody but
         -- finance and yields an empty array.
         case when x.source_module is not null and x.source_module <> 'finance'
                   and exists (select 1 from core.modules m where m.key = x.source_module)
              then array[x.source_module] else '{}'::text[] end,
         jsonb_build_object(
           'type', 'overdue_expected',
           'severity', case when x.due_date < current_date - 30 then 'high' else 'medium' end,
           'expected_id', x.id, 'direction', x.direction, 'category', x.category,
           -- what is STILL OWED, not the original figure: a part-paid deposit is
           -- still overdue, but chasing it for the full amount would be wrong.
           -- `amount_total`/`amount_paid` ride along for API consumers; the
           -- ReconcileTab renders `amount` only, and DriftItem deliberately
           -- declares just the fields it uses, so they are not in the TS type.
           'amount', x.amount - x.paid_amount,
           'amount_total', x.amount, 'amount_paid', x.paid_amount,
           'due_date', x.due_date, 'reason', x.reason,
           'days_overdue', current_date - x.due_date, 'fix', 'record_payment',
           -- provenance travels with the item so the UI can link to the thing
           -- that CAUSED it (the signed quote behind an overdue deposit),
           -- rather than only to the place where it gets paid
           'source_module', x.source_module, 'source_ref', x.source_ref)
  from finance.expected x
  where x.status = 'open' and x.due_date is not null and x.due_date < current_date
    -- Nothing owed ⇒ not overdue. An open row can legitimately carry a zero
    -- remainder (a fulfilled row re-opened status-only keeps paid_amount =
    -- amount), and listing it here is unclearable through its own fix:
    -- record_payment rejects amount <= 0 and demands an overpay reason above it.
    and x.amount - x.paid_amount > 0

  union all
  -- 4) every pinned day, always (PR C). A pin freezes the WHOLE day: POS has
  --    stopped writing it to the books entirely, so anything entered on that
  --    day afterwards — a food cost, a late payment — never lands. Listed even
  --    when nothing has accumulated yet, because the freeze itself is the live
  --    invisible state and a day pinned months ago must not quietly become
  --    permanent.
  --
  --    Severity is therefore NOT constant. 'low' while the books still match
  --    the recomputation (the pin is costing nothing, so it must not light a
  --    badge that then never clears); 'medium' the moment real money starts
  --    piling up outside the books, which is a genuine problem again. A day
  --    pinned before it was ever posted lands here too, and its delta is the
  --    day's whole takings — hence leg_delta spanning unbooked days as well.
  --
  --    Deliberately NOT bounded by p_since — same reasoning as open
  --    expectations. There are a handful of pins ever, and one made last year
  --    is exactly the one worth remembering. `legs` is therefore best-effort:
  --    non-null only for pins inside the scanned window, null outside it.
  select 'd:' || p.business_date,
         case when d.legs is null then 'low' else 'medium' end,
         array['pos'],
         jsonb_build_object(
           'type', 'pinned',
           'severity', case when d.legs is null then 'low' else 'medium' end,
           'business_date', p.business_date,
           'reason', p.reason, 'pinned_at', p.pinned_at,
           'legs', d.legs, 'total_delta', coalesce(d.total, 0), 'fix', 'unpin')
  from pos.day_pins p
  left join day_drift d on d.d = p.business_date;
$$;

revoke all on function finance.reconciliation_items(date) from public;

-- ---------------------------------------------------------------------
--  4) The two public entry points.
--
--     SECURITY DEFINER with an explicit finance.view check — a deliberate
--     departure from finance.report()/event_pnl(), which are invoker-rights.
--     Those read only finance.entries, which every finance.view holder can
--     already see. These must read pos.pos_payments / pos_bills / pos_expenses
--     to know whether a day's money exists at all, and under invoker rights a
--     finance reader without POS permissions would see zero POS rows and be
--     told the books are perfectly aligned — the single worst answer this
--     function could give. So they read with definer rights and gate explicitly
--     on the permission that should govern them.
--
--     p_since bounds the POS scan (the ledger only grows); open expectations
--     are never bounded — an overdue deposit from last year is still overdue.
-- ---------------------------------------------------------------------
create or replace function finance.reconciliation(p_since date default null)
returns jsonb language plpgsql stable security definer
set search_path = finance, pos, core as $$
declare
  v_since date := coalesce(p_since, current_date - 90);
  v_items jsonb;
  v_count int;
begin
  if not core.has_permission('finance.view') then
    raise exception 'permission denied';
  end if;
  -- `count` is the ACTIONABLE count (what the badges show), not items length:
  -- pinned days are listed but are not a problem to be fixed. The UI decides
  -- "all clear" from items being empty, never from count.
  select coalesce(jsonb_agg(item order by sort_key), '[]'::jsonb),
         count(*) filter (where severity <> 'low')
    into v_items, v_count from finance.reconciliation_items(v_since);
  -- v_count is the same number reconciliation_counts() reports under 'finance'
  return jsonb_build_object(
    'since', v_since, 'generated_at', now(),
    'count', v_count, 'items', v_items);
end; $$;

-- Genuinely count-only: shares the item query but never builds the payload.
--
-- Returns a MAP of module key → count, not a single number, so the launcher can
-- badge whichever tile owns the problem. Every item names the module
-- responsible for it (reconciliation_items.modules): an unposted day is POS's,
-- an overdue deposit from a signed quote is the quotes module's to chase. The
-- 'finance' entry is always the full actionable total — the books are finance's
-- business whoever caused the drift.
--
-- The shell must not have to know which modules exist (ARCHITECTURE.md), so the
-- DATA decides which tiles light up: a future module that posts to finance gets
-- a badge by writing its own provenance, with no shell change at all.
--
-- Counts what needs ACTION — pinned days that cost nothing (severity 'low') are
-- excluded, or the badge would sit permanently lit on a state the owner chose.
drop function if exists finance.reconciliation_count(date);

create or replace function finance.reconciliation_counts(p_since date default null)
returns jsonb language plpgsql stable security definer
set search_path = finance, pos, core as $$
declare
  v_since date := coalesce(p_since, current_date - 90);
  v_out jsonb;
begin
  if not core.has_permission('finance.view') then
    raise exception 'permission denied';
  end if;
  -- materialized: referenced twice below, and the scan must happen once
  with it as materialized (
    select modules from finance.reconciliation_items(v_since) where severity <> 'low'
  ),
  per_module as (
    select m as key, count(*) as n
    from it cross join lateral unnest(it.modules) as m
    group by m
  )
  select coalesce((select jsonb_object_agg(key, n) from per_module), '{}'::jsonb)
         || jsonb_build_object('finance', (select count(*) from it))
    into v_out;
  return v_out;
end; $$;

-- revoking from `authenticated` alone leaves the implicit PUBLIC grant in place
revoke all on function finance.reconciliation(date) from public;
revoke all on function finance.reconciliation_counts(date) from public;
grant execute on function finance.reconciliation(date) to authenticated;
grant execute on function finance.reconciliation_counts(date) to authenticated;

-- =====================================================================
-- schema/56_finance_override.sql
-- =====================================================================
-- =====================================================================
--  56_finance_override.sql — the owner's last word (PR C of the finance
--  books-integrity initiative).
--
--  Or's brief: "ability to override everything by the owner". Today the
--  opposite is true — finance.entries_guard() blocks every client edit and
--  delete of a row carrying provenance, for everyone including the owner, and
--  that guard is a deliberate architecture invariant (ARCHITECTURE.md §7.4).
--  When reality and a module disagree (a cash count that will not match, a POS
--  day that cannot be recomputed correctly), there is currently no way out.
--
--  This file gives the owner the last word WITHOUT weakening the invariant:
--  the correction is ADDITIVE. The original posting is never touched, never
--  hidden, and stays exactly as the module wrote it; a second row carrying
--  source_module = 'override' moves the total to whatever the owner says. Both
--  rows are visible in the ledger, so the books explain themselves.
--
--  The delta is computed HERE, from what the books actually hold, never sent
--  by the client — same stance as pos.post_day(). The owner states the correct
--  TOTAL; the server works out what to add.
--
--  Pinning is SEPARATE and deliberate (pos.day_pins, 48). The plan expected a
--  correction to imply a pin; testing showed it must not — an additive
--  correction is already immune to the auto re-post, while a pin freezes the
--  whole day and would swallow every cost entered afterwards. See §4 below.
--
--  Re-runnable; apply after 55. Plan: docs/plans/finance-books-integrity.md
-- =====================================================================

-- ---------------------------------------------------------------------
--  1) The override source_ref grammar: 'override:<target>:c<n>'
--
--     <target> is what is being corrected, and is itself one of:
--       'pos:<date>:<leg>'  — a POS day leg (the SAME string pos.post_day
--                             writes, so the two agree by construction)
--       'entry:<uuid>'      — any other single entry
--
--     <n> makes repeat corrections distinct, which the posting unique index
--     on (source_module, source_ref, kind, category) requires — the same
--     device post_day uses for its ':r<n>' corrections.
--
--     The reader below is the counterpart to that format, declared next to
--     it: correcting a correction must resolve back to the ORIGINAL target,
--     never nest. <target> contains colons of its own, so this strips the
--     wrapper rather than splitting on ':'.
-- ---------------------------------------------------------------------
create or replace function finance.override_ref_target(p_ref text)
returns text language sql immutable as $$
  select regexp_replace(regexp_replace(p_ref, '^override:', ''), ':c[0-9]+$', '');
$$;
-- Pure string function over the caller's own argument — revoked to match the
-- standing rule for this initiative rather than because it leaks anything.
revoke all on function finance.override_ref_target(text) from public;

-- ---------------------------------------------------------------------
--  2) What does correcting THIS entry actually mean?
--
--     Resolves the row the owner clicked to its correction target, and to the
--     total the books currently hold for that target — which is emphatically
--     not "the amount on that row":
--
--       * a POS leg is the sum of its original posting, every ':r<n>'
--         auto-correction the re-post has written since, and every override
--         already applied to it. Correcting only the one row the owner
--         happened to click would be undone by the next re-post.
--       * a correction row resolves to whatever IT corrects, so a second
--         override adjusts the same target instead of stacking a new one.
--
--     INTERNAL: security definer, no permission check, revoked from every
--     client — the two callers below gate themselves. It reads the whole
--     ledger to total a target, so it must never be client-callable.
-- ---------------------------------------------------------------------
create or replace function finance.correction_target(p_entry uuid)
returns table (target text, kind text, category text, entry_date date,
               event_id uuid, current_total numeric, pos_date date)
language plpgsql stable security definer set search_path = finance, pos, core as $$
declare
  e        finance.entries%rowtype;
  anchor   finance.entries%rowtype;
  v_target text;
  v_pos    date;
begin
  select * into e from finance.entries where id = p_entry;
  if not found then
    raise exception 'לא נמצאה תנועה לתיקון';
  end if;

  if e.source_module = 'override' then
    v_target := finance.override_ref_target(e.source_ref);
  elsif e.source_module = 'pos'
        and e.source_ref like pos.day_ref_prefix(e.entry_date) || '%' then
    v_target := pos.day_ref_prefix(e.entry_date) || pos.day_ref_leg(e.source_ref);
  else
    v_target := 'entry:' || e.id;
  end if;

  -- The anchor supplies kind/category/date/event: a correction must land in the
  -- same bucket and the same reporting period as the number it corrects, or the
  -- original month stays wrong and only the lifetime total comes out right.
  if v_target like 'entry:%' then
    select * into anchor from finance.entries
    where id = substring(v_target from 7)::uuid;
  else
    v_pos := split_part(v_target, ':', 2)::date;
    select * into anchor from finance.entries
    where source_module = 'pos' and source_ref = v_target;
  end if;
  if not found then
    raise exception 'לא נמצאה התנועה המקורית (%) לתיקון', v_target;
  end if;

  return query
  select v_target, anchor.kind, anchor.category, anchor.entry_date, anchor.event_id,
         coalesce((
           select sum(x.amount) from finance.entries x
           where -- the target's own postings: one row for an entry target, the
                 -- whole leg incl. ':r<n>' re-post corrections for a POS target
                 (v_target like 'entry:%' and x.id = anchor.id)
              or (v_target not like 'entry:%' and x.source_module = 'pos'
                  and (x.source_ref = v_target or x.source_ref like v_target || ':r%'))
              -- plus every override already applied to it
              or (x.source_module = 'override'
                  and x.source_ref like 'override:' || v_target || ':c%')
         ), 0),
         v_pos;
end; $$;

revoke all on function finance.correction_target(uuid) from public;

-- ---------------------------------------------------------------------
--  3) Preview — what the correction form needs before the owner types.
--     The client must not compute the current total itself: for a POS leg it
--     is spread over rows the ledger page has not necessarily loaded.
-- ---------------------------------------------------------------------
create or replace function finance.correction_preview(p_entry uuid)
returns jsonb language plpgsql stable security definer
set search_path = finance, pos, core as $$
declare t record;
begin
  if not core.has_permission('finance.override') then
    raise exception 'permission denied';
  end if;
  select * into t from finance.correction_target(p_entry);
  return jsonb_build_object(
    'target', t.target, 'kind', t.kind, 'category', t.category,
    'entry_date', t.entry_date, 'current_total', t.current_total,
    -- which POS day the target belongs to, if any. Deliberately NOT a
    -- pinned/frozen flag: §4 dropped the auto-pin, so posting a correction
    -- freezes nothing and the form has no such warning to make. Pinning is its
    -- own explicit action on the Reconcile tab.
    'pos_date', t.pos_date);
end; $$;

-- ---------------------------------------------------------------------
--  4) Post the correction.
--
--     SECURITY DEFINER by necessity: it writes a row carrying provenance, so
--     it must set the posting GUC that finance.entries_guard() checks. It
--     therefore gates on finance.override on entry, and the PUBLIC execute
--     grant is revoked explicitly below — revoking from `authenticated` alone
--     leaves PUBLIC in place, the escalation shape this repo has shipped twice.
-- ---------------------------------------------------------------------
create or replace function finance.post_correction(
  p_entry  uuid,
  p_amount numeric,        -- the CORRECT TOTAL for the target, not a delta
  p_reason text
) returns jsonb
language plpgsql security definer set search_path = finance, pos, core as $$
declare
  t        record;
  v_reason text := btrim(coalesce(p_reason, ''));
  v_delta  numeric;
  v_n      int;
  v_ref    text;
  v_entry  uuid;
begin
  if not core.has_permission('finance.override') then
    raise exception 'permission denied';
  end if;
  -- An override with no stated reason is an unauditable number. The whole
  -- justification for allowing it at all is that it stays explainable.
  if v_reason = '' then
    raise exception 'תיקון חייב לכלול סיבה';
  end if;
  if p_amount is null or p_amount < 0 then
    raise exception 'סכום התיקון חייב להיות אפס או יותר';
  end if;

  select * into t from finance.correction_target(p_entry);

  v_delta := p_amount - t.current_total;
  if v_delta = 0 then
    raise exception 'הסכום כבר %, אין מה לתקן', t.current_total;
  end if;

  select count(*) into v_n from finance.entries
  where source_module = 'override'
    and source_ref like 'override:' || t.target || ':c%';
  v_ref := 'override:' || t.target || ':c' || (v_n + 1);

  perform set_config('levyam.finance_posting', 'on', true);
  insert into finance.entries
    (kind, category, amount, payment_method, entry_date, note, source_module, source_ref, event_id)
  values (
    t.kind, t.category, v_delta,
    null,                 -- a correction moves the books, not a drawer
    t.entry_date,         -- same period as the number it corrects
    'תיקון בעלים: ' || v_reason,
    'override', v_ref, t.event_id
  )
  returning id into v_entry;
  perform set_config('levyam.finance_posting', '', true);

  -- NO automatic pin. The plan specified one here, on the premise that the
  -- auto re-post would otherwise overwrite the correction — that premise is
  -- false for an ADDITIVE correction, and the difference was measured, not
  -- assumed (see the deviation note in the plan's §3):
  --
  --   pos.post_day() computes a leg's current value from `source_module = 'pos'`
  --   rows only. An override row is invisible to it, so re-posting writes the
  --   pos-side delta and leaves the correction standing. A day corrected to 150,
  --   then given another ₪100 of takings, re-posts to 300 pos + (−50) = 250 —
  --   which is the right answer: the correction records a known discrepancy,
  --   not a permanent ceiling.
  --
  -- Auto-pinning would have been strictly harmful: a pin freezes the WHOLE day,
  -- so every food cost, labour cost and late payment entered afterwards would
  -- silently never reach the books. Pinning stays an explicit owner action for
  -- when freezing is the actual intent (a closed period, a disputed day).

  return jsonb_build_object(
    'entry_id', v_entry, 'target', t.target,
    'previous_total', t.current_total, 'new_total', p_amount, 'delta', v_delta,
    'pos_date', t.pos_date);
end; $$;

revoke all on function finance.correction_preview(uuid)            from public;
revoke all on function finance.post_correction(uuid, numeric, text) from public;
grant execute on function finance.correction_preview(uuid)            to authenticated;
grant execute on function finance.post_correction(uuid, numeric, text) to authenticated;

-- ---------------------------------------------------------------------
--  SEED DATA — permission (idempotent)
--  Owner-only. This is the one key that can move a module-posted number, and
--  the pin it implies stops POS from ever recomputing that day again.
-- ---------------------------------------------------------------------
insert into core.permissions (key, module, action, label) values
  ('finance.override', 'finance', 'override', 'תיקון בעלים ונעילת ימים')
on conflict (key) do nothing;

insert into core.role_permissions (role_id, permission_id)
select r.id, p.id from core.roles r, core.permissions p
where r.key = 'owner' and p.key = 'finance.override'
on conflict do nothing;

-- =====================================================================
-- schema/57_finance_transfers.sql
-- =====================================================================
-- =====================================================================
--  57_finance_transfers.sql — cash↔bank movement (PR D of the finance
--  books-integrity initiative, and the last of the four).
--
--  Moving ₪2,000 from the drawer to the bank is neither income nor expense:
--  the business is no richer or poorer, the money just changed pocket. Today
--  it has nowhere to live, so it either goes unrecorded — and then the cash
--  count never reconciles — or it gets filed as an expense and understates
--  the profit by its full amount.
--
--  WHY ITS OWN TABLE, not a third `kind` on finance.entries: a non-income,
--  non-expense row inside finance.entries would land inside every existing
--  sum, filter and report branch — finance.report(), finance.event_pnl(),
--  pos.post_day()'s two-source revenue read, the entries_guard provenance
--  rules, and now the four reconciliation checks in 55. That is the exact
--  shape of the change that once recomputed legacy POS days to zero and wiped
--  their income (see docs/plans/pos-operations-v2.md close-out). A separate
--  table cannot break a query that does not read it, and nothing that sums
--  income or expense reads this one.
--
--  Deliberately NOT here: a running cash-on-hand balance. That needs an
--  opening balance per method and a rule for which POS takings land in the
--  drawer, which is its own initiative — this file only records the movement.
--
--  Re-runnable; apply after 56. Plan: docs/plans/finance-books-integrity.md
-- =====================================================================

create table if not exists finance.transfers (
  id            uuid primary key default gen_random_uuid(),
  amount        numeric(12,2) not null check (amount > 0),
  from_method   text not null,
  to_method     text not null,
  transfer_date date not null default current_date,
  note          text,
  created_by    uuid not null default auth.uid() references auth.users(id),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),

  -- same four methods finance.entries.payment_method allows (20_finance.sql).
  -- Kept as a CHECK rather than a lookup table: unlike categories, this list is
  -- not owner-editable — a new payment method means new code in the POS close
  -- and the report breakdown, so it is a schema change by nature.
  constraint finance_transfers_from_check
    check (from_method in ('cash','private','grow','bank')),
  constraint finance_transfers_to_check
    check (to_method   in ('cash','private','grow','bank')),
  -- a transfer to the same pocket is a typo, and it would read as real
  -- movement in every future balance view
  constraint finance_transfers_distinct_check check (from_method <> to_method)
);

create index if not exists finance_transfers_date_idx
  on finance.transfers (transfer_date desc);

drop trigger if exists finance_transfers_touch on finance.transfers;
create trigger finance_transfers_touch
  before update on finance.transfers
  for each row execute function finance.set_updated_at();

-- ---------------------------------------------------------------------
--  RLS — mirrors finance.entries exactly: view to read, manage to write.
--  No provenance and no guard: a transfer is always a human statement about
--  money the human moved. No module posts one, so there is nothing for
--  entries_guard's one-writer rule to protect.
-- ---------------------------------------------------------------------
alter table finance.transfers enable row level security;

drop policy if exists "finance_transfers_select" on finance.transfers;
drop policy if exists "finance_transfers_write"  on finance.transfers;

-- (select …) wrapper = one InitPlan eval per statement, not per row (MODULE-TEMPLATE.md §1)
create policy "finance_transfers_select" on finance.transfers for select to authenticated
  using ((select core.has_permission('finance.view')));
create policy "finance_transfers_write" on finance.transfers for all to authenticated
  using ((select core.has_permission('finance.manage')))
  with check ((select core.has_permission('finance.manage')));

-- created_by is stamped from the JWT default and must not be client-writable:
-- a client that could set it could attribute its own transfer to someone else.
revoke all on finance.transfers from anon, authenticated;
grant select on finance.transfers to authenticated;
grant insert (amount, from_method, to_method, transfer_date, note)
  on finance.transfers to authenticated;
grant update (amount, from_method, to_method, transfer_date, note)
  on finance.transfers to authenticated;
grant delete on finance.transfers to authenticated;

-- No new permission: a transfer is ordinary money handling, the same
-- finance.view / finance.manage pair that governs entries and expectations.

-- =====================================================================
-- schema/58_events_public.sql
-- =====================================================================
-- =====================================================================
--  Lev Yam platform — PUBLIC "WHAT'S HAPPENING" on the events spine
--  Run AFTER 40_events.sql and 50_storage.sql. Idempotent; safe to re-run.
--  Plan: docs/plans/events-whats-happening.md · ADR 0054.
--
--  What this adds:
--    * events.events gains the public-page fields: a URL slug, HE + AR
--      title / summary / body, an ordered photo gallery (first = cover, up
--      to 8), an optional link to a static story pair, and a weekly
--      recurrence (weekdays + optional end date).
--    * CHECKs that make "public" mean "publishable": a public row must carry
--      both languages (invariant 5 in the DB, not in the form), its Arabic
--      must not be an unconfirmed machine draft, and a quote-sourced row can
--      never be public (its title is a customer name).
--    * events.feed rewritten to the LIVE rule — a dated item until its date
--      passes, a recurring item until its end date — with its next date
--      computed in Asia/Jerusalem. Anon column grants widened to exactly the
--      new public columns.
--    * Staff with events.view no longer see quote-sourced events unless they
--      also hold quotes.view: exposing the schema to the API (this initiative)
--      would otherwise hand customer names to every staff account.
--    * Storage bucket `events-public` (public read, events.manage writes).
--    * The `events` module tile is enabled.
--
--  Recreating events.feed here means re-running 40_events.sql alone on a DB
--  that already has this file applied fails at its `create or replace view
--  events.feed` (fewer columns). Re-run 40 and then this file, in order.
-- =====================================================================

-- ---------------------------------------------------------------------
--  1) Columns
-- ---------------------------------------------------------------------
alter table events.events add column if not exists slug           text;
alter table events.events add column if not exists title_he       text not null default '';
alter table events.events add column if not exists title_ar       text not null default '';
alter table events.events add column if not exists summary_he     text not null default '';
alter table events.events add column if not exists summary_ar     text not null default '';
alter table events.events add column if not exists body_he        text not null default '';
alter table events.events add column if not exists body_ar        text not null default '';
alter table events.events add column if not exists image_paths    text[] not null default '{}';  -- [0] = cover
alter table events.events add column if not exists story_slug     text;   -- a /stories/ pair this item links to
alter table events.events add column if not exists recur_weekdays smallint[];  -- 0=Sun … 6=Sat; null = dated
alter table events.events add column if not exists recur_until    date;
-- set by the /app/events "translate to Arabic" button, cleared when a person
-- confirms the Arabic; a public row may never carry an unreviewed machine draft
alter table events.events add column if not exists ar_machine_translated boolean not null default false;

create unique index if not exists events_events_slug_uniq
  on events.events (slug) where slug is not null;

-- ---------------------------------------------------------------------
--  1b) The two rules, written once. publishable() is what "public" demands
--      of the text (the CHECK below and the demotion both call it);
--      next_occurrence() is the live rule (the feed and the /app/events list
--      both read it, so the admin's "on the site / ended" can't drift from
--      what the site shows). Plain-value arguments, not the row: anon reads
--      the feed with column-level grants only, and a whole-row reference
--      would need every column.
-- ---------------------------------------------------------------------
create or replace function events.publishable(
  slug text, title_he text, title_ar text, summary_he text, summary_ar text,
  body_he text, body_ar text, story_slug text)
returns boolean language sql immutable
set search_path = pg_catalog
as $$
  -- the body may be empty only when the item links a story pair (that pair is
  -- the detail page, and it ships HE + AR by ADR 0007)
  select slug is not null
     and btrim(title_he) <> ''   and btrim(title_ar) <> ''
     and btrim(summary_he) <> '' and btrim(summary_ar) <> ''
     and (story_slug is not null or (btrim(body_he) <> '' and btrim(body_ar) <> ''))
$$;

-- The next date an item happens on or after today (Jerusalem), or null once
-- it is over: a dated item until its date passes; a recurring one on its next
-- weekday, until recur_until.
create or replace function events.next_occurrence(
  event_date date, recur_weekdays smallint[], recur_until date)
returns date language sql stable
set search_path = pg_catalog
as $$
  with t as (select (now() at time zone 'Asia/Jerusalem')::date as today)
  select case
    when recur_weekdays is null then
      case when event_date >= t.today then event_date end
    else (
      select min(g::date)
      from generate_series(greatest(t.today, event_date),
                           greatest(t.today, event_date) + 6,
                           interval '1 day') g
      where extract(dow from g)::smallint = any (recur_weekdays)
        and (recur_until is null or g::date <= recur_until))
  end
  from t
$$;

-- PostgREST computed column for signed-in readers: `select=…,next_date` on
-- events.events (the /app/events list). Staff already read whole rows.
create or replace function events.next_date(e events.events)
returns date language sql stable
set search_path = pg_catalog
as $$ select events.next_occurrence(e.event_date, e.recur_weekdays, e.recur_until) $$;

revoke execute on function events.next_date(events.events) from public, anon;
grant  execute on function events.next_date(events.events) to authenticated;

-- ---------------------------------------------------------------------
--  2) Rows that cannot satisfy the new rules stop being public.
--     Before this file a public row needed nothing but a title, and no
--     public page read one. Such a row has no Arabic and no slug, so it
--     cannot be published under invariant 5; demoting it is the only state
--     the CHECKs below accept. Quote projections are always internal
--     already. Reported, not silent.
-- ---------------------------------------------------------------------
do $$
declare n int;
begin
  update events.events set visibility = 'internal'
  where visibility = 'public'
    and (not events.publishable(slug, title_he, title_ar, summary_he, summary_ar,
                                body_he, body_ar, story_slug)
         or source_module = 'quotes');
  get diagnostics n = row_count;
  if n > 0 then
    raise notice '58_events_public: % public event row(s) not publishable (missing a language or slug, or quote-sourced) demoted to internal', n;
  end if;
end $$;

-- ---------------------------------------------------------------------
--  3) Invariants (bilingual messages are mapped from the constraint names
--     in the /app/events UI; a CHECK is the gate, the form is convenience)
-- ---------------------------------------------------------------------
do $$ begin
  alter table events.events add constraint events_slug_format
    check (slug is null or slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$');
exception when duplicate_object then null; end $$;

do $$ begin
  alter table events.events add constraint events_story_slug_format
    check (story_slug is null or story_slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$');
exception when duplicate_object then null; end $$;

-- Every photo is <event id>/<name>.<ext> — the path the form writes; nothing a
-- page could turn into another URL. A CHECK cannot hold a subquery, hence the
-- immutable helper over the array.
create or replace function events.valid_image_paths(paths text[])
returns boolean language sql immutable
set search_path = pg_catalog
as $$
  select coalesce(bool_and(p ~ '^[0-9a-f-]{36}/[a-z0-9-]+\.(jpg|jpeg|png|webp)$'), true)
  from unnest(paths) as p
$$;

do $$ begin
  alter table events.events add constraint events_image_paths_valid
    check (cardinality(image_paths) <= 8 and events.valid_image_paths(image_paths));
exception when duplicate_object then null; end $$;

do $$ begin
  alter table events.events add constraint events_recurrence_valid
    check ((recur_weekdays is null
            or (cardinality(recur_weekdays) between 1 and 7
                and recur_weekdays <@ array[0,1,2,3,4,5,6]::smallint[]))
           and (recur_until is null
                or (recur_weekdays is not null and recur_until >= event_date)));
exception when duplicate_object then null; end $$;

-- Public ⇒ both languages (invariant 5 in the DB) — the rule is publishable().
do $$ begin
  alter table events.events add constraint events_public_bilingual
    check (visibility <> 'public' or events.publishable(
      slug, title_he, title_ar, summary_he, summary_ar, body_he, body_ar, story_slug));
exception when duplicate_object then null; end $$;

-- Machine Arabic (Google returns Modern Standard, not the site's Levantine)
-- is a draft until a person confirms it — ADR 0055.
do $$ begin
  alter table events.events add constraint events_public_reviewed_arabic
    check (visibility <> 'public' or not ar_machine_translated);
exception when duplicate_object then null; end $$;

-- A quote-sourced event's title is a customer's name. The projector always
-- writes 'internal'; this makes it impossible for anything else to flip it.
-- (quotes is the only projector today. When a second one lands, the general
-- form is: module key = permission prefix, i.e. read needs
-- core.has_permission(source_module || '.view') — here and in the policy below.)
do $$ begin
  alter table events.events add constraint events_public_not_quote
    check (visibility <> 'public' or source_module is distinct from 'quotes');
exception when duplicate_object then null; end $$;

-- ---------------------------------------------------------------------
--  4) Quote-sourced rows (title = a customer's name) need quotes.view for
--     every client path — read, change, delete. 40's single FOR ALL write
--     policy is split: FOR ALL also grants SELECT, and permissive policies
--     are OR'd, so it would hand quote rows to any events.manage holder
--     without quotes.view (a custom "content editor" role, say).
-- ---------------------------------------------------------------------
drop policy if exists "events_events_select" on events.events;
create policy "events_events_select" on events.events for select to authenticated
  using ((select core.has_permission('events.view'))
         and (source_module is distinct from 'quotes'
              or (select core.has_permission('quotes.view'))));

drop policy if exists "events_events_write"  on events.events;
drop policy if exists "events_events_insert" on events.events;
drop policy if exists "events_events_update" on events.events;
drop policy if exists "events_events_delete" on events.events;
-- clients create direct events only; projections are the projector's job
-- (SECURITY DEFINER, owner — RLS does not apply to it)
create policy "events_events_insert" on events.events for insert to authenticated
  with check ((select core.has_permission('events.manage')) and source_module is null);
create policy "events_events_update" on events.events for update to authenticated
  using ((select core.has_permission('events.manage'))
         and (source_module is distinct from 'quotes'
              or (select core.has_permission('quotes.view'))))
  with check ((select core.has_permission('events.manage')));
create policy "events_events_delete" on events.events for delete to authenticated
  using ((select core.has_permission('events.manage'))
         and (source_module is distinct from 'quotes'
              or (select core.has_permission('quotes.view'))));

-- A row's source is the projecting module's to set, never a client's: without
-- this, an UPDATE could null source_module and slip a customer-named row past
-- events_public_not_quote. Projectors run as the table owner (SECURITY
-- DEFINER), so the guard only binds the API roles.
create or replace function events.guard_source()
returns trigger language plpgsql
set search_path = pg_catalog
as $$
begin
  if current_user in ('authenticated', 'anon')
     and (new.source_module is distinct from old.source_module
          or new.source_id is distinct from old.source_id) then
    raise exception 'המקור של אירוע נקבע על ידי המודול שיצר אותו / مصدر الفعالية بيحدّده الموديول اللي عمله';
  end if;
  return new;
end $$;

drop trigger if exists events_events_guard_source on events.events;
create trigger events_events_guard_source
  before update on events.events
  for each row execute function events.guard_source();

-- ---------------------------------------------------------------------
--  5) The public feed — live items only, next occurrence computed
-- ---------------------------------------------------------------------
drop view if exists events.feed;
create view events.feed with (security_invoker = true) as
  select e.id, e.title, e.event_date, e.starts_at, e.ends_at, e.status,
         e.event_type, e.capacity,
         e.slug, e.title_he, e.title_ar, e.summary_he, e.summary_ar,
         e.body_he, e.body_ar, e.image_paths, e.story_slug,
         e.recur_weekdays, e.recur_until,
         n.next_date
  from events.events e
  cross join lateral (
    select events.next_occurrence(e.event_date, e.recur_weekdays, e.recur_until) as next_date
  ) n
  where e.visibility = 'public'
    and e.status in ('confirmed', 'in_progress')
    and n.next_date is not null;

-- Anon: column-level select on exactly the published fields (40 granted the
-- original set); notes / owner / source stay unreachable.
grant select (slug, title_he, title_ar, summary_he, summary_ar, body_he, body_ar,
              image_paths, story_slug, recur_weekdays, recur_until)
  on events.events to anon;
grant select on events.feed to authenticated, anon;

-- ---------------------------------------------------------------------
--  6) Storage — one public bucket for item photos (the galleries)
--     Public read goes through /storage/v1/object/public/ (no policy
--     needed); listing, upload, replace and delete need events.manage.
--     The private quotes-docs bucket keeps zero policies (50_storage.sql):
--     every policy here is scoped to bucket_id = 'events-public'.
-- ---------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('events-public', 'events-public', true, 5242880,
        array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update
  set public = true,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "events_public_select" on storage.objects;
drop policy if exists "events_public_insert" on storage.objects;
drop policy if exists "events_public_update" on storage.objects;
drop policy if exists "events_public_delete" on storage.objects;

create policy "events_public_select" on storage.objects for select to authenticated
  using (bucket_id = 'events-public' and (select core.has_permission('events.manage')));
create policy "events_public_insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'events-public' and (select core.has_permission('events.manage')));
create policy "events_public_update" on storage.objects for update to authenticated
  using (bucket_id = 'events-public' and (select core.has_permission('events.manage')))
  with check (bucket_id = 'events-public' and (select core.has_permission('events.manage')));
create policy "events_public_delete" on storage.objects for delete to authenticated
  using (bucket_id = 'events-public' and (select core.has_permission('events.manage')));

-- ---------------------------------------------------------------------
--  7) The module goes live (40 seeded it disabled until this UI existed)
-- ---------------------------------------------------------------------
-- Only from 40's seeded state (disabled, original label) — a re-run must not
-- undo a rename, nor switch the module back on after the owner turned it off.
update core.modules set enabled = true, label = 'מה קורה'
where key = 'events' and not enabled and label = 'יומן ואירועים';

-- =====================================================================
-- schema/59_events_landing.sql
-- =====================================================================
-- =====================================================================
--  Lev Yam platform — "WHAT'S HAPPENING" LANDING PAGES (PR 2)
--  Run AFTER 58_events_public.sql. Idempotent; safe to re-run.
--  Plan: docs/plans/events-whats-happening.md "PR 2 — the landing pages"
--  · ADR 0056.
--
--  What this adds:
--    * Two optional structured fields per item, HE + AR each: who the item
--      is for (audience_*) and what to bring / where to meet (bring_*).
--      A public row fills each one in both languages or in neither
--      (invariant 5 for every shown text) — CHECK, not form logic.
--    * events.feed gains the four columns; the anon column grants follow.
--    * events.passed — a second anon-readable view: public items whose last
--      occurrence passed within the last 90 days, the same public columns.
--      The generated landing page of such an item stays up, noindex, with a
--      "this one has passed" banner instead of a dead link (ADR 0056 §6).
--    * events.valid_image_paths(id, paths) now pins every photo to the row's
--      own <id>/ prefix, so two rows can never reference (and on removal
--      delete) one object — the open question from PR 1's gate.
--
--  Re-running 58 after this file re-creates the one-argument
--  valid_image_paths(text[]) overload (harmless, unused) and its `create
--  view events.feed` is a `drop view` + `create`, so run 58 then 59, in order.
-- =====================================================================

-- ---------------------------------------------------------------------
--  1) The two optional fields
-- ---------------------------------------------------------------------
alter table events.events add column if not exists audience_he text not null default '';
alter table events.events add column if not exists audience_ar text not null default '';
alter table events.events add column if not exists bring_he    text not null default '';
alter table events.events add column if not exists bring_ar    text not null default '';

-- Public ⇒ an optional line is shown in both languages or not at all.
do $$ begin
  alter table events.events add constraint events_public_optional_bilingual
    check (visibility <> 'public'
           or ((btrim(audience_he) = '') = (btrim(audience_ar) = '')
               and (btrim(bring_he) = '') = (btrim(bring_ar) = '')));
exception when duplicate_object then null; end $$;

-- ---------------------------------------------------------------------
--  2) Photos belong to their row. 58 accepted any <uuid>/ prefix, so a row
--     written by hand could reference another item's object and, on
--     removal, delete it. The helper now takes the row's id.
-- ---------------------------------------------------------------------
alter table events.events drop constraint if exists events_image_paths_valid;
drop function if exists events.valid_image_paths(text[]);

create or replace function events.valid_image_paths(id uuid, paths text[])
returns boolean language sql immutable
set search_path = pg_catalog
as $$
  select coalesce(bool_and(p ~ ('^' || id::text || '/[a-z0-9-]+\.(jpg|jpeg|png|webp)$')), true)
  from unnest(paths) as p
$$;

do $$ begin
  alter table events.events add constraint events_image_paths_valid
    check (cardinality(image_paths) <= 8 and events.valid_image_paths(id, image_paths));
exception when duplicate_object then null; end $$;

-- ---------------------------------------------------------------------
--  3) The public feed, with the two fields
-- ---------------------------------------------------------------------
drop view if exists events.feed;
create view events.feed with (security_invoker = true) as
  select e.id, e.title, e.event_date, e.starts_at, e.ends_at, e.status,
         e.event_type, e.capacity,
         e.slug, e.title_he, e.title_ar, e.summary_he, e.summary_ar,
         e.body_he, e.body_ar, e.image_paths, e.story_slug,
         e.recur_weekdays, e.recur_until,
         e.audience_he, e.audience_ar, e.bring_he, e.bring_ar,
         n.next_date
  from events.events e
  cross join lateral (
    select events.next_occurrence(e.event_date, e.recur_weekdays, e.recur_until) as next_date
  ) n
  where e.visibility = 'public'
    and e.status in ('confirmed', 'in_progress')
    and n.next_date is not null;

grant select (audience_he, audience_ar, bring_he, bring_ar) on events.events to anon;
grant select on events.feed to authenticated, anon;

-- ---------------------------------------------------------------------
--  4) events.passed — recently over, still public. Same columns as the feed
--     (last_date in place of next_date). A dated item's last date is its
--     date; a recurring item's is its end date, so an open-ended recurring
--     item never passes (its next occurrence is never null either).
--     90 days, then the page is gone and 404.html sends /happening/* home.
-- ---------------------------------------------------------------------
drop view if exists events.passed;
create view events.passed with (security_invoker = true) as
  select e.id, e.title, e.event_date, e.starts_at, e.ends_at, e.status,
         e.event_type, e.capacity,
         e.slug, e.title_he, e.title_ar, e.summary_he, e.summary_ar,
         e.body_he, e.body_ar, e.image_paths, e.story_slug,
         e.recur_weekdays, e.recur_until,
         e.audience_he, e.audience_ar, e.bring_he, e.bring_ar,
         l.last_date
  from events.events e
  cross join lateral (
    select case when e.recur_weekdays is null then e.event_date else e.recur_until end as last_date
  ) l
  where e.visibility = 'public'
    and e.status in ('confirmed', 'in_progress')
    and events.next_occurrence(e.event_date, e.recur_weekdays, e.recur_until) is null
    and l.last_date is not null
    and l.last_date >= (now() at time zone 'Asia/Jerusalem')::date - 90;

grant select on events.passed to authenticated, anon;

-- =====================================================================
-- schema/60_events_cost.sql
-- =====================================================================
-- =====================================================================
--  Lev Yam platform — "WHAT'S HAPPENING": COST + BOOKING, NO STORY LINK
--  (PR 2, the owner's localhost review). Run AFTER 59_events_landing.sql.
--  Idempotent; safe to re-run. Plan: docs/plans/events-whats-happening.md.
--
--    * cost_he / cost_ar: free text ("חינם", "60 ₪ לאדם", …), optional,
--      shown in both languages or in neither on a public row — the same
--      CHECK as the other optional lines (invariant 5), extended here.
--    * booking_required: a flag, rendered as one fixed line per language.
--    * The link from an item to a /stories/ pair is REMOVED: an item's page
--      is its own detail page, so the body is required for every public
--      item. The column, its format CHECK and the story clause of
--      events.publishable() go; a public row that was publishable only
--      through a story link is demoted to internal (reported).
--    * events.feed / events.passed are recreated with the three new columns
--      and without story_slug; anon's column grants follow. Re-running 58
--      or 59 after this file would bring story_slug back — run 58, 59, 60
--      in order (the baseline does).
-- =====================================================================

-- ---------------------------------------------------------------------
--  1) Cost + booking
-- ---------------------------------------------------------------------
alter table events.events add column if not exists cost_he text not null default '';
alter table events.events add column if not exists cost_ar text not null default '';
alter table events.events add column if not exists booking_required boolean not null default false;

-- Public ⇒ every optional line is shown in both languages or not at all.
alter table events.events drop constraint if exists events_public_optional_bilingual;
alter table events.events add constraint events_public_optional_bilingual
  check (visibility <> 'public'
         or ((btrim(audience_he) = '') = (btrim(audience_ar) = '')
             and (btrim(bring_he) = '') = (btrim(bring_ar) = '')
             and (btrim(cost_he) = '') = (btrim(cost_ar) = '')));

-- ---------------------------------------------------------------------
--  2) The story link goes. The views depend on the column, the bilingual
--     CHECK on the old publishable() signature — both are rebuilt below.
-- ---------------------------------------------------------------------
drop view if exists events.feed;
drop view if exists events.passed;
alter table events.events drop constraint if exists events_public_bilingual;
alter table events.events drop constraint if exists events_story_slug_format;
drop function if exists events.publishable(text, text, text, text, text, text, text, text);

-- Public ⇒ slug, title, summary and body in both languages (invariant 5).
create or replace function events.publishable(
  slug text, title_he text, title_ar text, summary_he text, summary_ar text,
  body_he text, body_ar text)
returns boolean language sql immutable
set search_path = pg_catalog
as $$
  select slug is not null
     and btrim(title_he) <> ''   and btrim(title_ar) <> ''
     and btrim(summary_he) <> '' and btrim(summary_ar) <> ''
     and btrim(body_he) <> ''    and btrim(body_ar) <> ''
$$;

do $$
declare n int;
begin
  update events.events set visibility = 'internal'
  where visibility = 'public'
    and not events.publishable(slug, title_he, title_ar, summary_he, summary_ar, body_he, body_ar);
  get diagnostics n = row_count;
  if n > 0 then
    raise notice '60_events_cost: % public row(s) had no body of their own (they linked a story) — demoted to internal', n;
  end if;
end $$;

alter table events.events drop column if exists story_slug;

alter table events.events add constraint events_public_bilingual
  check (visibility <> 'public' or events.publishable(
    slug, title_he, title_ar, summary_he, summary_ar, body_he, body_ar));

-- ---------------------------------------------------------------------
--  3) The public views, with the three new columns and without the link
-- ---------------------------------------------------------------------
create view events.feed with (security_invoker = true) as
  select e.id, e.title, e.event_date, e.starts_at, e.ends_at, e.status,
         e.event_type, e.capacity,
         e.slug, e.title_he, e.title_ar, e.summary_he, e.summary_ar,
         e.body_he, e.body_ar, e.image_paths,
         e.recur_weekdays, e.recur_until,
         e.audience_he, e.audience_ar, e.bring_he, e.bring_ar,
         e.cost_he, e.cost_ar, e.booking_required,
         n.next_date
  from events.events e
  cross join lateral (
    select events.next_occurrence(e.event_date, e.recur_weekdays, e.recur_until) as next_date
  ) n
  where e.visibility = 'public'
    and e.status in ('confirmed', 'in_progress')
    and n.next_date is not null;

create view events.passed with (security_invoker = true) as
  select e.id, e.title, e.event_date, e.starts_at, e.ends_at, e.status,
         e.event_type, e.capacity,
         e.slug, e.title_he, e.title_ar, e.summary_he, e.summary_ar,
         e.body_he, e.body_ar, e.image_paths,
         e.recur_weekdays, e.recur_until,
         e.audience_he, e.audience_ar, e.bring_he, e.bring_ar,
         e.cost_he, e.cost_ar, e.booking_required,
         l.last_date
  from events.events e
  cross join lateral (
    select case when e.recur_weekdays is null then e.event_date else e.recur_until end as last_date
  ) l
  where e.visibility = 'public'
    and e.status in ('confirmed', 'in_progress')
    and events.next_occurrence(e.event_date, e.recur_weekdays, e.recur_until) is null
    and l.last_date is not null
    and l.last_date >= (now() at time zone 'Asia/Jerusalem')::date - 90;

grant select (cost_he, cost_ar, booking_required) on events.events to anon;
grant select on events.feed to authenticated, anon;
grant select on events.passed to authenticated, anon;

-- =====================================================================
-- schema/61_events_module_label.sql
-- =====================================================================
-- =====================================================================
--  Lev Yam platform — the staff module is named "יוזמות" too
--  (owner, 2026-09-30; ADR 0060, amending 0058, which had kept "מה קורה"
--  for the app). Run AFTER 58_events_public.sql. Idempotent; safe to re-run.
--  A data change on an existing row: hand-apply it on staging and prod
--  (the grant audit cannot see it) and check the label afterwards.
--
--  The launcher tile reads core.modules.label (one label, shown in both
--  languages — bilingual module labels are a tracked follow-up in
--  app-src/src/lib/i18n.tsx). The page heading is the module dictionary
--  (app-src/src/modules/events/i18n.ts), changed in the same commit.
--
--  Only from 58's label: a later rename by the owner is never undone.
-- =====================================================================

update core.modules set label = 'יוזמות'
where key = 'events' and label = 'מה קורה';

-- =====================================================================
-- schema/62_quotes_catalog.sql
-- =====================================================================
-- =====================================================================
--  Lev Yam platform — QUOTES: saved lists, lead sources, totals in the DB
--  (the shared quote, PR 2). Run AFTER 30_quotes.sql and 40_events.sql.
--  Idempotent; safe to re-run. One management-API call per tier.
--  Plan: docs/plans/quotes-shared-document.md.
--
--    * quotes.catalog_items — what Lev Yam offers in each vertical
--      (venue / food / content): a name, a line of detail, a usual price.
--      A new quote picks from here (PR 3). Removing an item archives it
--      (active = false); nothing is ever deleted, so a quote line that
--      names a catalog id keeps meaning something.
--    * quotes.lead_sources — where a customer came from; picked on every new
--      quote (quotes.quotes.lead_source_id). Archived, never deleted, for the
--      same reason. Seeded once with the list the owner approved on the mock.
--    * quotes.compute_totals(content) — the money math of a quote, in
--      Postgres (invariant 4). A BEFORE trigger writes its result into
--      subtotal / discount_pct / final_price / vat_rate / deposit_pct
--      whenever the content or any of those columns is written, so a client
--      cannot store a total its own lines do not add up to. The owner's
--      screens show a mirror (app-src/src/modules/quotes/totals.ts) that is
--      held to the vectors in supabase/tests/rls_matrix.sql.
--
--  Two layouts, one rule set:
--    * content.layout = 'verticals' (new quotes, from PR 3): every amount is
--      rounded half up to the agora where it is born — a line, the
--      discount, the VAT, the deposit — the rule the customer page's
--      totals.ts already follows. final_price is the total to the agora.
--    * anything else (every quote before PR 3): exactly what the old quote
--      page computed — exact sums, final_price rounded half up to the whole
--      shekel. Re-saving an old quote keeps its number except where the old
--      page's floating point erred: a total on exactly half a shekel (now
--      rounded up) and a percent typed with three or more decimals (now
--      read to the hundredth). Saving content identical to what is stored
--      changes nothing, even on a row whose stored total predates this file.
--    A vertical quote's quantities, prices and rates must be numbers (or
--    plain numeric strings), its quantities and prices with at most two
--    decimals; anything else is refused. An old quote's
--    numbers are parsed the way the old page parsed them (quotes.num): drop
--    everything but digits, '.', '-', then read the leading number; nothing
--    readable is 0. VAT applies when tweaks.showVat (default on). A
--    vertical quote's discount is its discountPct (none when the key is
--    missing); an old quote's applies only while tweaks.showDiscount is on
--    (default off) and is 10 when the key is missing. A missing vatRate is
--    0.18, a missing depositPct 30.
--    A line may carry a discount of its own (ADR 0100): "disc": {"kind": "pct" |
--    "amount", "value": n}, taken off the line before the quote's own discount.
--    Content with no items array is not a quote body yet: its totals are
--    NULL. A body holds at most 500 lines.
--    The rates are read at the precision their columns store (percents to
--    hundredths, VAT to thousandths), so the stored row and the events
--    spine's deposit always agree with what was computed.
--
--  Rows written before this file keep their stored totals until their
--  content is next saved; a status change never recomputes anything.
-- =====================================================================

-- ---------------------------------------------------------------------
--  1) Saved lists, per vertical
-- ---------------------------------------------------------------------
create table if not exists quotes.catalog_items (
  id          uuid primary key default gen_random_uuid(),
  vertical    text not null check (vertical in ('venue', 'food', 'content')),
  name        text not null check (btrim(name) <> '' and char_length(name) <= 120),
  description text not null default '' check (char_length(description) <= 500),
  price       numeric(12,2) check (price is null or price >= 0),
  sort        integer not null default 0,
  active      boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- ---------------------------------------------------------------------
--  2) Lead sources + the quote's pick
-- ---------------------------------------------------------------------
create table if not exists quotes.lead_sources (
  id         uuid primary key default gen_random_uuid(),
  label      text not null check (btrim(label) <> '' and char_length(label) <= 60),
  sort       integer not null default 0,
  active     boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
-- two live sources never share a label; an archived one may be added again
create unique index if not exists quotes_lead_sources_label_live_idx
  on quotes.lead_sources (lower(btrim(label))) where active;

alter table quotes.quotes
  add column if not exists lead_source_id uuid references quotes.lead_sources(id);
create index if not exists quotes_quotes_lead_source_idx on quotes.quotes (lead_source_id);

-- The list approved on the owner's mock (2026-12-17). Seeded only into an
-- empty table, so a re-run never brings back a source the owner archived.
insert into quotes.lead_sources (label, sort)
select v.label, v.sort
from (values ('אתר', 10), ('אינסטגרם', 20), ('פייסבוק', 30), ('גוגל', 40),
             ('המלצה', 50), ('לקוח חוזר', 60), ('אחר', 70)) as v(label, sort)
where not exists (select 1 from quotes.lead_sources);

drop trigger if exists quotes_catalog_items_touch on quotes.catalog_items;
create trigger quotes_catalog_items_touch
  before update on quotes.catalog_items
  for each row execute function quotes.touch();

drop trigger if exists quotes_lead_sources_touch on quotes.lead_sources;
create trigger quotes_lead_sources_touch
  before update on quotes.lead_sources
  for each row execute function quotes.touch();

-- ---------------------------------------------------------------------
--  3) The money math
-- ---------------------------------------------------------------------
-- A jsonb value read as a number the way the old quote page read one:
-- JS parseFloat(String(v).replace(/[^\d.-]/g, '')), NaN → 0. Strings and
-- numbers only; anything else (null, a boolean, a missing key) is 0.
-- A JSON number is read as the exact value it holds. A string may carry a
-- note beside its number (old quotes do) up to 200 characters; no real
-- amount needs twelve whole digits or twenty decimals. A value past that is
-- refused, so one write cannot buy seconds of arithmetic.
create or replace function quotes.num(v jsonb)
returns numeric language plpgsql immutable
set search_path = pg_catalog
as $$
declare
  s text;
  n numeric;
begin
  case jsonb_typeof(v)
    when 'number' then
      n := v::numeric;
    when 'string' then
      s := v #>> '{}';
      if length(s) > 200 then
        raise exception 'מספר ארוך מדי בהצעה / رقم طويل جدًا في العرض';
      end if;
      n := coalesce(
        substring(regexp_replace(s, '[^0-9.-]', '', 'g')
                  from '^-?(?:[0-9]+\.?[0-9]*|\.[0-9]+)')::numeric,
        0);
    else
      return 0;
  end case;
  if abs(n) >= 1e12 or scale(n) > 20 then
    raise exception 'מספר ארוך מדי בהצעה / رقم طويل جدًا في العرض';
  end if;
  return n;
end
$$;

-- A number of a vertical quote — a quantity, a price, a rate: a JSON number,
-- or a string that is nothing but a plain decimal number. Anything else is
-- refused — the new editor writes numbers, and a value that silently counted
-- as 0 would be a wrong total (quotes.num's leniency is for the old page's
-- free text only).
create or replace function quotes.strict_num(v jsonb)
returns numeric language plpgsql immutable
set search_path = pg_catalog
as $$
begin
  if jsonb_typeof(v) = 'number'
     or (jsonb_typeof(v) = 'string' and (v #>> '{}') ~ '^-?[0-9]+(\.[0-9]+)?$') then
    return quotes.num(v);
  end if;
  raise exception 'בהצעה יש כמות, מחיר או אחוז שאינם מספר / في العرض كمية أو سعر أو نسبة ليست رقمًا';
end
$$;

-- A number of a vertical quote at the precision the editor writes and the
-- columns store: strict, with at most `places` decimals (a quantity, a price
-- and a percent two, the VAT rate three). A finer value would be rounded here
-- but read differently by a browser (a JSON number keeps about fifteen
-- digits), so the stored total and the one on the screen could part.
create or replace function quotes.strict_amount(v jsonb, places integer)
returns numeric language plpgsql immutable
set search_path = pg_catalog
as $$
declare
  n numeric := quotes.strict_num(v);
begin
  if places is null or n <> round(n, places) then
    raise exception 'בהצעה יש מספר עם יותר מדי ספרות אחרי הנקודה / في العرض رقم بخانات عشرية أكثر من المسموح';
  end if;
  return n;
end
$$;

-- A jsonb value read as JS truthiness; `dflt` when the key is absent.
create or replace function quotes.truthy(v jsonb, dflt boolean)
returns boolean language sql immutable
set search_path = pg_catalog
as $$
  select case
    when v is null then dflt
    else case jsonb_typeof(v)
      when 'boolean' then v = 'true'::jsonb
      when 'number'  then (v::text)::numeric <> 0
      when 'string'  then v #>> '{}' <> ''
      when 'null'    then false
      else true
    end
  end
$$;

-- Half up (JS Math.round) to `places` decimals — the one rounding rule.
create or replace function quotes.round_half_up(x numeric, places integer)
returns numeric language sql immutable
set search_path = pg_catalog
as $$
  select trim_scale(floor(x * power(10::numeric, places) + 0.5) / power(10::numeric, places))
$$;

-- What a line's own discount takes off `gross` (ADR 0100); 0 without one. A share is exact here: the
-- vertical rule rounds it to the agora, the old quotes' rule does not. An amount is never more than the line.
create or replace function quotes.line_off(d jsonb, gross numeric)
returns numeric language plpgsql immutable
set search_path = pg_catalog, quotes
as $$
declare
  n numeric;
begin
  if d is null or d = 'null'::jsonb then
    return 0;
  end if;
  if jsonb_typeof(d) <> 'object' or coalesce(d ->> 'kind', '') not in ('pct', 'amount') or (d - 'kind' - 'value') <> '{}'::jsonb then
    raise exception 'ההנחה על השורה אינה תקינה / خصم السطر غير صالح';
  end if;
  n := quotes.strict_amount(d -> 'value', 2);
  if n < 0 or (d ->> 'kind' = 'pct' and n > 100) or (d ->> 'kind' = 'amount' and n > greatest(gross, 0)) then
    raise exception 'הנחה על שורה היא עד 100 אחוז, או עד מחיר השורה / خصم السطر حتى 100 بالمئة، أو حتى سعر السطر';
  end if;
  return case d ->> 'kind' when 'pct' then gross * n * 0.01 else n end;
end
$$;

-- The totals of a quote body, or NULL when it has no items array yet.
-- Amounts are in shekels; the layout rules are in the header above.
create or replace function quotes.compute_totals(content jsonb)
returns jsonb language plpgsql immutable
set search_path = pg_catalog, quotes
as $$
declare
  items      jsonb := content -> 'items';
  verticals  boolean;
  show_vat   boolean;
  disc_pct   numeric;
  vat_rate   numeric;
  dep_pct    numeric;
  by_vert    jsonb;
  subtotal   numeric;
  discount   numeric;
  net        numeric;
  vat        numeric;
  total      numeric;
  deposit    numeric;
begin
  if jsonb_typeof(content) is distinct from 'object' or jsonb_typeof(items) is distinct from 'array' then
    return null;
  end if;
  if jsonb_array_length(items) > 500 then
    raise exception 'בהצעה יותר מ-500 שורות / في العرض أكثر من 500 سطر';
  end if;

  verticals := content ->> 'layout' is not distinct from 'verticals';
  -- a vertical quote's VAT switch is true, false or absent, which is what the
  -- editor writes: any other value could be read one way here and another by
  -- a browser (a number too small for a double is 0 there, and not here)
  if verticals and content -> 'tweaks' -> 'showVat' is not null
     and jsonb_typeof(content -> 'tweaks' -> 'showVat') <> 'boolean' then
    raise exception 'בהצעה סימון המע״מ אינו ערך של כן או לא / في العرض خيار الضريبة ليس قيمة نعم أو لا';
  end if;
  show_vat  := quotes.truthy(content -> 'tweaks' -> 'showVat', true);
  -- the rates at the precision their columns store (discount_pct and
  -- deposit_pct numeric(5,2), vat_rate numeric(4,3)), so what is computed here
  -- is what the events spine plans from the stored row
  if verticals then
    -- no discount switch: discountPct is the discount. The rates are read
    -- strictly, as the quantities and prices are: a rate finer than its
    -- column is refused, never rounded (round_half_up only trims the scale).
    disc_pct := quotes.round_half_up(quotes.strict_amount(coalesce(content -> 'discountPct', '0'), 2), 2);
    vat_rate := quotes.round_half_up(quotes.strict_amount(coalesce(content -> 'vatRate', '0.18'), 3), 3);
    dep_pct  := quotes.round_half_up(quotes.strict_amount(coalesce(content -> 'depositPct', '30'), 2), 2);
  else
    disc_pct := case when quotes.truthy(content -> 'tweaks' -> 'showDiscount', false)
                  then quotes.round_half_up(quotes.num(coalesce(content -> 'discountPct', '"10"')), 2)
                  else 0 end;
    vat_rate := quotes.round_half_up(quotes.num(coalesce(content -> 'vatRate', '0.18')), 3);
    dep_pct  := quotes.round_half_up(quotes.num(coalesce(content -> 'depositPct', '"30"')), 2);
  end if;

  if verticals then
    -- in agorot, every step rounded half up where it is born; a line whose
    -- vertical is not a string counts under ''. Quantities and prices are
    -- read strictly, to two decimals (quotes.strict_amount).
    select coalesce(sum(s), 0), coalesce(jsonb_object_agg(k, s * 0.01), '{}'::jsonb)
      into subtotal, by_vert
    from (
      select k, sum(line) as s
      from (
        select case when jsonb_typeof(e -> 'vertical') = 'string' then e ->> 'vertical' else '' end as k,
               g - quotes.round_half_up(quotes.line_off(e -> 'disc', g * 0.01) * 100, 0) as line
        from jsonb_array_elements(items) as e,
             lateral (select quotes.round_half_up(
               quotes.strict_amount(e -> 'qty', 2) * quotes.strict_amount(e -> 'price', 2) * 100, 0) as g) as gross
      ) as lines
      group by k
    ) as per_vertical;
    discount := quotes.round_half_up(subtotal * disc_pct * 0.01, 0);
    net      := subtotal - discount;
    vat      := case when show_vat then quotes.round_half_up(net * vat_rate, 0) else 0 end;
    total    := net + vat;
    deposit  := quotes.round_half_up(total * dep_pct * 0.01, 0);
    subtotal := subtotal * 0.01;
    discount := discount * 0.01;
    net      := net * 0.01;
    vat      := vat * 0.01;
    total    := total * 0.01;
    deposit  := deposit * 0.01;
  else
    -- the old page's math: exact sums, the total to the whole shekel
    select coalesce(sum(g - quotes.line_off(e -> 'disc', g)), 0)
      into subtotal
    from jsonb_array_elements(items) as e,
         lateral (select quotes.num(e -> 'qty') * quotes.num(e -> 'price') as g) as gross;
    discount := subtotal * disc_pct * 0.01;
    net      := subtotal - discount;
    vat      := case when show_vat then net * vat_rate else 0 end;
    total    := quotes.round_half_up(net + vat, 0);
    -- the deposit as the events spine plans it (40_events.sql): to the agora
    deposit  := quotes.round_half_up(total * dep_pct * 0.01, 2);
    subtotal := quotes.round_half_up(subtotal, 2);
    discount := quotes.round_half_up(discount, 2);
    net      := quotes.round_half_up(net, 2);
    vat      := quotes.round_half_up(vat, 2);
    by_vert  := null;
  end if;

  return jsonb_build_object(
    'layout',      case when verticals then 'verticals' else 'flat' end,
    'subtotal',    subtotal,
    'discountPct', disc_pct,
    'discount',    discount,
    'net',         net,
    'vatRate',     vat_rate,
    'vat',         vat,
    'total',       total,
    'depositPct',  dep_pct,
    'deposit',     deposit,
    'balance',     total - deposit,
    'byVertical',  by_vert);
end;
$$;

-- Writes the totals onto the row. Recomputes when the content or any total
-- column is written; a write that touches neither (a status flip, a note)
-- leaves the stored totals alone. Without an items array the totals cannot
-- be derived: a fresh row, or new content without lines, has NULL totals;
-- a write of a total alone over such content keeps what was stored.
-- SECURITY DEFINER so the money math needs no grant to any client role: it
-- reads nothing but NEW and OLD, and no client can call it directly.
create or replace function quotes.apply_totals()
returns trigger language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
declare
  t jsonb;
begin
  -- `update of` fires whenever one of these columns is in the SET list; a
  -- write that names one but changes nothing still leaves the totals alone
  if tg_op = 'UPDATE'
     and (new.content, new.subtotal, new.discount_pct, new.final_price, new.vat_rate, new.deposit_pct)
         is not distinct from
         (old.content, old.subtotal, old.discount_pct, old.final_price, old.vat_rate, old.deposit_pct) then
    return new;
  end if;

  t := quotes.compute_totals(new.content);
  if t is null then
    if tg_op = 'INSERT' or new.content is distinct from old.content then
      new.subtotal := null; new.discount_pct := null; new.final_price := null;
      new.vat_rate := null; new.deposit_pct := null;
    else
      new.subtotal := old.subtotal; new.discount_pct := old.discount_pct;
      new.final_price := old.final_price; new.vat_rate := old.vat_rate;
      new.deposit_pct := old.deposit_pct;
    end if;
    return new;
  end if;

  new.subtotal     := (t ->> 'subtotal')::numeric;
  new.discount_pct := (t ->> 'discountPct')::numeric;
  new.final_price  := (t ->> 'total')::numeric;
  new.vat_rate     := (t ->> 'vatRate')::numeric;
  new.deposit_pct  := (t ->> 'depositPct')::numeric;
  return new;
end;
$$;

drop trigger if exists quotes_quotes_totals on quotes.quotes;
create trigger quotes_quotes_totals
  before insert or update of content, subtotal, discount_pct, final_price, vat_rate, deposit_pct
  on quotes.quotes
  for each row execute function quotes.apply_totals();

-- ---------------------------------------------------------------------
--  4) Row-Level Security — read with quotes.view, write with quotes.settings
-- ---------------------------------------------------------------------
alter table quotes.catalog_items enable row level security;
alter table quotes.lead_sources  enable row level security;

drop policy if exists "quotes_catalog_select" on quotes.catalog_items;
drop policy if exists "quotes_catalog_insert" on quotes.catalog_items;
drop policy if exists "quotes_catalog_update" on quotes.catalog_items;
create policy "quotes_catalog_select" on quotes.catalog_items for select to authenticated
  using ((select core.has_permission('quotes.view')));
create policy "quotes_catalog_insert" on quotes.catalog_items for insert to authenticated
  with check ((select core.has_permission('quotes.settings')));
create policy "quotes_catalog_update" on quotes.catalog_items for update to authenticated
  using ((select core.has_permission('quotes.settings')))
  with check ((select core.has_permission('quotes.settings')));

drop policy if exists "quotes_leads_select" on quotes.lead_sources;
drop policy if exists "quotes_leads_insert" on quotes.lead_sources;
drop policy if exists "quotes_leads_update" on quotes.lead_sources;
create policy "quotes_leads_select" on quotes.lead_sources for select to authenticated
  using ((select core.has_permission('quotes.view')));
create policy "quotes_leads_insert" on quotes.lead_sources for insert to authenticated
  with check ((select core.has_permission('quotes.settings')));
create policy "quotes_leads_update" on quotes.lead_sources for update to authenticated
  using ((select core.has_permission('quotes.settings')))
  with check ((select core.has_permission('quotes.settings')));

-- ---------------------------------------------------------------------
--  5) Grants — no delete: removing is archiving. Functions are born revoked
--     (revoke-before-grant, 30_quotes.sql) and stay revoked: only the
--     definer trigger runs the money math. A write to quotes.quotes still
--     reaches it — a BEFORE trigger runs ahead of the row policy's check —
--     so its cost is capped inside it (500 lines, the length limits of
--     quotes.num), not by who may call.
-- ---------------------------------------------------------------------
grant select, insert, update on quotes.catalog_items to authenticated;
grant select, insert, update on quotes.lead_sources  to authenticated;

revoke all on function quotes.num(jsonb) from public, anon, authenticated;
revoke all on function quotes.strict_num(jsonb) from public, anon, authenticated;
revoke all on function quotes.strict_amount(jsonb, integer) from public, anon, authenticated;
revoke all on function quotes.truthy(jsonb, boolean) from public, anon, authenticated;
revoke all on function quotes.round_half_up(numeric, integer) from public, anon, authenticated;
revoke all on function quotes.line_off(jsonb, numeric) from public, anon, authenticated;
revoke all on function quotes.compute_totals(jsonb) from public, anon, authenticated;
revoke all on function quotes.apply_totals() from public, anon, authenticated;

-- ---------------------------------------------------------------------
--  6) What a new quote starts with — quotes.settings.quote_defaults
--     The deposit percent, the VAT rate and the two texts every quote
--     carries move out of the client code (defaults.ts) into the settings
--     row, where the owner edits them. Only missing keys are written: a
--     value already set on a tier is kept.
-- ---------------------------------------------------------------------
update quotes.settings
set quote_defaults = jsonb_build_object(
      'depositPct', 30,
      'vatRate', 0.18,
      'terms', 'המחירים נקובים בשקלים ואינם כוללים מע"מ אלא אם צוין אחרת. ההצעה תקפה עד תאריך התוקף שלה וכפופה לזמינות. אישור ההזמנה מותנה בתשלום מקדמה; יתרת התשלום תיגבה ביום האירוע. לא קיימת אפשרות לינה במתחם.',
      'cancellation', 'ביטול עד 14 יום לפני האירוע — החזר מלא של המקדמה. ביטול בין 7 ל-14 יום — חיוב 50% מהמקדמה. ביטול בפחות מ-7 ימים — חיוב מלא של המקדמה. שינוי מועד ללא עלות עד 10 ימים מראש, בכפוף לזמינות.'
    ) || quote_defaults
where id;

-- "A full charge" is of the deposit (the owner, 2026-12-24): the sentence as it was first seeded did
-- not say of what. Only that sentence; a wording the owner changed stays, and so do quotes already made.
update quotes.settings
set quote_defaults = jsonb_set(quote_defaults, '{cancellation}', to_jsonb(replace(quote_defaults ->> 'cancellation',
      'ביטול בפחות מ-7 ימים — חיוב מלא. ', 'ביטול בפחות מ-7 ימים — חיוב מלא של המקדמה. ')))
where id and quote_defaults ->> 'cancellation' like '%ביטול בפחות מ-7 ימים — חיוב מלא. %';

-- =====================================================================
-- schema/63_quotes_spine.sql
-- =====================================================================
-- =====================================================================
--  63_quotes_spine.sql — an agreed quote holds its date in the events spine
--  (stage 8 of docs/plans/quotes-shared-document.md).
--
--  Redefines project_quote, project_event, plan_money_for_quote and backfill_events of 40 (which stays
--  as it is: re-applying 40 brings back its forms, so 63 follows it again).
--  Re-runnable. It calls helpers of 71 when a quote changes, so on a tier it is
--  applied after 71.
--
--    * WHAT CHANGED. 40 confirmed an event only by quotes.event_confirmed, which
--      signing in the app sets. A quote both sides agreed to, or one approved
--      outside the app, lost its date: approving it cancelled the tentative
--      event. Now 'approved' and 'paid' confirm, and 'declined' and 'expired'
--      let the date go whatever flag was left on (the rule the old screen
--      followed since 2026-07-13).
--    * A quote declined after signing and then approved again gets back the
--      planned rows that declining cancelled, as they were
--      (finance.expected.let_go). What finance cancelled or corrected stays.
--    * A signed quote is agreed, paid or declined and nothing else, and a published
--      one is no draft again: every step after such a change would lead nowhere.
--    * The deposit is due by the event's day at the latest, counted from the day in
--      Israel. (40 gave it a week from signing: an event sooner than that had its
--      deposit due after its balance.)
--    * An event made late (the quote had no date) takes the money already
--      written for the quote.
--
--  Quotes already stored follow at their next change, or all at once with
--  `select quotes.backfill_events()` (40), from here on for the database's own
--  administrator only: no screen calls it. Before running that on a tier, count
--  what it would change:
--    select q.status, e.status as event_now, count(*)
--    from quotes.quotes q
--    left join events.events e on e.source_module = 'quotes' and e.source_id = q.id
--    group by 1, 2 order by 1, 2;
--  and the signed quotes it would let go of (the old sweep could expire one):
--    select count(*) from quotes.quotes q join quotes.contracts c on c.quote_id = q.id
--    where c.status = 'signed' and q.status = 'expired';
--  The backfill moves events, and plans the money of a signed quote whose event is
--  still ahead and that has no plan yet — never of one that let go of its date.
--  Money still expected of a quote declined long ago stays open in the books, for
--  finance to cancel.
-- =====================================================================

-- A planned row cancelled because its quote let go of its date: the one kind that comes back by
-- itself. Written here alone, from the flag project_event (and lay_out_plan, 71) holds up while it
-- cancels; any other write
-- of the row's status clears it, so a decision of finance's stands.
alter table finance.expected add column if not exists let_go boolean not null default false;

create or replace function quotes.expected_let_go()
returns trigger language plpgsql
set search_path = pg_catalog
as $$
begin
  new.let_go := new.status = 'cancelled' and coalesce(current_setting('levyam.quote_lets_go', true), '') = 'on';
  return new;
end
$$;
drop trigger if exists finance_expected_let_go on finance.expected;
create trigger finance_expected_let_go
  before update of status on finance.expected
  for each row execute function quotes.expected_let_go();

-- The event is on: agreed or approved outside the app, or confirmed by a signature; a quote
-- declined or expired lets go of its date whatever was left on it.
create or replace function quotes.holds_date(q quotes.quotes)
returns boolean language sql immutable
set search_path = pg_catalog
as $$
  select q.status in ('approved', 'paid') or (q.event_confirmed and q.status not in ('declined', 'expired'))
$$;

create or replace function quotes.project_quote(q quotes.quotes)
returns void language plpgsql security definer
set search_path = quotes, events, finance, core, public
as $$
declare
  v_status text;
  v_starts time;
  v_ends   time;
  v_event  uuid;
  v_new    boolean;
begin
  if auth.uid() is not null and not core.has_permission('quotes.view') then
    raise exception 'permission denied';
  end if;

  if quotes.holds_date(q) then
    v_status := 'confirmed';               -- archiving history never cancels a confirmed event
    update finance.expected set status = 'open'
    where source_module = 'quotes'
      and source_ref in (q.id::text || ':deposit', q.id::text || ':balance', q.id::text || ':extra')
      and status = 'cancelled' and let_go;
  elsif q.status = 'sent' and not q.archived then
    v_status := 'tentative';               -- decision 2026-07-09: pipeline visible, internal
  end if;

  -- No date, or nothing calendar-worthy: cancel the projection. A finished event stays as it is.
  if q.event_date is null or v_status is null then
    update events.events set status = 'cancelled'
    where source_module = 'quotes' and source_id = q.id and status not in ('cancelled', 'done', 'settled');
    return;
  end if;

  v_starts := quotes.try_time(substring(q.hours from '^\s*(\d{1,2}[:.]\d{2})'));
  v_ends   := quotes.try_time(substring(q.hours from '(\d{1,2}[:.]\d{2})\s*$'));
  if v_ends is not distinct from v_starts then v_ends := null; end if;

  insert into events.events as ev
    (title, event_date, starts_at, ends_at, status, visibility, event_type,
     source_module, source_id, owner_id)
  values
    (trim(q.customer_name ||
       case when q.event_type <> '' then ' — ' || q.event_type else '' end),
     q.event_date, v_starts, v_ends, v_status, 'internal',
     coalesce(nullif(q.event_type, ''), 'אירוע'), 'quotes', q.id, q.created_by)
  on conflict (source_module, source_id) where source_module is not null
  do update set
    title      = excluded.title,
    event_date = excluded.event_date,
    starts_at  = excluded.starts_at,
    ends_at    = excluded.ends_at,
    event_type = excluded.event_type,
    -- never resurrect past manual lifecycle moves (done/settled), and never
    -- touch visibility/notes/owner — those belong to the calendar side
    status = case when ev.status in ('done','settled') then ev.status
                  else excluded.status end
  returning ev.id, ev.xmax = 0 into v_event, v_new;

  if v_new then
    perform quotes.take_money(q.id, v_event);
  end if;
end; $$;

create or replace function quotes.project_event()
returns trigger language plpgsql security definer
set search_path = quotes, events, finance, public
as $$
begin
  if tg_op = 'DELETE' then
    -- an unsigned quote can be deleted; its projection goes with it entirely
    delete from events.events where source_module = 'quotes' and source_id = old.id;
    update finance.expected set status = 'cancelled'
    where source_module = 'quotes'
      and source_ref in (old.id::text || ':deposit', old.id::text || ':balance', old.id::text || ':extra')
      and status = 'open';
    return old;
  end if;
  perform quotes.project_quote(new);
  -- only at the moment it lets go of its date: a row finance opens again after that is finance's
  if tg_op = 'UPDATE' and quotes.holds_date(old) and not quotes.holds_date(new) then
    perform set_config('levyam.quote_lets_go', 'on', true);
    update finance.expected set status = 'cancelled'
    where source_module = 'quotes'
      and source_ref in (new.id::text || ':deposit', new.id::text || ':balance', new.id::text || ':extra')
      and status = 'open';
    perform set_config('levyam.quote_lets_go', '', true);
  end if;
  return new;
end; $$;

-- 40's, with the deposit due by the event's day.
create or replace function quotes.plan_money_for_quote(p_quote uuid)
returns void language plpgsql security definer
set search_path = quotes, events, finance, core, public
as $$
declare
  q         quotes.quotes%rowtype;
  v_event   uuid;
  v_deposit numeric(12,2);
  v_days    int;
  v_today   date := quotes.local_today();
begin
  if auth.uid() is not null and not core.has_permission('quotes.contracts') then
    raise exception 'permission denied';
  end if;

  select * into q from quotes.quotes where id = p_quote;
  if not found or q.final_price is null or q.final_price <= 0 then
    return;                                          -- no price, no money plan
  end if;

  v_event   := quotes.event_of(q.id);
  v_days    := coalesce((select (s.quote_defaults->>'deposit_due_days')::int
                         from quotes.settings s where s.id), 7);
  v_deposit := quotes.planned_deposit(q);

  -- Declare this a posting function for the duration of the two inserts, the
  -- same contract finance.record_payment() and pos.post_day() follow. Required
  -- since 54's finance.expected_guard(): 'events' is a quotes-OWNED category,
  -- so a write to it is only legitimate from here — and the guard must decide
  -- that from the GUC, never from the row's own source_module, which any
  -- finance.manage holder could set to 'quotes' themselves.
  perform set_config('levyam.finance_posting', 'on', true);

  if v_deposit > 0 then
    insert into finance.expected
      (direction, category, amount, due_date, reason, event_id, source_module, source_ref)
    values ('in', 'events', v_deposit, greatest(v_today, least(v_today + v_days, q.event_date)), 'deposit',
            v_event, 'quotes', q.id::text || ':deposit')
    on conflict (source_module, source_ref) where source_module is not null do nothing;
  end if;

  if q.final_price - v_deposit > 0 then
    insert into finance.expected
      (direction, category, amount, due_date, reason, event_id, source_module, source_ref)
    values ('in', 'events', q.final_price - v_deposit, q.event_date, 'balance',
            v_event, 'quotes', q.id::text || ':balance')
    on conflict (source_module, source_ref) where source_module is not null do nothing;
  end if;

  -- back off immediately: the GUC is transaction-local, and leaving it on would
  -- hand the rest of this transaction a free pass through both money guards
  perform set_config('levyam.finance_posting', '', true);
end; $$;

-- 40's, for the quotes that hold their date.
create or replace function quotes.backfill_events()
returns jsonb language plpgsql security definer
set search_path = quotes, events, finance, core, public
as $$
declare
  q           quotes.quotes%rowtype;
  v_projected int := 0;
  v_planned   int := 0;
begin
  if auth.uid() is not null and not core.has_permission('events.manage') then
    raise exception 'permission denied';
  end if;

  for q in select * from quotes.quotes loop
    perform quotes.project_quote(q);
    v_projected := v_projected + 1;

    if q.event_confirmed and quotes.holds_date(q) and q.status <> 'paid'
       and q.event_date >= quotes.local_today() and quotes.is_signed(q.id) then
      perform quotes.plan_money_for_quote(q.id);
      v_planned := v_planned + 1;
    end if;
  end loop;

  return jsonb_build_object('projected', v_projected, 'money_planned', v_planned);
end; $$;

-- A status set by hand that the quote's own history rules out.
create or replace function quotes.status_fits()
returns trigger language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
begin
  if new.status is not distinct from old.status then
    return new;
  end if;
  -- an old quote that kept only its totals would open as a new, empty one. (One with no total either
  -- is a draft of the old page that nothing was written in: it may be a draft again, and be built.)
  if old.final_price is not null and quotes.is_old_form(old.content, old.status) and not quotes.is_old_form(new.content, new.status) then
    raise exception 'הצעה מהמבנה הקודם אינה חוזרת לטיוטה — שינוי הוא הצעה חדשה / عرض من الشكل السابق لا يعود مسودة — التغيير عرض جديد';
  end if;
  if new.status in ('draft', 'sent', 'expired') and quotes.is_signed(new.id) then
    raise exception 'ההסכם של ההצעה נחתם — אפשר לסמן אותה כסוכמה או כנדחתה / وُقّعت اتفاقية العرض — يمكن تعليمه كمتفق عليه أو كمرفوض';
  end if;
  if new.status in ('draft', 'sent', 'expired') and new.paid_before is not null then
    raise exception 'ההצעה שולמה ועודכנה — אפשר לסמן אותה כסוכמה או כנדחתה / دُفع العرض وحُدّث — يمكن تعليمه كمتفق عليه أو كمرفوض';
  end if;
  if new.status = 'draft' and quotes.latest_version(new.id) is not null then
    raise exception 'ההצעה כבר פורסמה ללקוח ולא חוזרת לטיוטה — אפשר לסמן אותה כנשלחה / نُشر العرض للزبون ولا يعود مسودة — يمكن تعليمه كمُرسَل';
  end if;
  return new;
end
$$;
drop trigger if exists quotes_quotes_status_fits on quotes.quotes;
create trigger quotes_quotes_status_fits
  before update of status on quotes.quotes
  for each row execute function quotes.status_fits();

revoke all on function quotes.status_fits() from public, anon, authenticated;
revoke all on function quotes.expected_let_go() from public, anon, authenticated;
revoke all on function quotes.plan_money_for_quote(uuid) from public, anon, authenticated;
revoke all on function quotes.backfill_events() from public, anon, authenticated;
revoke all on function quotes.holds_date(quotes.quotes) from public, anon, authenticated;
revoke all on function quotes.project_quote(quotes.quotes) from public, anon, authenticated;
revoke all on function quotes.project_event() from public, anon, authenticated;

-- =====================================================================
-- schema/64_quotes_contract_template.sql
-- =====================================================================
-- =====================================================================
--  Lev Yam platform — QUOTES: the contract is built in the database
--  (shared-quote plan, stage 2; ADR 0084 decision 4)
--  Run AFTER 62_quotes_catalog.sql (it reads quotes.truthy). Idempotent.
--
--  Until now a contract was a row the browser inserted, from clauses
--  hard-coded in the client. From this file on:
--    * quotes.settings.contract_template holds the template the owner
--      edits in the module's settings: the company's name, the clauses,
--      the lines of "עיקרי ההסכם" the owner sets (fees, terms), who signs
--      for Lev Yam, and the customer's declaration. A write that is not
--      that shape is refused (a trigger), never stored and patched later.
--    * quotes.generate_contract(quote, mode) builds the contract from the
--      template and the quote, and keeps a copy of the quote as it stood —
--      נספח א׳, the appendix. 'create' makes it, and only if the quote has
--      none; on an unsigned contract 'rebuild' builds it again from the
--      template and 'refresh' keeps its text and refreshes only what comes
--      from the quote.
--    * quotes.save_contract_text(contract, clauses, facts) is the owner's
--      edit of one contract: its clauses, and the lines the template set.
--      What came from the quote is not editable — the quote is.
--    * The owner's signature is no longer copied into a contract when it
--      is generated (ADR 0084 decision 7): it joins at signing.
--
--  contracts.content, version 2 (a contract generated before this file has
--  no "v" and keeps the shape and the wording it was written in):
--    { "v": 2, "company", "customer", "signer", "declaration",
--      "clauses":  [{ "id", "title", "text" }],
--      "facts":    [{ "key", "label", "value", "note", "src": "quote" | "template" }],
--      "appendix": { the quote's document columns and its content } }
--
--  This file leaves direct writes to quotes.contracts open to a
--  'quotes.contracts' holder: the lockdown (73) closes them, so 73 is applied
--  again after this file.
--  No prices here: the fee lines are seeded empty and typed per tier.
-- =====================================================================

-- ---------------------------------------------------------------------
--  1) The shape of a template and of a contract's text. Each check raises;
--     none repairs. Limits are generous: the longest clause today is under
--     a thousand characters.
-- ---------------------------------------------------------------------
create or replace function quotes.is_text(v jsonb, lo integer, hi integer)
returns boolean language sql immutable
set search_path = pg_catalog
as $$
  select coalesce(jsonb_typeof(v) = 'string' and char_length(btrim(v #>> '{}')) >= lo
                  and char_length(v #>> '{}') <= hi, false)
$$;

-- The keys of the lines the quote fills (contract_quote_facts, in its order):
-- a template line may not take one. The one list; the owner screens' copy
-- (contract.ts) is held to it by the template vectors in rls_matrix.sql.
create or replace function quotes.contract_quote_keys()
returns text[] language sql immutable
set search_path = pg_catalog
as $$
  select array['customer', 'phone', 'email', 'eventDate', 'hours', 'eventType', 'guests', 'price', 'paymentTerms']
$$;

-- A line's value and note, in a template and in a contract's edit alike.
create or replace function quotes.fact_text_ok(f jsonb)
returns boolean language sql immutable
set search_path = pg_catalog, quotes
as $$
  select quotes.is_text(f -> 'value', 0, 300) and quotes.is_text(f -> 'note', 0, 300)
$$;

create or replace function quotes.assert_clauses(clauses jsonb)
returns void language plpgsql immutable
set search_path = pg_catalog, quotes
as $$
declare
  c jsonb;
begin
  if jsonb_typeof(clauses) is distinct from 'array'
     or jsonb_array_length(clauses) not between 1 and 60 then
    raise exception 'בהסכם בין סעיף אחד ל-60 סעיפים / في الاتفاقية بين بند واحد و60 بندًا';
  end if;
  for c in select e from jsonb_array_elements(clauses) e loop
    if jsonb_typeof(c) is distinct from 'object' or (c - 'id' - 'title' - 'text') <> '{}'::jsonb
       or jsonb_typeof(c -> 'id') is distinct from 'string' or (c ->> 'id') !~ '^[a-z0-9_-]{1,40}$'
       or not quotes.is_text(c -> 'title', 1, 200) or not quotes.is_text(c -> 'text', 1, 8000) then
      raise exception 'סעיף בהסכם צריך כותרת (עד 200 תווים) וטקסט (עד 8,000 תווים) / كل بند يحتاج عنوانًا (حتى 200 حرف) ونصًّا (حتى 8,000 حرف)';
    end if;
  end loop;
  if (select count(distinct e ->> 'id') from jsonb_array_elements(clauses) e) <> jsonb_array_length(clauses) then
    raise exception 'שני סעיפים בהסכם נושאים אותו מזהה / بندان في الاتفاقية يحملان المعرّف نفسه';
  end if;
end
$$;

-- The lines of "עיקרי ההסכם" a template sets. The keys the quote fills are
-- reserved: a template line may not pose as one of them.
create or replace function quotes.assert_template_facts(facts jsonb)
returns void language plpgsql immutable
set search_path = pg_catalog, quotes
as $$
declare
  f jsonb;
begin
  if jsonb_typeof(facts) is distinct from 'array' or jsonb_array_length(facts) > 30 then
    raise exception 'בעיקרי ההסכם עד 30 שורות / في أهم بنود الاتفاقية حتى 30 سطرًا';
  end if;
  for f in select e from jsonb_array_elements(facts) e loop
    if jsonb_typeof(f) is distinct from 'object' or (f - 'key' - 'label' - 'value' - 'note') <> '{}'::jsonb
       or jsonb_typeof(f -> 'key') is distinct from 'string' or (f ->> 'key') !~ '^[A-Za-z][A-Za-z0-9_]{0,39}$'
       or (f ->> 'key') = any (quotes.contract_quote_keys())
       or not quotes.is_text(f -> 'label', 1, 120) or not quotes.fact_text_ok(f) then
      raise exception 'שורה בעיקרי ההסכם צריכה שם (עד 120 תווים), וערך והערה של עד 300 תווים / كل سطر يحتاج اسمًا (حتى 120 حرفًا) وقيمة وملاحظة حتى 300 حرف';
    end if;
  end loop;
  if (select count(distinct e ->> 'key') from jsonb_array_elements(facts) e) <> jsonb_array_length(facts) then
    raise exception 'שתי שורות בעיקרי ההסכם נושאות אותו מזהה / سطران يحملان المعرّف نفسه';
  end if;
end
$$;

-- '{}' is a template nobody filled yet: it is stored, and generating from it is refused.
create or replace function quotes.assert_contract_template(t jsonb)
returns void language plpgsql immutable
set search_path = pg_catalog, quotes
as $$
begin
  if t = '{}'::jsonb then
    return;
  end if;
  if jsonb_typeof(t) is distinct from 'object'
     or (t - 'company' - 'clauses' - 'facts' - 'signer' - 'declaration') <> '{}'::jsonb
     or not quotes.is_text(t -> 'company', 1, 200) or not quotes.is_text(t -> 'signer', 0, 120)
     or not quotes.is_text(t -> 'declaration', 1, 2000) then
    raise exception 'תבנית ההסכם צריכה שם חברה (עד 200 תווים), שם חותם (עד 120) והצהרת לקוח (עד 2,000) / قالب الاتفاقية يحتاج اسم الشركة (حتى 200 حرف) واسم الموقّع (حتى 120) وتصريح الزبون (حتى 2,000)';
  end if;
  perform quotes.assert_clauses(t -> 'clauses');
  perform quotes.assert_template_facts(t -> 'facts');
end
$$;

-- SECURITY DEFINER for one reason: the checks above are not executable by a
-- client role, and a trigger function calls what it calls as the writer. It
-- reads NEW and raises; it writes nothing.
create or replace function quotes.check_contract_template()
returns trigger language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
begin
  if tg_op = 'INSERT' or new.contract_template is distinct from old.contract_template then
    perform quotes.assert_contract_template(new.contract_template);
  end if;
  return new;
end
$$;

drop trigger if exists quotes_settings_template_check on quotes.settings;
create trigger quotes_settings_template_check
  before insert or update on quotes.settings
  for each row execute function quotes.check_contract_template();

-- ---------------------------------------------------------------------
--  2) The template every tier starts with: the standing clauses, in the
--     customer page's words — "לב ים" and "הלקוח" (defined in the contract's
--     opening line), "עיקרי ההסכם" for what used to be the details table
--     (owner, 2026-12-17). Written only into a template nobody filled: one
--     the owner edited on a tier is kept. The fee lines are empty on purpose.
-- ---------------------------------------------------------------------
update quotes.settings
set contract_template = jsonb_build_object(
    'company', 'גיסר אל פז בע״מ',
    'signer', 'אור כהן',
    'declaration', 'אני מאשר/ת כי קראתי את ההסכם, הבנתי את תנאיו, אני מסכים/ה להם ומתחייב/ת לפעול לפיהם. ידוע לי כי הפרה של תנאי מהותי עשויה להביא להפסקת האירוע לאלתר וללא החזר כספי.',
    'clauses', jsonb_build_array(
      jsonb_build_object('id', 'k1', 'title', 'מטרת ההסכם והגדרות',
        'text', 'הסכם זה מסדיר את תנאי שכירות המתחם ושימוש בו לצורך אירוע חד-פעמי של הלקוח, כמפורט בעיקרי ההסכם. הלקוח מתחייב להשתמש במתחם באופן סביר, אחראי, ובכפוף להוראות הסכם זה והדין, ולוודא התנהלות מכבדת, שקטה ובטוחה של האירוע לכל אורכו.'),
      jsonb_build_object('id', 'k2', 'title', 'תקופת השכירות ומהות השימוש',
        'text', 'השכרת המתחם הינה לתקופה המפורטת בעיקרי ההסכם, ולמטרת האירוע כפי שמופיעה בעיקרי ההסכם. הלקוח מתחייב להימנע מכל שימוש החורג ממטרת האירוע או שאינו תואם את אופיו של המתחם.'),
      jsonb_build_object('id', 'k3', 'title', 'תמורה, תשלום ואיחור בפינוי',
        'text', 'תמורת השכירות עבור האירוע ותנאי התשלום מפורטים בעיקרי ההסכם. לא ייחשב המתחם כמוזמן/מאושר סופית אלא לאחר קבלת אישור מלב ים על ביצוע התשלום. איחור בפינוי המתחם מעבר לזמן החסד הקבוע בעיקרי ההסכם יחייב את הלקוח בתוספת תשלום בהתאם לעיקרי ההסכם, וזאת בנוסף לכל סעד אחר העומד ללב ים.'),
      jsonb_build_object('id', 'k4', 'title', 'מספר משתתפים',
        'text', 'השכירות הינה עבור מספר המשתתפים כפי שמופיע בעיקרי ההסכם, ועד לתקרה הקבועה בהסכם זה. הלקוח מתחייב שלא לחרוג ממספר המשתתפים המאושר. כל חריגה ממספר המשתתפים המאושר מחייבת אישור מראש ובכתב של לב ים, ולב ים רשאית להתנות זאת בתשלום נוסף ו/או בהוספת אבטחה/פיקוח/סידורי תפעול.'),
      jsonb_build_object('id', 'k5', 'title', 'כיבוד קהילת הדייגים והסביבה',
        'text', 'הלקוח מצהיר כי ידוע לו שהמתחם ממוקם בסמוך ובתוך מרחב של קהילת דייגים פעילה, לרבות ציוד עבודה, סירות, רשתות ומרחבי פעילות. הלקוח מתחייב לנהוג בכבוד ובאחריות כלפי הדייגים, סביבתם ורכושם, ולהבטיח שהתנהגות אורחיו תהיה מכבדת ושקטה ככל הנדרש. אין לגעת, להזיז, לעשות שימוש, או להיכנס לשטחי עבודה/אחסון של דייגים או כל גורם מקומי, אלא אם ניתנה לכך הסכמה מפורשת מלב ים. הלקוח מתחייב כי השימוש יתבצע אך ורק בגבולות המתחם, ולא תתבצע כניסה/עלייה על סירות, רשתות, מזחים ו/או אזורי עבודה וציוד, אלא באישור מפורש מראש ובכתב של לב ים. כל התנהגות פוגענית, אלימה, מסכנת, או מפריעה באופן חריג – תיחשב הפרה יסודית, ותאפשר ללב ים להפסיק את האירוע באופן מיידי, ללא החזר כספי.'),
      jsonb_build_object('id', 'k6', 'title', 'חניה וגישה למתחם',
        'text', 'החניה תתבצע אך ורק בחניון הציבורי הגדול בכניסה לכפר הדייגים. חל איסור על חניה בשטחי עבודה של דייגים, חסימת צירים, חסימת דרך מעבר, או הפרעה לתנועה המקומית. הלקוח יישא באחריות לכל קנס, גרירה, נזק או מחלוקת שתיגרם עקב חניה אסורה של מוזמניו. הלקוח מתחייב לוודא שמוזמניו שומרים על נתיבי מעבר פנויים, אינם מתקרבים לאזורי עבודה, ואינם מסכנים את פעילות הדייגים והקהילה.'),
      jsonb_build_object('id', 'k7', 'title', 'בטיחות, רחצה בים ואחריות',
        'text', 'הלקוח מאשר כי ידוע לו שאין במתחם ו/או בסביבתו שירותי הצלה, וכי מדובר באזור טבעי העלול להיות מסוכן. הלקוח מתחייב כי במהלך האירוע לא תתאפשר רחצה בים, כניסה למים, או פעילות ימית מכל סוג על ידי מוזמניו. מבלי לגרוע מן האמור, הלקוח נושא באחריות מלאה ובלעדית לשלום אורחיו, לרבות קטינים, וידאג להשגחה מותאמת בהתאם לאופי האירוע והרכב המשתתפים. הלקוח פוטר את לב ים מכל אחריות לכל נזק גוף ו/או רכוש, לרבות פציעה, החלקה, טביעה, חתכים, כוויות, וכל אירוע בטיחותי, ככל שאינו נובע מרשלנות חמורה או מעשה מכוון של לב ים.'),
      jsonb_build_object('id', 'k8', 'title', 'איסור אלכוהול',
        'text', 'חל איסור מוחלט על הכנסת אלכוהול למתחם, הגשת אלכוהול, או צריכת אלכוהול במתחם ו/או בסביבתו הקרובה במהלך האירוע. הלקוח מתחייב להבהיר תנאי זה למוזמנים מראש ולפקח על יישומו בפועל. הפרת סעיף זה תיחשב הפרה יסודית המזכה את לב ים בהפסקת האירוע באופן מיידי, ללא החזר כספי.'),
      jsonb_build_object('id', 'k9', 'title', 'איסור הכנסת ציוד מסוכן',
        'text', 'חל איסור מוחלט על הכנסת והפעלת ציוד ו/או חומרים מסוכנים במתחם ו/או בסביבתו, לרבות (אך לא רק): נרגילות, זיקוקים, נפצים, גזיות, מנגלים, גרילים, מדורות, בלוני גז, אש פתוחה, חומרים דליקים וכל ציוד העלול לסכן אדם או רכוש. חל איסור להביא למתחם בעלי חיים ו/או להפעיל רחפנים, אלא אם ניתן לכך אישור מראש ובכתב של לב ים. הפרת סעיף זה תיחשב הפרה יסודית ותאפשר ללב ים להפסיק את האירוע באופן מיידי וללא החזר כספי.'),
      jsonb_build_object('id', 'k10', 'title', 'רעש, מוזיקה והתנהלות באירוע',
        'text', 'השימוש במוזיקה ו/או ציוד הגברה יתבצע בעוצמה סבירה ובהתאם לחוק, לרבות חוקי עזר עירוניים והנחיות לב ים. הלקוח מתחייב שלא להביא ו/או להפעיל במתחם, ללא אישור מראש ובכתב של לב ים, ציוד הגברה בעוצמה חריגה, רמקולים מקצועיים ו/או שירותי DJ/הפקה מקצועיים. מבלי לגרוע מהוראות הסכם זה, לב ים רשאית בכל עת, לפי שיקול דעתה ובמידת הצורך, להורות על הפסקת מוזיקה/הנמכת עוצמה/ניתוק ציוד ו/או כל פעולה סבירה אחרת לצורך שמירה על הסדר והבטיחות, והדבר לא ייחשב כהפרת התחייבויותיה. אי-ציות לדרישת לב ים בעניין רעש ייחשב הפרה יסודית.'),
      jsonb_build_object('id', 'k11', 'title', 'ניקיון, סדר ופינוי פסולת',
        'text', 'הלקוח מתחייב להשיב את המתחם בסיום האירוע כשהוא נקי, מסודר וללא פסולת, לרבות שיירי אוכל, בקבוקים, כלים, בדלי סיגריות וכיוצ״ב. במקרה של אי-פינוי פסולת או השארת לכלוך חריג – יחויב הלקוח בדמי ניקיון חריג בסכום הקבוע בעיקרי ההסכם, וזאת בנוסף לכל חיוב בגין נזק אם נגרם. לב ים רשאית לקזז חיובים אלה מהפיקדון (ככל שנגבה) ו/או לחייב את אמצעי התשלום של הלקוח בהתאם להסכמה שניתנה בעת ההזמנה.'),
      jsonb_build_object('id', 'k12', 'title', 'פיקדון ונזקים',
        'text', 'הלקוח אחראי לכל נזק שייגרם במהלך האירוע, לרבות לציוד, לתשתיות, לריהוט, לצמחייה ולכל רכוש המצוי במתחם או בסביבתו הקרובה. פיקדון (ככל שנגבה) ותנאי החזרתו מפורטים בעיקרי ההסכם. ככל שיתגלו נזקים, לב ים תהיה רשאית לקזז את עלות התיקון מהפיקדון, ואם עלות התיקון גבוהה מסכום הפיקדון – הלקוח ישלים את ההפרש בתוך 7 ימים ממסירת דרישה.'),
      jsonb_build_object('id', 'k13', 'title', 'ספקים חיצוניים',
        'text', 'ככל שהלקוח מבקש להכניס למתחם ספקים חיצוניים (לרבות קייטרינג, צילום, מפעילים, שירותי הגברה/תאורה וכיו״ב) – הדבר יתאפשר רק בתיאום מראש ובכתב עם לב ים. הלקוח יישא באחריות מלאה להתנהלותם של הספקים ולכל נזק שייגרם על ידם.'),
      jsonb_build_object('id', 'k14', 'title', 'שיפוי בגין נזק לצדדים שלישיים',
        'text', 'הלקוח מתחייב לשפות ולפצות את לב ים, מיד עם דרישתה הראשונה, בגין כל נזק, הפסד, הוצאה, דרישה או תביעה של צד שלישי (לרבות אורחים, ספקים, דייגים או כל גורם אחר), אשר נובעים ממעשה או מחדל של הלקוח ו/או מי מאורחיו ו/או מי מטעמו במהלך האירוע. הלקוח מצהיר ומתחייב כי הוא אחראי באופן מלא לכל פעולה ו/או מחדל של אורחיו ו/או ספקיו ו/או מי מטעמו, והם ייחשבו לעניין הסכם זה כאילו נעשו על ידו. אין באמור כדי לגרוע מכל זכות אחרת העומדת ללב ים לפי הסכם זה ו/או לפי דין.'),
      jsonb_build_object('id', 'k15', 'title', 'צילום ותיעוד האירוע',
        'text', 'הלקוח מאשר כי לב ים ו/או מי מטעמה רשאית לצלם ולתעד במהלך האירוע (צילום סטילס ו/או וידאו), לרבות את המתחם, האווירה, והמשתתפים, והכול בהתאם לדין. הלקוח נותן ללב ים אישור בלתי חוזר לעשות שימוש בצילומים לצרכי פרסום, שיווק וקידום עסקי של לב ים, לרבות באתר אינטרנט, רשתות חברתיות, חומרי פרסום והצגת תיק עבודות, ללא תמורה ללקוח. ככל שהלקוח מבקש שלא ייעשה שימוש בצילומים הכוללים צילום תקריב של אורחים מזוהים, עליו להודיע ללב ים בכתב מראש, ולב ים תפעל במידת האפשר לכבד בקשה זו.'),
      jsonb_build_object('id', 'k16', 'title', 'ביטול ודחייה',
        'text', 'ביטול עסקה יתבצע בהתאם לדין ובכפוף להוראות תקנות הגנת הצרכן, ככל שהן חלות על ההתקשרות. דמי הביטול והתנאים לשינוי המועד הם לפי מדיניות הביטול שבהצעה המצורפת להסכם זה (נספח א׳). במקרה של תנאי מזג אוויר קיצוניים ו/או הנחיות ביטחוניות ו/או נסיבות שאינן בשליטת לב ים, רשאית לב ים לדחות את האירוע, ובמידת האפשר יתואם מועד חלופי – ללא התחייבות מצד לב ים לזמינות.'),
      jsonb_build_object('id', 'k17', 'title', 'הפסקת האירוע',
        'text', 'לב ים רשאית להפסיק את האירוע באופן מיידי במקרה של הפרה יסודית, לרבות (אך לא רק): אלכוהול, אלימות/ריב, פגיעה בדייגים/ברכוש, חריגה משמעותית ממספר המשתתפים, רעש חריג, אי-ציות להנחיות בטיחות. לב ים רשאית להתנות את המשך קיום האירוע בכך שהאירוע מתנהל באופן סביר, שקט ובטוח, ובהתאם להנחיותיה בזמן אמת. במקרה של הפסקת האירוע, הלקוח לא יהיה זכאי להחזר כספי, ולב ים תהיה רשאית לדרוש פינוי מיידי של המתחם.'),
      jsonb_build_object('id', 'k18', 'title', 'שונות',
        'text', 'הסכם זה מהווה את מלוא ההסכמות בין הצדדים, וכל שינוי בו ייעשה בכתב בלבד. אי-אכיפת זכות כלשהי לא תיחשב כוויתור עליה. לב ים אינה אחראית לאובדן, גניבה או נזק לרכוש אישי של הלקוח ו/או אורחיו ו/או ספקיו במהלך האירוע ובסביבת המתחם. סמכות השיפוט הבלעדית לכל מחלוקת תהא לבית המשפט המוסמך במחוז חיפה.')
    ),
    'facts', jsonb_build_array(
      jsonb_build_object('key', 'guestsCap', 'label', 'תקרת משתתפים', 'value', '30', 'note', 'אלא אם אושר אחרת מראש ובכתב'),
      jsonb_build_object('key', 'deposit', 'label', 'פיקדון (אם נגבה)', 'value', '', 'note', 'אופציונלי'),
      jsonb_build_object('key', 'depositReturn', 'label', 'מועד החזר פיקדון', 'value', '7 ימים', 'note', 'בכפוף לבדיקה שאין נזק'),
      jsonb_build_object('key', 'cleaningFee', 'label', 'דמי ניקיון חריג', 'value', '', 'note', ''),
      jsonb_build_object('key', 'gracePeriod', 'label', 'זמן חסד לפינוי', 'value', '30 דקות', 'note', ''),
      jsonb_build_object('key', 'lateFee', 'label', 'דמי איחור בפינוי', 'value', '', 'note', 'לכל חצי שעה או חלק ממנה')
    ))
where id and contract_template = '{}'::jsonb;

-- One cancellation rule, the quote's (ADR 0096): a template seeded before that decision still states
-- one of its own. Only that sentence, as it was seeded; a wording the owner changed stays.
update quotes.settings
set contract_template = replace(contract_template::text,
      'ביטול בתוך פחות מ-7 ימי עבודה ממועד האירוע יחייב את הלקוח בדמי ביטול בשיעור 50% מסכום ההזמנה.',
      'דמי הביטול והתנאים לשינוי המועד הם לפי מדיניות הביטול שבהצעה המצורפת להסכם זה (נספח א׳).')::jsonb
where id and contract_template::text like '%ביטול בתוך פחות מ-7 ימי עבודה ממועד האירוע יחייב את הלקוח בדמי ביטול בשיעור 50% מסכום ההזמנה.%';

-- ---------------------------------------------------------------------
--  3) What a contract takes from its quote
-- ---------------------------------------------------------------------
-- The lines of "עיקרי ההסכם" the quote fills, in the contract's language
-- (Hebrew). A detail the quote does not hold gets no line.
create or replace function quotes.contract_quote_facts(q quotes.quotes)
returns jsonb language sql stable
set search_path = pg_catalog, quotes
as $$
  select coalesce(jsonb_agg(jsonb_build_object('key', key, 'label', label, 'value', btrim(value), 'note', '', 'src', 'quote')
                            order by ord) filter (where coalesce(btrim(value), '') <> ''), '[]'::jsonb)
  from (select coalesce(q.final_price, q.subtotal) as amount) a,
  lateral (values
      (1, 'customer',  'שם הלקוח',       q.customer_name),
      (2, 'phone',     'טלפון',           q.phone),
      (3, 'email',     'דוא״ל',           q.email),
      (4, 'eventDate', 'תאריך האירוע',    to_char(q.event_date, 'DD/MM/YYYY')),
      (5, 'hours',     'שעות האירוע',     q.hours),
      (6, 'eventType', 'סוג האירוע',      q.event_type),
      (7, 'guests',    'מספר משתתפים',    q.guests),
      (8, 'price',     'התמורה',
          case when a.amount > 0 then
            to_char(a.amount, case when a.amount = trunc(a.amount) then 'FM999,999,999,990' else 'FM999,999,999,990.00' end)
            || ' ₪ ' || case when quotes.truthy(q.content -> 'tweaks' -> 'showVat', true)
                             then '(כולל מע״מ)' else '(לא כולל מע״מ)' end
          end),
      (9, 'paymentTerms', 'תנאי תשלום',
          case when a.amount > 0 then
            case when q.deposit_pct > 0 then 'מקדמה ' || trim_scale(q.deposit_pct)::text || '% בהזמנה, היתרה ביום האירוע'
                 when q.deposit_pct = 0 then 'התשלום המלא ביום האירוע'
                 else 'מקדמה בהזמנה, היתרה ביום האירוע' end
          end)
  ) as v(ord, key, label, value)
$$;

-- The quote as it stood: what its printed sheet is drawn from.
create or replace function quotes.contract_appendix(q quotes.quotes)
returns jsonb language sql stable
set search_path = pg_catalog
as $$
  select jsonb_build_object(
    'quote_number', q.quote_number, 'issue_date', q.issue_date,
    'customer_name', q.customer_name, 'contact_person', q.contact_person,
    'phone', q.phone, 'email', q.email,
    'event_type', q.event_type, 'event_date', q.event_date, 'hours', q.hours, 'guests', q.guests,
    'content', q.content,
    'subtotal', q.subtotal, 'discount_pct', q.discount_pct, 'final_price', q.final_price,
    'vat_rate', q.vat_rate, 'deposit_pct', q.deposit_pct)
$$;

-- The template's lines as a contract takes them, from the template or from a contract that has them
-- (there beside the quote's own, which are left out). The guest limit is never under the guests the
-- quote is for (ADR 0096): the two stand side by side in what the customer signs.
create or replace function quotes.contract_template_facts(p_facts jsonb, p_guests text)
returns jsonb language sql immutable
set search_path = pg_catalog
as $$
  select coalesce(jsonb_agg(f || '{"src": "template"}'::jsonb
           || case when f ->> 'key' = 'guestsCap'
                    and case when btrim(f ->> 'value') ~ '^[0-9]{1,6}$' and btrim(p_guests) ~ '^[0-9]{1,6}$'
                             then btrim(p_guests)::integer > btrim(f ->> 'value')::integer else false end
                   then jsonb_build_object('value', btrim(p_guests)) else '{}'::jsonb end
           order by ord), '[]'::jsonb)
  from jsonb_array_elements(p_facts) with ordinality as e(f, ord)
  where coalesce(f ->> 'src', 'template') = 'template'
$$;

-- What a contract takes from its quote: the quote as it is stored. 67 redefines
-- this — a published quote's contract takes the version both sides approved.
create or replace function quotes.contract_basis(q quotes.quotes)
returns quotes.quotes language sql stable
set search_path = pg_catalog
as $$
  select q
$$;

-- ---------------------------------------------------------------------
--  4) Generating, and the owner's edit of one contract. Both are definer
--     functions that check the caller's permission themselves and take
--     nothing on trust but the ids: the text comes from the settings row
--     and the quote row.
-- ---------------------------------------------------------------------
-- A contract as refreshing it from its quote would leave it: its clauses and the
-- lines the template set stay as they are (the owner may have edited them); what
-- the quote fills — its lines and the appendix — is taken again from the basis.
create or replace function quotes.refreshed_content(p_content jsonb, b quotes.quotes)
returns jsonb language sql stable
set search_path = pg_catalog, quotes
as $$
  select p_content || jsonb_build_object(
    'customer', b.customer_name,
    'facts', quotes.contract_quote_facts(b) || quotes.contract_template_facts(p_content -> 'facts', b.guests),
    'appendix', quotes.contract_appendix(b))
$$;

-- p_mode:
--   'create'  — a contract for a quote that has none; a quote that has one is
--               refused (a screen that had not seen it must not overwrite it).
--   'rebuild' — the template's text again, in place of this contract's.
--   'refresh' — only what the quote fills (refreshed_content).
-- A contract that was already sent returns to draft either way: what was sent
-- is no longer what it says. The building itself checks no permission: the
-- owner's door below does, and so does whatever else calls it (67: the moment
-- both sides agreed).
create or replace function quotes.build_contract(p_quote uuid, p_mode text)
returns quotes.contracts language plpgsql
set search_path = pg_catalog, quotes
as $$
declare
  q     quotes.quotes;
  b     quotes.quotes;
  c     quotes.contracts;
  t     jsonb;
  made  jsonb;
begin
  if p_mode is null or p_mode not in ('create', 'rebuild', 'refresh') then
    raise exception 'אופן בנייה לא מוכר / طريقة إنشاء غير معروفة: %', p_mode;
  end if;
  select * into q from quotes.quotes where id = p_quote for update;
  if not found then
    raise exception 'ההצעה לא נמצאה / لم يُعثر على العرض';
  end if;
  select * into c from quotes.contracts where quote_id = p_quote for update;
  if c.status = 'signed' then
    raise exception 'הסכם זה כבר נחתם — לא ניתן לשנות אותו. / هذه الاتفاقية موقّعة ولا يمكن تغييرها.';
  end if;
  if p_mode = 'create' and c.id is not null then
    raise exception 'להצעה הזו כבר יש הסכם — פתחו אותו / لهذا العرض اتفاقية — افتحوها';
  end if;
  if p_mode <> 'create' and c.id is null then
    raise exception 'להצעה הזו אין הסכם עדיין / لا توجد لهذا العرض اتفاقية بعد';
  end if;
  b := quotes.contract_basis(q);

  if p_mode = 'refresh' then
    if c.content ->> 'v' is distinct from '2' then
      raise exception 'ההסכם הזה נכתב בתבנית הקודמת — הפיקו אותו מחדש / هذه الاتفاقية مكتوبة بالقالب السابق — أنشئوها من جديد';
    end if;
    made := quotes.refreshed_content(c.content, b);
  else
    select s.contract_template into t from quotes.settings s where s.id;
    if t is null or t = '{}'::jsonb then
      raise exception 'תבנית ההסכם ריקה — מלאו אותה בהגדרות / قالب الاتفاقية فارغ — املؤوه في الإعدادات';
    end if;
    made := jsonb_build_object(
      'v', 2,
      'company', t -> 'company', 'customer', b.customer_name,
      'signer', t -> 'signer', 'declaration', t -> 'declaration',
      'clauses', t -> 'clauses',
      'facts', quotes.contract_quote_facts(b) || quotes.contract_template_facts(t -> 'facts', b.guests),
      'appendix', quotes.contract_appendix(b));
  end if;

  if c.id is null then
    insert into quotes.contracts (quote_id, content) values (p_quote, made) returning * into c;
  else
    update quotes.contracts
    set content = made, status = 'draft', sent_date = null, generated_date = current_date
    where id = c.id
    returning * into c;
  end if;
  return c;
end
$$;

-- The owner's door. Building reads the whole quote, so it needs quotes.view as
-- well: the appendix is the quote's details and prices.
drop function if exists quotes.generate_contract(uuid, boolean);
create or replace function quotes.generate_contract(p_quote uuid, p_mode text default 'create')
returns quotes.contracts language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
begin
  perform core.require('quotes.contracts');
  perform core.require('quotes.view');
  return quotes.build_contract(p_quote, p_mode);
end
$$;

-- p_facts: [{ "key", "value", "note" }] for lines the template set; a key the
-- contract does not hold, or one the quote fills, is refused. It returns the
-- whole contract, appendix included, so it needs quotes.view as well.
create or replace function quotes.save_contract_text(p_contract uuid, p_clauses jsonb, p_facts jsonb)
returns quotes.contracts language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
declare
  c     quotes.contracts;
  edits jsonb;
  facts jsonb;
begin
  perform core.require('quotes.contracts');
  perform core.require('quotes.view');
  select * into c from quotes.contracts where id = p_contract for update;
  if not found then
    raise exception 'ההסכם לא נמצא / لم يُعثر على الاتفاقية';
  end if;
  if c.status = 'signed' then
    raise exception 'הסכם זה כבר נחתם — לא ניתן לשנות אותו. / هذه الاتفاقية موقّعة ولا يمكن تغييرها.';
  end if;
  if c.content ->> 'v' is distinct from '2' then
    raise exception 'ההסכם הזה נכתב בתבנית הקודמת — הפיקו אותו מחדש / هذه الاتفاقية مكتوبة بالقالب السابق — أنشئوها من جديد';
  end if;
  perform quotes.assert_clauses(p_clauses);
  if jsonb_typeof(p_facts) is distinct from 'array' or jsonb_array_length(p_facts) > 30 then
    raise exception 'בעיקרי ההסכם עד 30 שורות / في أهم بنود الاتفاقية حتى 30 سطرًا';
  end if;

  if exists (select 1 from jsonb_array_elements(p_facts) p
             where jsonb_typeof(p) is distinct from 'object' or (p - 'key' - 'value' - 'note') <> '{}'::jsonb
                or jsonb_typeof(p -> 'key') is distinct from 'string' or not quotes.fact_text_ok(p)
                or not exists (select 1 from jsonb_array_elements(c.content -> 'facts') f
                               where f ->> 'key' = p ->> 'key' and f ->> 'src' = 'template')) then
    raise exception 'אפשר לשנות רק ערך והערה (עד 300 תווים) של שורה שהתבנית קבעה / يمكن تغيير القيمة والملاحظة فقط (حتى 300 حرف) لسطر حدّده القالب';
  end if;
  -- one edit per key (a key sent twice: the last one)
  edits := coalesce((select jsonb_object_agg(p ->> 'key', p) from jsonb_array_elements(p_facts) p), '{}'::jsonb);
  facts := coalesce((select jsonb_agg(case when f ->> 'src' = 'template' and edits ? (f ->> 'key')
                                           then f || jsonb_build_object('value', edits -> (f ->> 'key') -> 'value',
                                                                        'note', edits -> (f ->> 'key') -> 'note')
                                           else f end order by ord)
                     from jsonb_array_elements(c.content -> 'facts') with ordinality as e(f, ord)), '[]'::jsonb);

  update quotes.contracts
  set content = content || jsonb_build_object('clauses', p_clauses, 'facts', facts),
      status = 'draft', sent_date = null
  where id = c.id
  returning * into c;
  return c;
end
$$;

-- ---------------------------------------------------------------------
--  5) Grants — born revoked (revoke-before-grant, 30_quotes.sql). The two
--     doors are for a signed-in user and check 'quotes.contracts' inside;
--     everything else is called by them or by the trigger alone.
-- ---------------------------------------------------------------------
revoke all on function quotes.is_text(jsonb, integer, integer) from public, anon, authenticated;
revoke all on function quotes.contract_quote_keys() from public, anon, authenticated;
revoke all on function quotes.fact_text_ok(jsonb) from public, anon, authenticated;
revoke all on function quotes.assert_clauses(jsonb) from public, anon, authenticated;
revoke all on function quotes.assert_template_facts(jsonb) from public, anon, authenticated;
revoke all on function quotes.assert_contract_template(jsonb) from public, anon, authenticated;
revoke all on function quotes.check_contract_template() from public, anon, authenticated;
revoke all on function quotes.contract_quote_facts(quotes.quotes) from public, anon, authenticated;
revoke all on function quotes.contract_appendix(quotes.quotes) from public, anon, authenticated;
revoke all on function quotes.contract_template_facts(jsonb, text) from public, anon, authenticated;
revoke all on function quotes.contract_basis(quotes.quotes) from public, anon, authenticated;
revoke all on function quotes.refreshed_content(jsonb, quotes.quotes) from public, anon, authenticated;
revoke all on function quotes.build_contract(uuid, text) from public, anon, authenticated;

revoke all on function quotes.generate_contract(uuid, text) from public, anon, authenticated;
grant execute on function quotes.generate_contract(uuid, text) to authenticated;
revoke all on function quotes.save_contract_text(uuid, jsonb, jsonb) from public, anon, authenticated;
grant execute on function quotes.save_contract_text(uuid, jsonb, jsonb) to authenticated;

-- ---------------------------------------------------------------------
--  6) Reading a contract needs quotes.view (ARCHITECTURE §2: contract content
--     is read at quotes.view). 30_quotes.sql gave quotes.contracts one FOR ALL
--     policy, and a FOR ALL policy grants SELECT too: a role with contracts
--     but not view read every contract, and from this file on a contract
--     holds its quote whole — the appendix. The write policy is split into
--     insert / update / delete, so reading is the select policy's alone.
--     (Re-running 30_quotes.sql would bring the FOR ALL policy back; run this
--     file after it, as the file order does.)
-- ---------------------------------------------------------------------
drop policy if exists "quotes_contracts_write"  on quotes.contracts;
drop policy if exists "quotes_contracts_insert" on quotes.contracts;
drop policy if exists "quotes_contracts_update" on quotes.contracts;
drop policy if exists "quotes_contracts_delete" on quotes.contracts;
create policy "quotes_contracts_insert" on quotes.contracts for insert to authenticated
  with check ((select core.has_permission('quotes.contracts')));
create policy "quotes_contracts_update" on quotes.contracts for update to authenticated
  using ((select core.has_permission('quotes.contracts')))
  with check ((select core.has_permission('quotes.contracts')));
create policy "quotes_contracts_delete" on quotes.contracts for delete to authenticated
  using ((select core.has_permission('quotes.contracts')));

-- =====================================================================
-- schema/65_quotes_share.sql
-- =====================================================================
-- =====================================================================
--  Lev Yam platform — QUOTES: published versions and the private link
--  (the shared quote, stage 3). Run AFTER 64_quotes_contract_template.sql.
--  Idempotent; safe to re-run. One management-API call per tier.
--  Plan: docs/plans/quotes-shared-document.md · ADR 0083.
--
--    * quotes.quote_versions — what the customer sees: a copy of the quote,
--      made by the database when the owner publishes, never changed after.
--      The working copy (quotes.quotes) is never shown through the link.
--      A version holds no phone and no e-mail: the customer never sees them.
--    * quotes.share_links — one private link per quote: a random token, on
--      or off, replaced on request. The link holder is the customer; there
--      is no account (ADR 0083).
--    * quotes.link_rate — per-minute counters that cap how often the link
--      can be asked for: per caller and per address asked for. Guessing an
--      address is not what they stop — 122 random bits do that — but one
--      caller asking too often, and one link asked too often.
--    * quotes.quotes.valid_until — the quote's "valid until" date, set at the
--      first publish (settings.validity_days, 14 by default) and moved by
--      quotes.extend_validity, also after it passed.
--    * quotes.settings.sharing_enabled — the switch for every link at once.
--      Off by default, and off in production until the community-tiers
--      decision is written (ADR 0095): a link then answers like an unknown one.
--
--  Who may do what:
--    * publishing, the link and the validity: quotes.manage, through the
--      three functions below — they also need quotes.view, because each one
--      returns or copies the whole quote;
--    * reading versions: quotes.view; reading a link (its token is the key to
--      the customer's page): quotes.manage and quotes.view;
--    * quotes.link_view / quotes.link_seen: service_role only — the quote-link
--      Edge Function is the one way in from outside, and it passes the token
--      and a keyed hash of the caller (never the address) and nothing else.
--  Neither table is writable by any client role: rows are written by the
--  functions alone, and a version is never updated.
-- =====================================================================

-- ---------------------------------------------------------------------
--  1) Columns
-- ---------------------------------------------------------------------
alter table quotes.settings add column if not exists sharing_enabled boolean not null default false;
alter table quotes.settings add column if not exists validity_days integer not null default 14;
do $$
begin
  alter table quotes.settings add constraint quotes_settings_validity_days_range
    check (validity_days between 1 and 365);
exception when duplicate_object then null;
end $$;

alter table quotes.quotes add column if not exists valid_until date;
-- a day the customer's page can read (yyyy-mm-dd): the functions set at most a year ahead,
-- and this holds a direct write to the same bound of sense
do $$
begin
  alter table quotes.quotes add constraint quotes_quotes_valid_until_range
    check (valid_until between date '2020-01-01' and date '2999-12-31');
exception when duplicate_object then null;
end $$;

-- ---------------------------------------------------------------------
--  2) Tables
-- ---------------------------------------------------------------------
create table if not exists quotes.quote_versions (
  id           uuid primary key default gen_random_uuid(),
  quote_id     uuid not null references quotes.quotes(id) on delete cascade,
  version      integer not null check (version >= 1),
  doc          jsonb not null,
  change_note  text not null default '' check (char_length(change_note) <= 300),
  published_at timestamptz not null default now(),
  published_by uuid references auth.users(id) default auth.uid(),
  unique (quote_id, version)
);

create table if not exists quotes.share_links (
  quote_id     uuid primary key references quotes.quotes(id) on delete cascade,
  token        text not null unique check (token ~ '^[A-Za-z0-9_-]{22}$'),
  enabled      boolean not null default true,
  created_at   timestamptz not null default now(),
  created_by   uuid references auth.users(id) default auth.uid(),
  replaced_at  timestamptz,
  -- the last version the customer's page reported as shown, and when
  seen_version integer,
  seen_at      timestamptz,
  updated_at   timestamptz not null default now()
);

create table if not exists quotes.link_rate (
  bucket       text not null,
  window_start timestamptz not null,
  hits         integer not null,
  primary key (bucket, window_start)
);
create index if not exists quotes_link_rate_window_idx on quotes.link_rate (window_start);

drop trigger if exists quotes_share_links_touch on quotes.share_links;
create trigger quotes_share_links_touch
  before update on quotes.share_links
  for each row execute function quotes.touch();

-- A published version never changes — whoever writes, the owner of the
-- table included. Deleting the quote takes its versions with it.
create or replace function quotes.version_immutable()
returns trigger language plpgsql
set search_path = pg_catalog
as $$
begin
  raise exception 'גרסה שפורסמה אינה משתנה / النسخة المنشورة لا تتغير';
end
$$;
drop trigger if exists quotes_versions_immutable on quotes.quote_versions;
create trigger quotes_versions_immutable
  before update on quotes.quote_versions
  for each row execute function quotes.version_immutable();

-- ---------------------------------------------------------------------
--  3) Helpers (no client calls them)
-- ---------------------------------------------------------------------
-- The date in Israel: a quote is valid "until" a local day.
create or replace function quotes.local_today()
returns date language sql stable
set search_path = pg_catalog
as $$
  select (now() at time zone 'Asia/Jerusalem')::date
$$;

-- A random UUID (122 random bits from the strong random source) as
-- 22 URL-safe characters. The token is the whole key to the customer's page.
create or replace function quotes.new_link_token()
returns text language sql volatile
set search_path = pg_catalog
as $$
  select rtrim(translate(encode(uuid_send(gen_random_uuid()), 'base64'), '+/', '-_'), '=')
$$;

-- A jsonb value as text when it is a string, '' for anything else.
create or replace function quotes.jstr(v jsonb)
returns text language sql immutable
set search_path = pg_catalog
as $$
  select case when jsonb_typeof(v) = 'string' then v #>> '{}' else '' end
$$;

-- Why a quote is closed to sharing — 'closed' (archived, declined, paid),
-- 'signed' (its contract is signed) — or null while it is open. One rule for
-- publishing and for extending; each caller words its own refusal.
create or replace function quotes.share_closed(q quotes.quotes)
returns text language sql stable
set search_path = pg_catalog, quotes
as $$
  select case
    when q.archived or q.status in ('declined', 'paid') then 'closed'
    when exists (select 1 from quotes.contracts c where c.quote_id = q.id and c.status = 'signed') then 'signed'
  end
$$;

-- What the customer sees of a quote: the copy a version keeps. The event
-- details, the lines, the texts, and the totals as the database computes them
-- (62_quotes_catalog.sql) — never the phone, the e-mail, the notes or the
-- lead source. Numbers are written as numbers (the vertical rule reads them
-- strictly, so a stored "12" is 12 here).
create or replace function quotes.version_doc(q quotes.quotes)
returns jsonb language sql stable
set search_path = pg_catalog, quotes
as $$
  select jsonb_build_object(
    'number',   q.quote_number,
    'issued',   q.issue_date,
    'customer', q.customer_name,
    'contact',  q.contact_person,
    'type',     q.event_type,
    'date',     q.event_date,
    'hours',    q.hours,
    'guests',   q.guests,
    'lines',    coalesce((
      select jsonb_agg(jsonb_build_object(
               'id',       e ->> 'id',
               'vertical', e ->> 'vertical',
               'name',     quotes.jstr(e -> 'name'),
               'desc',     quotes.jstr(e -> 'desc'),
               'qty',      quotes.strict_amount(e -> 'qty', 2),
               'price',    quotes.strict_amount(e -> 'price', 2))
               -- only on a line that has one: a version published before it still reads as the same (67)
               || case when jsonb_typeof(e -> 'disc') = 'object' then jsonb_build_object('disc', jsonb_build_object(
                    'kind', e -> 'disc' ->> 'kind', 'value', quotes.strict_amount(e -> 'disc' -> 'value', 2))) else '{}' end
             order by ord)
      from jsonb_array_elements(q.content -> 'items') with ordinality as x(e, ord)), '[]'::jsonb),
    'terms',    quotes.jstr(q.content -> 'terms'),
    'cancel',   quotes.jstr(q.content -> 'cancellation'),
    'showVat',  quotes.truthy(q.content -> 'tweaks' -> 'showVat', true),
    'totals',   quotes.compute_totals(q.content))
$$;

-- What in a built version the customer's page could not read (link/read.ts
-- holds the same limits, counted in characters on both sides), or null. A
-- quote the editor wrote always passes; this stops one written another way —
-- another tab, the API — from being published as a page that cannot open.
create or replace function quotes.version_doc_problem(d jsonb)
returns text language sql immutable
set search_path = pg_catalog, quotes
as $$
  select case
    when exists (select 1 from (values ('customer', 300), ('contact', 300), ('type', 300), ('hours', 100),
                                       ('guests', 100), ('terms', 4000), ('cancel', 4000), ('number', 40)) t(k, n)
                 where jsonb_typeof(d -> t.k) is distinct from 'string' or char_length(d ->> t.k) > t.n)
      or coalesce(d ->> 'number', '') = ''
      then 'הצעה עם פרט ארוך מדי אי אפשר לפרסם — קצרו אותו / لا يمكن نشر عرض فيه تفصيل طويل جدًا — اختصروه'
    -- a date the page reads as yyyy-mm-dd: a year past 9999 or before the era is not one
    when exists (select 1 from unnest(array['date', 'issued']) k
                 where jsonb_typeof(d -> k) is distinct from 'null'
                   and coalesce(d ->> k, '') !~ '^\d{4}-\d{2}-\d{2}$')
      then 'תאריך האירוע או ההצעה אינו תאריך תקין — תקנו אותו / تاريخ الفعالية أو العرض غير صالح — صحّحوه'
    when exists (select 1 from jsonb_array_elements(d -> 'lines') e
                 where coalesce(e ->> 'id', '') = '' or char_length(e ->> 'id') > 100
                    or coalesce(e ->> 'vertical', '') not in ('venue', 'food', 'content')
                    or char_length(e ->> 'name') > 200 or char_length(e ->> 'desc') > 1000
                    or case jsonb_typeof(e -> 'qty') when 'number' then (e ->> 'qty')::numeric < 0 else true end
                    or case jsonb_typeof(e -> 'price') when 'number' then (e ->> 'price')::numeric < 0 else true end)
      or (select count(*) <> count(distinct e ->> 'id') from jsonb_array_elements(d -> 'lines') e)
      then 'בהצעה יש שורה שאי אפשר לפרסם (כמות או מחיר שליליים, שם ארוך מדי או שורה כפולה) / في العرض بند لا يمكن نشره (كمية أو سعر سالب، اسم طويل جدًا أو بند مكرر)'
    when exists (select 1 from unnest(array['subtotal', 'discount', 'net', 'vat', 'total', 'deposit', 'balance',
                                            'vatRate', 'discountPct', 'depositPct']) k
                 where case jsonb_typeof(d -> 'totals' -> k) when 'number' then (d -> 'totals' ->> k)::numeric < 0 else true end)
      then 'הסכומים בהצעה אינם תקינים (למשל הנחה מעל 100%) — תקנו לפני הפרסום / مبالغ العرض غير سليمة (مثلًا خصم فوق 100%) — صحّحوها قبل النشر'
  end
$$;

-- One more hit on a counter of this minute; true while the counter is within
-- its cap. A refused call still counts, so a flood stays refused.
create or replace function quotes.link_take(p_bucket text, p_cap integer)
returns boolean language plpgsql volatile
set search_path = pg_catalog, quotes
as $$
declare
  n integer;
begin
  insert into quotes.link_rate as r (bucket, window_start, hits)
  values (p_bucket, date_trunc('minute', now()), 1)
  on conflict (bucket, window_start) do update set hits = r.hits + 1
  returning r.hits into n;
  return n <= p_cap;
end
$$;

-- ---------------------------------------------------------------------
--  4) The owner's three doors. Definer functions that check the caller's
--     permissions themselves; they take nothing from the client but ids,
--     a date and a note.
-- ---------------------------------------------------------------------
-- The default terms named a validity of their own (a week), against the date the customer's page
-- shows. Only that sentence, as 62 first seeded it, for the quotes made from now on.
update quotes.settings
set quote_defaults = jsonb_set(quote_defaults, '{terms}', to_jsonb(replace(quote_defaults ->> 'terms',
      'ההצעה תקפה לשבוע מתאריך ההפקה וכפופה לזמינות', 'ההצעה תקפה עד תאריך התוקף שלה וכפופה לזמינות')))
where id and quote_defaults ->> 'terms' like '%ההצעה תקפה לשבוע מתאריך ההפקה וכפופה לזמינות%';

-- Publishing: the database copies the quote as it is stored now into the
-- next version. p_expect is the version the owner's screen last saw (0 when
-- none): a screen that missed a newer one is refused, not overwritten.
-- The first publish sets the validity; publishing sends the quote.
create or replace function quotes.publish_version(p_quote uuid, p_expect integer, p_note text default '')
returns quotes.quote_versions language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
declare
  q     quotes.quotes;
  v     quotes.quote_versions;
  last  integer;
  days  integer;
  doc   jsonb;
  problem text;
  note  text := btrim(coalesce(p_note, ''));
begin
  perform core.require('quotes.manage');
  perform core.require('quotes.view');
  select * into q from quotes.quotes where id = p_quote for update;
  if not found then
    raise exception 'ההצעה לא נמצאה / لم يُعثر على العرض';
  end if;
  if q.content ->> 'layout' is distinct from 'verticals' then
    raise exception 'רק הצעה שנבנתה לפי תחומים אפשר לשתף / يمكن مشاركة عرض مبني حسب المجالات فقط';
  end if;
  if jsonb_typeof(q.content -> 'items') is distinct from 'array' or jsonb_array_length(q.content -> 'items') = 0 then
    raise exception 'אין שורות בהצעה — אין מה לפרסם / لا توجد بنود في العرض — لا شيء للنشر';
  end if;
  case quotes.share_closed(q)
    when 'closed' then
      raise exception 'הצעה שנדחתה, שולמה או הועברה לארכיון אינה מתפרסמת / لا يُنشر عرض مرفوض أو مدفوع أو مؤرشف';
    when 'signed' then
      raise exception 'ההסכם נחתם — שינוי הוא הצעה חדשה / الاتفاقية موقّعة — التغيير عرض جديد';
    else null;
  end case;
  if q.valid_until < quotes.local_today() then
    raise exception 'תוקף ההצעה עבר — האריכו אותו לפני הפרסום / انتهت صلاحية العرض — مدّدوها قبل النشر';
  end if;
  if char_length(note) > 300 then
    raise exception 'הערת הגרסה ארוכה מ-300 תווים / ملاحظة النسخة أطول من 300 حرف';
  end if;
  select coalesce(max(version), 0) into last from quotes.quote_versions where quote_id = p_quote;
  if p_expect is distinct from last then
    raise exception 'גרסה חדשה יותר כבר פורסמה — טענו את ההצעה מחדש / نُشرت نسخة أحدث — أعيدوا تحميل العرض';
  end if;

  doc := quotes.version_doc(q);
  problem := quotes.version_doc_problem(doc);
  if problem is not null then
    raise exception '%', problem;
  end if;

  insert into quotes.quote_versions (quote_id, version, doc, change_note)
  values (p_quote, last + 1, doc, note)
  returning * into v;

  select s.validity_days into days from quotes.settings s where s.id;
  update quotes.quotes
  set valid_until = coalesce(valid_until, quotes.local_today() + coalesce(days, 14)),
      status = 'sent'
  where id = p_quote;
  return v;
end
$$;

-- What publishing now would change for the customer: the version they know and
-- the quote as it is stored now, both as a version holds them. The version they
-- know is the last one they opened on the link, or the latest published when
-- they opened none: what they skipped is still new to them. Null before the
-- first version, and when nothing changed since the latest. The screen writes
-- the "what changed" note from it (what-changed.ts); it stores nothing.
create or replace function quotes.version_changes(p_quote uuid)
returns jsonb language plpgsql stable security definer
set search_path = pg_catalog, quotes
as $$
declare
  q      quotes.quotes;
  latest jsonb;
  known  jsonb;
  doc    jsonb;
begin
  perform core.require('quotes.manage');
  perform core.require('quotes.view');
  select v.doc into latest from quotes.quote_versions v
  where v.quote_id = p_quote order by v.version desc limit 1;
  if not found then
    return null;
  end if;
  select * into q from quotes.quotes where id = p_quote;
  doc := quotes.version_doc(q);
  if doc = latest then
    return null;
  end if;
  select v.doc into known from quotes.quote_versions v
  join quotes.share_links l on l.quote_id = v.quote_id and l.seen_version = v.version
  where v.quote_id = p_quote;
  return jsonb_build_object('before', coalesce(known, latest), 'now', doc);
end
$$;

-- The link: 'create' (one per quote; a quote that has one gets it back, so a
-- second tap never replaces what was sent), 'enable', 'disable', 'replace'
-- (a new token: the old address stops working at once).
create or replace function quotes.set_share_link(p_quote uuid, p_action text)
returns quotes.share_links language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
declare
  l quotes.share_links;
begin
  perform core.require('quotes.manage');
  perform core.require('quotes.view');
  if p_action is null or p_action not in ('create', 'enable', 'disable', 'replace') then
    raise exception 'פעולה לא מוכרת על הקישור / إجراء غير معروف على الرابط: %', p_action;
  end if;
  perform 1 from quotes.quotes where id = p_quote for update;
  if not found then
    raise exception 'ההצעה לא נמצאה / لم يُعثر على العرض';
  end if;
  select * into l from quotes.share_links where quote_id = p_quote;

  if p_action = 'create' then
    if l.quote_id is not null then
      return l;
    end if;
    if not exists (select 1 from quotes.quote_versions where quote_id = p_quote) then
      raise exception 'פרסמו גרסה לפני שיוצרים קישור / انشروا نسخة قبل إنشاء الرابط';
    end if;
    insert into quotes.share_links (quote_id, token) values (p_quote, quotes.new_link_token())
    returning * into l;
    return l;
  end if;

  if l.quote_id is null then
    raise exception 'להצעה הזו אין קישור עדיין / لا يوجد لهذا العرض رابط بعد';
  end if;
  if p_action = 'replace' then
    update quotes.share_links
    set token = quotes.new_link_token(), enabled = true, replaced_at = now(), seen_version = null, seen_at = null
    where quote_id = p_quote returning * into l;
  else
    update quotes.share_links set enabled = (p_action = 'enable')
    where quote_id = p_quote returning * into l;
  end if;
  return l;
end
$$;

-- The validity: any day from today to a year ahead, also after the date
-- passed. An expired quote opens again: sent when it was published, else a draft.
create or replace function quotes.extend_validity(p_quote uuid, p_until date)
returns quotes.quotes language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
declare
  q quotes.quotes;
begin
  perform core.require('quotes.manage');
  perform core.require('quotes.view');
  if p_until is null or p_until < quotes.local_today() or p_until > quotes.local_today() + 365 then
    raise exception 'תאריך התוקף צריך להיות בין היום לשנה מהיום / يجب أن يكون تاريخ الصلاحية بين اليوم وسنة من اليوم';
  end if;
  select * into q from quotes.quotes where id = p_quote for update;
  if not found then
    raise exception 'ההצעה לא נמצאה / لم يُعثر على العرض';
  end if;
  case quotes.share_closed(q)
    when 'closed' then
      raise exception 'להצעה שנדחתה, שולמה או הועברה לארכיון אין תוקף להאריך / لا صلاحية لتمديدها لعرض مرفوض أو مدفوع أو مؤرشف';
    when 'signed' then
      raise exception 'ההסכם נחתם — אין תוקף להאריך / الاتفاقية موقّعة — لا صلاحية لتمديدها';
    else null;
  end case;
  update quotes.quotes
  set valid_until = p_until,
      status = case when status <> 'expired' then status
                    when exists (select 1 from quotes.quote_versions v where v.quote_id = p_quote) then 'sent'
                    else 'draft' end
  where id = p_quote
  returning * into q;
  return q;
end
$$;

-- The lazy sweep (30_quotes.sql), now aware of validity: a published quote
-- expires the day after its valid-until date; a quote never published keeps
-- the old rule (seven days after it was sent). A signed quote never runs out,
-- even an old one still marked 'sent'. Re-running 30_quotes.sql alone
-- brings the old rule back; run this file after it, as the file order does.
create or replace function quotes.auto_expire()
returns integer language plpgsql security definer
set search_path = quotes, core, public
as $$
declare
  expired_count integer;
begin
  if not core.has_permission('quotes.view') then
    raise exception 'permission denied';
  end if;
  update quotes.quotes q
  set status = 'expired'
  where q.status = 'sent'
    and not exists (select 1 from quotes.contracts c where c.quote_id = q.id and c.status = 'signed')
    and case when q.valid_until is not null then q.valid_until < quotes.local_today()
             else coalesce(q.sent_date, q.issue_date) <= current_date - 7 end;
  get diagnostics expired_count = row_count;
  return expired_count;
end; $$;

-- ---------------------------------------------------------------------
--  5) The customer's way in: called by the quote-link Edge Function alone.
--     The answer is the latest published version, or an error code:
--       not_found     — no such link; or the link, or sharing as a whole, is
--                       off; or the quote was declined or archived, has no
--                       version, or its event was more than 30 days ago.
--                       All of them answer alike, so nothing can be learnt
--                       from which one it was.
--       rate_limited  — too many asks this minute, from this caller or for
--                       this address.
--       stale         — 'seen' named a version that is no longer the latest.
--     An expired quote still opens, read-only: state 'expired'.
--     p_seen null = view; a number = the customer's page shows that version.
-- ---------------------------------------------------------------------
create or replace function quotes.link_open(p_token text, p_ip text, p_seen integer)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
declare
  l     quotes.share_links;
  q     record;
  v     record;
  today date := quotes.local_today();
  nf    constant jsonb := '{"error":"not_found"}';
  rl    constant jsonb := '{"error":"rate_limited"}';
begin
  if p_token is null or p_token !~ '^[A-Za-z0-9_-]{22}$' then
    return nf;
  end if;
  if not coalesce((select s.sharing_enabled from quotes.settings s where s.id), false) then
    return nf;
  end if;
  -- old counters go a few at a time, skipping any row another ask holds, so a
  -- cleanup never makes a customer's ask wait
  delete from quotes.link_rate where ctid in (
    select ctid from quotes.link_rate where window_start < now() - interval '10 minutes'
    limit 500 for update skip locked);
  -- The caller first (the function sends a keyed hash, kept ten minutes; none
  -- when it could not read the address — then only the address asked for is
  -- counted, rather than every such caller sharing one count), then the
  -- address asked for, counted only once the caller was let through and for
  -- every well-formed address, known or not — so a link switched off or closed
  -- is refused exactly as an unknown one is. Two statements, not one OR: the
  -- order is the point. Nothing counts for everyone: a flood of guesses would
  -- then shut real links, and could not find one anyway.
  if p_ip is not null then
    if not quotes.link_take('ip:' || encode(sha256(convert_to(p_ip, 'UTF8')), 'hex'), 30) then
      return rl;
    end if;
  end if;
  if not quotes.link_take('tok:' || encode(sha256(convert_to(p_token, 'UTF8')), 'hex'), 60) then
    return rl;
  end if;

  select * into l from quotes.share_links where token = p_token;
  if not found or not l.enabled then
    return nf;
  end if;
  -- the working copy's content is never read here: what the customer sees is a version
  select id, archived, status, event_date, valid_until into q from quotes.quotes where id = l.quote_id;
  if q.archived or q.status = 'declined' or q.event_date + 30 < today then
    return nf;
  end if;
  if p_seen is null then
    select version, published_at, change_note, doc into v
    from quotes.quote_versions where quote_id = q.id order by version desc limit 1;
  else
    select version into v from quotes.quote_versions where quote_id = q.id order by version desc limit 1;
  end if;
  if not found then
    return nf;
  end if;

  if p_seen is not null then
    if p_seen <> v.version then
      return '{"error":"stale"}';
    end if;
    update quotes.share_links set seen_version = v.version, seen_at = now() where quote_id = q.id;
    return jsonb_build_object('ok', true);
  end if;

  return jsonb_build_object(
    -- as the sweep (auto_expire): only a quote still waiting for an answer runs out; an
    -- approved, signed or paid one stays open past its validity
    'state',      case when q.status = 'expired' or (q.status = 'sent' and q.valid_until < today)
                       then 'expired' else 'open' end,
    'version',    v.version,
    'published',  (v.published_at at time zone 'Asia/Jerusalem')::date,
    'validUntil', q.valid_until,
    'note',       v.change_note,
    'doc',        v.doc);
end
$$;

create or replace function quotes.link_view(p_token text, p_ip text)
returns jsonb language sql volatile security definer
set search_path = pg_catalog, quotes
as $$
  select quotes.link_open(p_token, p_ip, null)
$$;

create or replace function quotes.link_seen(p_token text, p_ip text, p_version integer)
returns jsonb language sql volatile security definer
set search_path = pg_catalog, quotes
as $$
  select case when p_version is null then '{"error":"not_found"}'::jsonb
              else quotes.link_open(p_token, p_ip, p_version) end
$$;

-- ---------------------------------------------------------------------
--  6) Row-Level Security and grants. No client policy writes either table;
--     link_rate has no policy at all.
-- ---------------------------------------------------------------------
alter table quotes.quote_versions enable row level security;
alter table quotes.share_links    enable row level security;
alter table quotes.link_rate      enable row level security;

drop policy if exists "quotes_versions_select" on quotes.quote_versions;
create policy "quotes_versions_select" on quotes.quote_versions for select to authenticated
  using ((select core.has_permission('quotes.view')));
drop policy if exists "quotes_links_select" on quotes.share_links;
create policy "quotes_links_select" on quotes.share_links for select to authenticated
  using ((select core.has_permission('quotes.manage')) and (select core.has_permission('quotes.view')));

revoke all on quotes.quote_versions from public, anon, authenticated;
revoke all on quotes.share_links    from public, anon, authenticated;
revoke all on quotes.link_rate      from public, anon, authenticated;
grant select on quotes.quote_versions to authenticated;
grant select on quotes.share_links    to authenticated;

revoke all on function quotes.version_immutable() from public, anon, authenticated;
revoke all on function quotes.local_today() from public, anon, authenticated;
revoke all on function quotes.new_link_token() from public, anon, authenticated;
revoke all on function quotes.version_doc(quotes.quotes) from public, anon, authenticated;
revoke all on function quotes.jstr(jsonb) from public, anon, authenticated;
revoke all on function quotes.version_doc_problem(jsonb) from public, anon, authenticated;
revoke all on function quotes.share_closed(quotes.quotes) from public, anon, authenticated;
revoke all on function quotes.link_take(text, integer) from public, anon, authenticated;
revoke all on function quotes.link_open(text, text, integer) from public, anon, authenticated;

revoke all on function quotes.publish_version(uuid, integer, text) from public, anon, authenticated;
grant execute on function quotes.publish_version(uuid, integer, text) to authenticated;
revoke all on function quotes.version_changes(uuid) from public, anon, authenticated;
grant execute on function quotes.version_changes(uuid) to authenticated;
revoke all on function quotes.set_share_link(uuid, text) from public, anon, authenticated;
grant execute on function quotes.set_share_link(uuid, text) to authenticated;
revoke all on function quotes.extend_validity(uuid, date) from public, anon, authenticated;
grant execute on function quotes.extend_validity(uuid, date) to authenticated;
revoke all on function quotes.auto_expire() from public, anon;
grant execute on function quotes.auto_expire() to authenticated;

-- the Edge Function's two calls, and nothing else of this schema
grant usage on schema quotes to service_role;
revoke all on function quotes.link_view(text, text) from public, anon, authenticated;
grant execute on function quotes.link_view(text, text) to service_role;
revoke all on function quotes.link_seen(text, text, integer) from public, anon, authenticated;
grant execute on function quotes.link_seen(text, text, integer) to service_role;

-- =====================================================================
-- schema/66_quotes_comments.sql
-- =====================================================================
-- =====================================================================
--  Lev Yam platform — QUOTES: the conversation on a shared quote
--  (shared-quote plan, stage 4; ADR 0083, 0084). Run AFTER 65_quotes_share.sql.
--  Idempotent; safe to re-run. One management-API call per tier.
--
--    * quotes.comments — a message on a line of the published quote, on a
--      contract clause (from stage 5) or on the quote as a whole ('general'),
--      from the customer (through the link) or from Lev Yam (a quotes.manage
--      holder). A message is never edited or deleted.
--    * quotes.comment_threads — per quote and anchor: whether Lev Yam marked
--      the thread handled, and when Lev Yam last answered or handled it. A
--      customer's message is "new" to Lev Yam until then; a new message from
--      the customer reopens a handled thread.
--    * quotes.change_requests — the customer asks to change one event detail
--      (the customer, the contact, the type, the date, the hours, the number
--      of participants). A request never writes to the quote: accepting it is
--      Lev Yam's edit of the working copy (quotes.decide_request), and the
--      customer sees the new value in the next published version. One request
--      per detail waits at a time; asking again replaces it.
--
--  The customer's page reads the conversation with the quote (quotes.link_view,
--  redefined here) and writes through quotes.link_comment / link_request — the
--  quote-link Edge Function's calls, like the two of 65. A reply from Lev Yam is
--  "new" to the customer when it came after the page last reported a version
--  shown (share_links.seen_at). Writing needs an open quote and the version on
--  the customer's screen; asking for a change, a quote still waiting for an
--  answer (status 'sent'). On top of 65's limits, a link writes at most ten
--  times a minute, and a quote holds at most 500 messages (the customer stops
--  at 400 of theirs or 450 in all, so Lev Yam can always answer) and 200 requests.
--
--  Text is stored as typed and shown as text, never as markup (the page and the
--  owner's screen render it through React). Control characters are refused,
--  newlines and tabs excepted.
-- =====================================================================

-- ---------------------------------------------------------------------
--  1) Tables
-- ---------------------------------------------------------------------
create table if not exists quotes.comments (
  id          bigint generated always as identity primary key,
  quote_id    uuid not null references quotes.quotes(id) on delete cascade,
  -- 'general', 'line:<line id>' or 'clause:<clause id>'
  anchor      text not null check (anchor = 'general' or anchor ~ '^(line|clause):[^[:space:]]{1,100}$'),
  side        text not null check (side in ('customer', 'owner')),
  -- the name the customer gave; Lev Yam's messages carry none (the page says "לב ים")
  author_name text check (author_name is null or char_length(author_name) between 1 and 80),
  author      uuid references auth.users(id),
  body        text not null check (char_length(btrim(body)) between 1 and 2000),
  -- the latest published version when the message was written
  version     integer not null check (version >= 1),
  created_at  timestamptz not null default now(),
  check ((side = 'customer') = (author_name is not null))
);
create index if not exists quotes_comments_quote_idx on quotes.comments (quote_id, id);

create table if not exists quotes.comment_threads (
  quote_id    uuid not null references quotes.quotes(id) on delete cascade,
  anchor      text not null,
  resolved    boolean not null default false,
  -- the last time Lev Yam answered or marked it handled: a customer's message after it is new
  handled_at  timestamptz,
  handled_by  uuid references auth.users(id),
  primary key (quote_id, anchor)
);

create table if not exists quotes.change_requests (
  id          bigint generated always as identity primary key,
  quote_id    uuid not null references quotes.quotes(id) on delete cascade,
  field       text not null check (field in ('customer', 'contact', 'type', 'date', 'hours', 'guests')),
  -- the value asked for; for 'hours' a is the start and b the end
  value_a     text not null check (char_length(value_a) between 1 and 80),
  value_b     text not null default '' check (char_length(value_b) <= 5),
  status      text not null default 'pending'
              check (status in ('pending', 'accepted', 'declined', 'withdrawn', 'replaced')),
  version     integer not null check (version >= 1),
  created_at  timestamptz not null default now(),
  decided_at  timestamptz,
  decided_by  uuid references auth.users(id),
  check ((status = 'pending') = (decided_at is null))
);
create unique index if not exists quotes_change_requests_pending_uq
  on quotes.change_requests (quote_id, field) where status = 'pending';
create index if not exists quotes_change_requests_quote_idx on quotes.change_requests (quote_id, id);

-- A version is stamped when it is written under the quote's lock, not when its
-- transaction began, so a request decided just before it is not read as after it
-- (link_talk's "changed").
alter table quotes.quote_versions alter column published_at set default clock_timestamp();

-- ---------------------------------------------------------------------
--  2) Helpers (no client may call them)
-- ---------------------------------------------------------------------
-- Typed text with its spaces, tabs and line breaks trimmed at both ends: how a
-- message and a name are stored and measured.
create or replace function quotes.talk_trim(v text)
returns text language sql immutable
set search_path = pg_catalog
as $$
  select btrim(v, E' \t\n\r')
$$;

-- Typed text a message may hold: trimmed, within its length, no control
-- characters but newline and tab, and none that turn the direction of text
-- around or hide (an override or isolate, a byte-order mark, a zero-width space,
-- a Unicode line or paragraph separator, a tag character) — Lev Yam must read
-- what is stored, and something in it must be visible. Right-to-left and
-- left-to-right marks stay (Hebrew and Arabic keyboards type them), and so do the
-- zero-width joiner and non-joiner (emoji, Persian). Returns the bilingual reason
-- it may not, or null.
create or replace function quotes.talk_text_problem(v text, max_len integer, one_line boolean)
returns text language sql immutable
set search_path = pg_catalog, quotes
as $$
  select case
    -- empty also when nothing in it can be seen: the spaces of every kind (listed, not left to the
    -- database's locale), the marks, the fillers that draw nothing, an emoji's style selector alone
    when v is null or v !~ '[^[:space:]\u00A0\u061C\u1680\u2000-\u200F\u202F\u205F\u3000\u115F\u1160\u3164\uFFA0\u2800\uFE0E\uFE0F]' then 'ההודעה ריקה / الرسالة فارغة'
    when char_length(quotes.talk_trim(v)) > max_len then 'ההודעה ארוכה מדי / الرسالة طويلة جدًا'
    -- also the invisible ones that only hide or carry hidden text: the soft hyphen, the combining
    -- grapheme joiner, the zero-width space, the word joiner family and the deprecated format
    -- characters, the Mongolian vowel separator, the variation selectors (an emoji's two kept),
    -- the interlinear annotations, the tag characters
    when v ~ '[\x01-\x08\x0B\x0C\x0E-\x1F\x7F-\x9F\u00AD\u034F\u180E\u200B\u2028\u2029\u202A-\u202E\u2060-\u206F\uFE00-\uFE0D\uFEFF\uFFF9-\uFFFB\U000E0000-\U000E007F\U000E0100-\U000E01EF]'
      or (one_line and v ~ '[\n\r\t]')
      then 'ההודעה מכילה תווים שאי אפשר לשמור / الرسالة تحتوي على رموز لا يمكن حفظها'
  end
$$;

-- An anchor the customer's page shows of a quote whose version is p_doc: the quote
-- as a whole, or one of its lines. 67 redefines it to add the clauses of the
-- contract the page shows once both sides agreed (it takes the quote for that).
-- (stage 4's first draft took the version alone; a re-applied file drops it)
drop function if exists quotes.anchor_shown(jsonb, text);
create or replace function quotes.anchor_shown(p_quote uuid, p_doc jsonb, p_anchor text)
returns boolean language sql stable
set search_path = pg_catalog
as $$
  select p_anchor = 'general'
      or (p_anchor like 'line:%' and exists (
            select 1 from jsonb_array_elements(coalesce(p_doc -> 'lines', '[]')) l
            where l ->> 'id' = substr(p_anchor, 6)))
$$;

-- (stage 4's first draft had quotes.doc_fact here; a re-applied file drops it)
drop function if exists quotes.doc_fact(jsonb, text);

-- A request's value as the quote writes it: hours are 'from–to' (the editor's joinHours).
create or replace function quotes.request_value(p_field text, a text, b text)
returns text language sql immutable
set search_path = pg_catalog
as $$
  select case when p_field = 'hours' then a || '–' || b else a end
$$;

-- A change request's value, checked as the customer's form allows it. Returns
-- the bilingual reason it may not be asked for, or null.
create or replace function quotes.request_problem(p_field text, a text, b text)
returns text language plpgsql stable
set search_path = pg_catalog, quotes
as $$
declare
  d date;
begin
  if p_field is null or p_field not in ('customer', 'contact', 'type', 'date', 'hours', 'guests') then
    return 'פרט שאי אפשר לבקש לשנות / تفصيل لا يمكن طلب تغييره';
  end if;
  if p_field in ('customer', 'contact', 'type') then
    return quotes.talk_text_problem(a, 80, true);
  end if;
  if p_field = 'guests' then
    if a is null or a !~ '^[1-9][0-9]{0,2}$' then
      return 'מספר המשתתפים אינו תקין / عدد المشاركين غير صالح';
    end if;
    return null;
  end if;
  if p_field = 'hours' then
    if a is null or b is null or a !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or b !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then
      return 'השעות אינן תקינות / الساعات غير صالحة';
    end if;
    if b <= a then
      return 'שעת הסיום צריכה להיות אחרי שעת ההתחלה / يجب أن يكون وقت الانتهاء بعد وقت البدء';
    end if;
    return null;
  end if;
  -- 'date': a real day, from today on
  if a is null or a !~ '^\d{4}-\d{2}-\d{2}$' then
    return 'התאריך אינו תקין / التاريخ غير صالح';
  end if;
  begin
    d := a::date;
  exception when others then
    return 'התאריך אינו תקין / التاريخ غير صالح';
  end;
  if d < quotes.local_today() or d > quotes.local_today() + 1100 then
    return 'התאריך אינו תקין / التاريخ غير صالح';
  end if;
  return null;
end
$$;

-- What the customer's page shows of the conversation on the version it shows:
-- the threads that version shows, the requests waiting, whether an accepted one
-- awaits the next version, and whether the customer may still ask for a change —
-- on an open link (p_open), a quote still waiting for an answer.
-- (stage 4's first draft took the version's parts one by one; a re-applied file drops it)
drop function if exists quotes.link_talk(uuid, jsonb, timestamptz, timestamptz, boolean);
create or replace function quotes.link_talk(p_quote uuid, p_version integer, p_open boolean)
returns jsonb language sql stable
set search_path = pg_catalog, quotes
as $$
  with v as (
    select doc, published_at from quotes.quote_versions where quote_id = p_quote and version = p_version
  ), seen as (
    select coalesce((select seen_at from quotes.share_links where quote_id = p_quote), '-infinity') as at
  )
  select jsonb_build_object(
    'threads', coalesce((
      select jsonb_agg(jsonb_build_object('anchor', t.anchor, 'msgs', t.msgs) order by t.first_id)
      from (
        select c.anchor, min(c.id) as first_id,
               jsonb_agg(jsonb_build_object(
                 -- numbered within the quote: the table's own ids would tell how much is written elsewhere
                 'seq',   c.n,
                 'who',   case c.side when 'customer' then 'you' else 'us' end,
                 'name',  c.author_name,
                 'text',  c.body,
                 'isNew', c.side = 'owner' and c.created_at > (select at from seen))
                 order by c.id) as msgs
        from (select *, row_number() over (order by id) as n from quotes.comments where quote_id = p_quote) c
        group by c.anchor) t
      -- once per thread, not per message
      where quotes.anchor_shown(p_quote, (select doc from v), t.anchor)), '[]'::jsonb),
    'requests', coalesce((
      select jsonb_agg(jsonb_build_object('field', r.field, 'a', r.value_a, 'b', r.value_b) order by r.id)
      from quotes.change_requests r where r.quote_id = p_quote and r.status = 'pending'), '[]'::jsonb),
    'changed', exists (
      select 1 from quotes.change_requests r
      where r.quote_id = p_quote and r.status = 'accepted' and r.decided_at >= (select published_at from v)
        -- and the quote still holds it: set back since, there is no next version to promise
        and quotes.request_value(r.field, r.value_a, r.value_b)
            = (select btrim(coalesce(quotes.version_doc(q) ->> r.field, '')) from quotes.quotes q where q.id = p_quote)),
    'canRequest', p_open and exists (select 1 from quotes.quotes q where q.id = p_quote and q.status = 'sent'))
$$;

-- ---------------------------------------------------------------------
--  3) Lev Yam's side: answer, mark handled, decide a request.
--     Each needs quotes.manage and quotes.view.
-- ---------------------------------------------------------------------
create or replace function quotes.post_reply(p_quote uuid, p_anchor text, p_body text)
returns quotes.comments language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
declare
  q       quotes.quotes;
  v       quotes.quote_versions;
  c       quotes.comments;
  problem text;
begin
  perform core.require('quotes.manage');
  perform core.require('quotes.view');
  select * into q from quotes.quotes where id = p_quote for update;
  if not found then
    raise exception 'ההצעה לא נמצאה / لم يُعثر على العرض';
  end if;
  if q.archived then
    raise exception 'הצעה בארכיון אינה פתוחה לשיחה / عرض في الأرشيف غير مفتوح للمحادثة';
  end if;
  select * into v from quotes.quote_versions where quote_id = p_quote order by version desc limit 1;
  if not found then
    raise exception 'ההצעה עוד לא פורסמה ללקוח / لم يُنشر العرض للزبون بعد';
  end if;
  -- an anchor the customer can see, or a thread that already exists (its line may since have gone)
  if p_anchor is null or not (quotes.anchor_shown(p_quote, v.doc, p_anchor)
       or exists (select 1 from quotes.comment_threads t where t.quote_id = p_quote and t.anchor = p_anchor)) then
    raise exception 'אין שיחה כזאת בהצעה / لا توجد محادثة كهذه في العرض';
  end if;
  problem := quotes.talk_text_problem(p_body, 2000, false);
  if problem is not null then
    raise exception '%', problem;
  end if;
  -- 500 in all; the customer's side stops earlier (link_comment), so Lev Yam can always answer
  if (select count(*) from quotes.comments where quote_id = p_quote) >= 500 then
    raise exception 'השיחה בהצעה הזאת מלאה / المحادثة في هذا العرض ممتلئة';
  end if;
  -- the clock under the quote's lock, not the transaction's start: a customer's message
  -- written meanwhile is stamped after it, or before and seen here (writes on a quote take turns)
  insert into quotes.comments (quote_id, anchor, side, author, body, version, created_at)
  values (p_quote, p_anchor, 'owner', auth.uid(), quotes.talk_trim(p_body), v.version, clock_timestamp())
  returning * into c;
  insert into quotes.comment_threads (quote_id, anchor, resolved, handled_at, handled_by)
  values (p_quote, p_anchor, false, c.created_at, auth.uid())
  on conflict (quote_id, anchor) do update set handled_at = c.created_at, handled_by = auth.uid();
  return c;
end
$$;

create or replace function quotes.set_thread_resolved(p_quote uuid, p_anchor text, p_resolved boolean)
returns quotes.comment_threads language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
declare
  t quotes.comment_threads;
begin
  perform core.require('quotes.manage');
  perform core.require('quotes.view');
  if p_resolved is null then
    raise exception 'חסר: טופל או לא / ناقص: تمت المعالجة أم لا';
  end if;
  -- takes its turn with the customer's writes, stamped by the clock (see post_reply)
  perform 1 from quotes.quotes where id = p_quote for update;
  update quotes.comment_threads
  set resolved = p_resolved, handled_at = clock_timestamp(), handled_by = auth.uid()
  where quote_id = p_quote and anchor = p_anchor
  returning * into t;
  if not found then
    raise exception 'אין שיחה כזאת בהצעה / لا توجد محادثة كهذه في العرض';
  end if;
  return t;
end
$$;

-- Accepting writes the detail into the working copy, in the same statement as
-- the decision; declining changes nothing on the quote. Returns the quote as it
-- now stands. A quote that is closed or signed takes no change.
create or replace function quotes.decide_request(p_request bigint, p_accept boolean)
returns quotes.quotes language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
declare
  r quotes.change_requests;
  q quotes.quotes;
begin
  perform core.require('quotes.manage');
  perform core.require('quotes.view');
  if p_accept is null then
    raise exception 'חסר: אישור או דחייה / ناقص: قبول أو رفض';
  end if;
  -- the quote first, then the request: the order link_request takes them in
  select * into q from quotes.quotes
  where id = (select quote_id from quotes.change_requests where id = p_request) for update;
  select * into r from quotes.change_requests where id = p_request for update;
  if not found then
    raise exception 'הבקשה לא נמצאה / لم يُعثر على الطلب';
  end if;
  if r.status <> 'pending' then
    raise exception 'כבר הוחלט על הבקשה הזאת / سبق البت في هذا الطلب';
  end if;
  if p_accept then
    case quotes.share_closed(q)
      when 'closed' then
        raise exception 'הצעה שנדחתה, שולמה או הועברה לארכיון אינה משתנה / لا يتغير عرض مرفوض أو مدفوع أو مؤرشف';
      when 'signed' then
        raise exception 'ההסכם נחתם — שינוי הוא הצעה חדשה / الاتفاقية موقّعة — التغيير عرض جديد';
      else null;
    end case;
    update quotes.quotes set
      customer_name  = case when r.field = 'customer' then r.value_a else customer_name end,
      contact_person = case when r.field = 'contact'  then r.value_a else contact_person end,
      event_type     = case when r.field = 'type'     then r.value_a else event_type end,
      event_date     = case when r.field = 'date'     then r.value_a::date else event_date end,
      hours          = case when r.field = 'hours'    then quotes.request_value(r.field, r.value_a, r.value_b) else hours end,
      guests         = case when r.field = 'guests'   then r.value_a else guests end
    where id = q.id
    returning * into q;
  end if;
  update quotes.change_requests
  -- the clock under the quote's lock, like a version's publishing below: "changed" compares the two
  set status = case when p_accept then 'accepted' else 'declined' end, decided_at = clock_timestamp(), decided_by = auth.uid()
  where id = r.id;
  return q;
end
$$;

-- ---------------------------------------------------------------------
--  4) The customer's side: called by the quote-link Edge Function alone.
--     link_view now carries the conversation; link_comment and link_request
--     write, and answer with the conversation as it then stands, or an error:
--     those of link_open (65), and
--       stale    — the version on the customer's screen is no longer the latest
--       closed   — the quote no longer takes messages (or, for a request, changes)
--       invalid  — what was sent cannot be stored (with the bilingual reason)
-- ---------------------------------------------------------------------
create or replace function quotes.link_view(p_token text, p_ip text)
returns jsonb language plpgsql volatile security definer
set search_path = pg_catalog, quotes
as $$
declare
  r jsonb := quotes.link_open(p_token, p_ip, null);
begin
  if r ? 'error' then
    return r;
  end if;
  return r || jsonb_build_object('talk', quotes.link_talk(
    (select quote_id from quotes.share_links where token = p_token), (r ->> 'version')::integer, r ->> 'state' = 'open'));
end
$$;

-- The gate both writes share: 65's checks and counts (link_open), the version on
-- screen, an open quote, and the link's write limit. Returns the error to answer, or null.
-- (stage 4's first draft took a fourth argument; a re-applied file drops it)
drop function if exists quotes.link_write_gate(text, text, integer, boolean);
create or replace function quotes.link_write_gate(p_token text, p_ip text, p_version integer)
returns jsonb language plpgsql volatile
set search_path = pg_catalog, quotes
as $$
declare
  r jsonb := quotes.link_open(p_token, p_ip, null);
begin
  if r ? 'error' then
    return r;
  end if;
  if p_version is distinct from (r ->> 'version')::integer then
    return '{"error":"stale"}';
  end if;
  if r ->> 'state' <> 'open' then
    return '{"error":"closed"}';
  end if;
  if not quotes.link_take('w:' || encode(sha256(convert_to(p_token, 'UTF8')), 'hex'), 10) then
    return '{"error":"rate_limited"}';
  end if;
  return null;
end
$$;

-- A write's turn on its quote, taken after the gate: the row locked against the
-- other writers (not against rows that only refer to it), then what may have
-- changed while it waited — the link switched off or replaced, sharing switched
-- off (answered as the gate does, like an unknown link), a newer version, or the
-- quote closed (archived, declined, paid, signed). Returns the error to answer, or null.
-- (stage 4's first draft took two arguments; a re-applied file drops it)
drop function if exists quotes.link_turn(uuid, integer);
create or replace function quotes.link_turn(p_quote uuid, p_token text, p_version integer)
returns jsonb language plpgsql volatile
set search_path = pg_catalog, quotes
as $$
declare
  q quotes.quotes;
begin
  select * into q from quotes.quotes where id = p_quote for no key update;
  if not found
     or not exists (select 1 from quotes.share_links where token = p_token and quote_id = p_quote and enabled)
     or not coalesce((select sharing_enabled from quotes.settings where id), false) then
    return '{"error":"not_found"}';
  end if;
  if quotes.share_closed(q) is not null then
    return '{"error":"closed"}';
  end if;
  if p_version is distinct from (select max(version) from quotes.quote_versions where quote_id = p_quote) then
    return '{"error":"stale"}';
  end if;
  return null;
end
$$;

-- A name the customer typed on the link that cannot be stored: the error the
-- page shows; null for a good one. (Their comments here, their approval in 67.)
create or replace function quotes.link_name_problem(p_name text)
returns jsonb language sql stable
set search_path = pg_catalog, quotes
as $$
  select case when quotes.talk_text_problem(p_name, 80, true) is not null then
    jsonb_build_object('error', 'invalid', 'why',
      'השם חסר, ארוך מדי או מכיל תווים שאי אפשר לשמור / الاسم ناقص أو طويل جدًا أو فيه رموز لا يمكن حفظها')
  end
$$;

create or replace function quotes.link_comment(p_token text, p_ip text, p_version integer,
                                               p_anchor text, p_body text, p_name text)
returns jsonb language plpgsql volatile security definer
set search_path = pg_catalog, quotes
as $$
declare
  qid     uuid := (select quote_id from quotes.share_links where token = p_token);
  err     jsonb;
  problem text;
begin
  -- the gate first (it counts, and refuses cheaply without touching the quote), then the
  -- quote's turn — one writer at a time, so the caps count what is really there — and then
  -- what may have changed while this waited for it
  err := quotes.link_write_gate(p_token, p_ip, p_version);
  if err is not null then
    return err;
  end if;
  err := quotes.link_turn(qid, p_token, p_version);
  if err is not null then
    return err;
  end if;
  if p_anchor is null or not quotes.anchor_shown(qid,
       (select doc from quotes.quote_versions where quote_id = qid and version = p_version), p_anchor) then
    return jsonb_build_object('error', 'invalid', 'why', 'אין שיחה כזאת בהצעה / لا توجد محادثة كهذه في العرض');
  end if;
  err := quotes.link_name_problem(p_name);
  if err is not null then
    return err;
  end if;
  problem := quotes.talk_text_problem(p_body, 2000, false);
  if problem is not null then
    return jsonb_build_object('error', 'invalid', 'why', problem);
  end if;
  -- the customer stops at 400 of theirs or 450 in all, Lev Yam at 500: there is always room to answer
  if (select count(*) filter (where side = 'customer') >= 400 or count(*) >= 450
      from quotes.comments where quote_id = qid) then
    return jsonb_build_object('error', 'invalid', 'why', 'השיחה בהצעה הזאת מלאה / المحادثة في هذا العرض ممتلئة');
  end if;
  -- the same message again, as the last word of its thread: sent twice because the first answer was
  -- lost on the way. It is answered as it stands
  if exists (select 1 from (select * from quotes.comments where quote_id = qid and anchor = p_anchor order by id desc limit 1) c
             where c.side = 'customer' and c.version = p_version and c.body = quotes.talk_trim(p_body)
               and c.author_name = quotes.talk_trim(p_name) and c.created_at > clock_timestamp() - interval '10 minutes') then
    return jsonb_build_object('talk', quotes.link_talk(qid, p_version, true));
  end if;
  insert into quotes.comments (quote_id, anchor, side, author_name, body, version, created_at)
  values (qid, p_anchor, 'customer', quotes.talk_trim(p_name), quotes.talk_trim(p_body), p_version, clock_timestamp());
  -- a new question reopens a thread Lev Yam marked handled
  insert into quotes.comment_threads (quote_id, anchor) values (qid, p_anchor)
  on conflict (quote_id, anchor) do update set resolved = false;
  return jsonb_build_object('talk', quotes.link_talk(qid, p_version, true));
end
$$;

-- p_a null = withdraw the request waiting for that detail. Asking for the value
-- the version already shows withdraws it too; asking again for the value already
-- waiting changes nothing.
create or replace function quotes.link_request(p_token text, p_ip text, p_version integer,
                                               p_field text, p_a text, p_b text)
returns jsonb language plpgsql volatile security definer
set search_path = pg_catalog, quotes
as $$
declare
  qid     uuid := (select quote_id from quotes.share_links where token = p_token);
  err     jsonb;
  shown   jsonb;
  a       text := btrim(coalesce(p_a, ''));
  b       text := case when p_field = 'hours' then btrim(coalesce(p_b, '')) else '' end;
  problem text;
  wanted  boolean;
begin
  -- the gate, then the quote's turn (see link_comment): a decision cannot cross the request
  err := quotes.link_write_gate(p_token, p_ip, p_version);
  if err is not null then
    return err;
  end if;
  err := quotes.link_turn(qid, p_token, p_version);
  if err is not null then
    return err;
  end if;
  -- a change is asked only of a quote still waiting for an answer
  if not exists (select 1 from quotes.quotes where id = qid and status = 'sent') then
    return '{"error":"closed"}';
  end if;
  shown := (select doc from quotes.quote_versions where quote_id = qid and version = p_version);
  if p_field is null or p_field not in ('customer', 'contact', 'type', 'date', 'hours', 'guests') then
    return jsonb_build_object('error', 'invalid', 'why', 'פרט שאי אפשר לבקש לשנות / تفصيل لا يمكن طلب تغييره');
  end if;
  if p_a is not null then
    problem := quotes.request_problem(p_field, a, b);
    if problem is not null then
      return jsonb_build_object('error', 'invalid', 'why', problem);
    end if;
  end if;
  wanted := p_a is not null
    -- the value the version shows
    and quotes.request_value(p_field, a, b) is distinct from btrim(coalesce(shown ->> p_field, ''));
  if not (wanted and exists (select 1 from quotes.change_requests
                             where quote_id = qid and field = p_field and status = 'pending'
                               and value_a = a and value_b = b)) then
    if wanted and (select count(*) from quotes.change_requests where quote_id = qid) >= 200 then
      return jsonb_build_object('error', 'invalid', 'why', 'יותר מדי בקשות שינוי בהצעה הזאת / طلبات تغيير كثيرة جدًا في هذا العرض');
    end if;
    update quotes.change_requests
    set status = case when wanted then 'replaced' else 'withdrawn' end, decided_at = clock_timestamp()
    where quote_id = qid and field = p_field and status = 'pending';
    if wanted then
      insert into quotes.change_requests (quote_id, field, value_a, value_b, version)
      values (qid, p_field, a, b, p_version);
    end if;
  end if;
  return jsonb_build_object('talk', quotes.link_talk(qid, p_version, true));
end
$$;

-- ---------------------------------------------------------------------
--  5) Row-Level Security and grants. Read at quotes.view; no client writes.
-- ---------------------------------------------------------------------
alter table quotes.comments        enable row level security;
alter table quotes.comment_threads enable row level security;
alter table quotes.change_requests enable row level security;

drop policy if exists "quotes_comments_select" on quotes.comments;
create policy "quotes_comments_select" on quotes.comments for select to authenticated
  using ((select core.has_permission('quotes.view')));
drop policy if exists "quotes_threads_select" on quotes.comment_threads;
create policy "quotes_threads_select" on quotes.comment_threads for select to authenticated
  using ((select core.has_permission('quotes.view')));
drop policy if exists "quotes_requests_select" on quotes.change_requests;
create policy "quotes_requests_select" on quotes.change_requests for select to authenticated
  using ((select core.has_permission('quotes.view')));

revoke all on quotes.comments        from public, anon, authenticated;
revoke all on quotes.comment_threads from public, anon, authenticated;
revoke all on quotes.change_requests from public, anon, authenticated;
grant select on quotes.comments        to authenticated;
grant select on quotes.comment_threads to authenticated;
grant select on quotes.change_requests to authenticated;

revoke all on function quotes.talk_trim(text) from public, anon, authenticated;
revoke all on function quotes.request_value(text, text, text) from public, anon, authenticated;
revoke all on function quotes.talk_text_problem(text, integer, boolean) from public, anon, authenticated;
revoke all on function quotes.link_name_problem(text) from public, anon, authenticated;
revoke all on function quotes.anchor_shown(uuid, jsonb, text) from public, anon, authenticated;
revoke all on function quotes.request_problem(text, text, text) from public, anon, authenticated;
revoke all on function quotes.link_talk(uuid, integer, boolean) from public, anon, authenticated;
revoke all on function quotes.link_write_gate(text, text, integer) from public, anon, authenticated;
revoke all on function quotes.link_turn(uuid, text, integer) from public, anon, authenticated;

revoke all on function quotes.post_reply(uuid, text, text) from public, anon, authenticated;
grant execute on function quotes.post_reply(uuid, text, text) to authenticated;
revoke all on function quotes.set_thread_resolved(uuid, text, boolean) from public, anon, authenticated;
grant execute on function quotes.set_thread_resolved(uuid, text, boolean) to authenticated;
revoke all on function quotes.decide_request(bigint, boolean) from public, anon, authenticated;
grant execute on function quotes.decide_request(bigint, boolean) to authenticated;

-- the Edge Function's calls: 65's two (link_view redefined above keeps its grant) and these two
revoke all on function quotes.link_view(text, text) from public, anon, authenticated;
grant execute on function quotes.link_view(text, text) to service_role;
revoke all on function quotes.link_comment(text, text, integer, text, text, text) from public, anon, authenticated;
grant execute on function quotes.link_comment(text, text, integer, text, text, text) to service_role;
revoke all on function quotes.link_request(text, text, integer, text, text, text) from public, anon, authenticated;
grant execute on function quotes.link_request(text, text, integer, text, text, text) to service_role;

-- =====================================================================
-- schema/67_quotes_agreement.sql
-- =====================================================================
-- =====================================================================
--  Lev Yam platform — QUOTES: both sides agree on a published version
--  (shared-quote plan, stage 5; ADR 0084 decisions 1, 4 and 8).
--  Run AFTER 66_quotes_comments.sql. Idempotent; safe to re-run. One
--  management-API call per tier.
--
--    * quotes.approvals — one side's approval of one published version: Lev
--      Yam's ('owner', by a quotes.manage holder) or the customer's — on the
--      link ('link', with the name they typed) or given outside it and recorded
--      by Lev Yam ('owner_manual', with a note saying how). Never changed. An
--      approval counts only while its version is the latest, so publishing a
--      new version voids every approval of the one before.
--    * The two come in either order. When both sides approved the latest
--      version the quote is agreed: in the same statement it becomes
--      'approved' and its contract is built from the template and from the
--      quote as it stood when that version was published — the version is the
--      contract's appendix (נספח א׳), never the working copy edited since.
--    * quotes.quote_versions.appendix — that copy, kept by the database when a
--      version is published (the phone and the e-mail included, for the paper;
--      the link never reads it). Publishing also deletes a contract that was
--      not signed: it no longer says what is offered (the owner's approved mock).
--    * A published quote becomes 'approved' only by both approvals, and an
--      agreed one goes back to a draft, 'sent' or 'expired' only through a new
--      version (a trigger). A quote never published keeps the status select.
--    * The customer's page reads who approved the version it shows and, once
--      agreed, the contract (quotes.link_view, redefined here), and approves
--      through quotes.link_approve — the quote-link Edge Function's call.
--
--  Redefines quotes.contract_basis (64), quotes.anchor_shown and
--  quotes.link_view (66): re-applying 64 or 66 alone brings back their earlier
--  forms, so apply this file after them again (as with 30 and 65).
-- =====================================================================

-- ---------------------------------------------------------------------
--  1) Tables
-- ---------------------------------------------------------------------
alter table quotes.quote_versions add column if not exists appendix jsonb;

create table if not exists quotes.approvals (
  id          bigint generated always as identity primary key,
  quote_id    uuid not null,
  version     integer not null,
  side        text not null check (side in ('owner', 'customer')),
  method      text not null check (method in ('link', 'owner', 'owner_manual')),
  -- the name the customer typed on the link
  name        text check (name is null or char_length(name) between 1 and 80),
  -- how the customer approved, as Lev Yam recorded it
  note        text check (note is null or char_length(note) between 1 and 140),
  -- the quotes.manage holder who approved or recorded it; none for the link
  by_user     uuid references auth.users(id),
  created_at  timestamptz not null default clock_timestamp(),
  foreign key (quote_id, version) references quotes.quote_versions (quote_id, version) on delete cascade,
  unique (quote_id, version, side),
  check ((side = 'owner') = (method = 'owner')),
  check ((method = 'link') = (name is not null)),
  check ((method = 'owner_manual') = (note is not null)),
  check (method <> 'link' or by_user is null)
);

-- An approval given is never changed. (Deleting the quote takes it with the version.)
create or replace function quotes.approval_immutable()
returns trigger language plpgsql
set search_path = pg_catalog
as $$
begin
  raise exception 'אישור שניתן אינו משתנה / الموافقة المعطاة لا تتغير';
end
$$;
drop trigger if exists quotes_approvals_immutable on quotes.approvals;
create trigger quotes_approvals_immutable
  before update on quotes.approvals
  for each row execute function quotes.approval_immutable();

-- The quote as it is stored is the latest version exactly: what the customer reads, and the copy a
-- contract takes (which also holds the phone and the e-mail). False before the first version, and
-- for a version that kept no copy: publishing again is what gives it one. Stricter than
-- unpublished_changes (68), which asks only about what the customer reads.
create or replace function quotes.is_published(q quotes.quotes)
returns boolean language sql stable
set search_path = pg_catalog, quotes
as $$
  select coalesce((select v.doc = quotes.version_doc(q) and v.appendix = quotes.contract_appendix(q)
                   from quotes.quote_versions v where v.quote_id = q.id order by v.version desc limit 1), false)
$$;

-- For the share tab: a new version would hold something new. publish_version refuses one that would not.
create or replace function quotes.publish_due(p_quote uuid)
returns boolean language plpgsql stable security definer
set search_path = pg_catalog, quotes
as $$
begin
  perform core.require('quotes.view');
  return (select not quotes.is_published(q) from quotes.quotes q where q.id = p_quote);
end
$$;

-- A version is published only when something changed since the last: a new one voids the approvals
-- and drops the contract, so one that says the same would only undo them.
-- Publishing keeps the copy a contract would take, and drops a contract not
-- yet signed. A change the customer asked for, and this version makes, is granted:
-- it waits no more. publish_version (65) is the only writer and holds the quote's lock.
-- SECURITY DEFINER: the copy and the contract are written whoever publishes.
create or replace function quotes.version_published()
returns trigger language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
begin
  if (select quotes.is_published(q) from quotes.quotes q where q.id = new.quote_id) then
    raise exception 'לא השתנה דבר מאז הגרסה האחרונה — אין מה לפרסם / لم يتغيّر شيء منذ النسخة الأخيرة — لا شيء للنشر';
  end if;
  new.appendix := (select quotes.contract_appendix(q) from quotes.quotes q where q.id = new.quote_id);
  delete from quotes.contracts where quote_id = new.quote_id and status <> 'signed';
  update quotes.change_requests r
  set status = 'accepted', decided_at = clock_timestamp(), decided_by = auth.uid()
  where r.quote_id = new.quote_id and r.status = 'pending'
    and quotes.request_value(r.field, r.value_a, r.value_b) = btrim(coalesce(new.doc ->> r.field, ''));
  -- published after what it grants: link_talk's "changed" is for what the next version will show
  new.published_at := clock_timestamp();
  return new;
end
$$;
drop trigger if exists quotes_versions_published on quotes.quote_versions;
create trigger quotes_versions_published
  before insert on quotes.quote_versions
  for each row execute function quotes.version_published();

-- ---------------------------------------------------------------------
--  2) The rule, in one place
-- ---------------------------------------------------------------------
-- The version the customer sees: the latest published; null before the first.
create or replace function quotes.latest_version(p_quote uuid)
returns integer language sql stable
set search_path = pg_catalog, quotes
as $$
  select max(v.version) from quotes.quote_versions v where v.quote_id = p_quote
$$;

-- Both sides approved the latest published version.
create or replace function quotes.is_agreed(p_quote uuid)
returns boolean language sql stable
set search_path = pg_catalog, quotes
as $$
  select count(distinct a.side) = 2
  from quotes.approvals a
  where a.quote_id = p_quote and a.version = quotes.latest_version(p_quote)
$$;

-- A published quote's contract takes the version both sides approved: the copy
-- kept when it was published, over the quote's own columns (64 builds from what
-- this returns). Before both approved there is no contract to build.
create or replace function quotes.contract_basis(q quotes.quotes)
returns quotes.quotes language plpgsql stable
set search_path = pg_catalog, quotes
as $$
declare
  copy jsonb;
begin
  if not exists (select 1 from quotes.quote_versions v where v.quote_id = q.id) then
    return q;
  end if;
  if not quotes.is_agreed(q.id) then
    raise exception 'להצעה שפורסמה נוצר הסכם כששני הצדדים אישרו את הגרסה האחרונה — בלשונית שיתוף / يُنشأ اتفاق لعرض منشور عندما يوافق الطرفان على النسخة الأخيرة — في تبويب المشاركة';
  end if;
  select v.appendix into copy from quotes.quote_versions v where v.quote_id = q.id and v.version = quotes.latest_version(q.id);
  if copy is null then
    raise exception 'הגרסה הזאת פורסמה לפני שנשמר ממנה עותק להסכם — פרסמו גרסה חדשה / نُشرت هذه النسخة قبل حفظ نسخة للاتفاقية — انشروا نسخة جديدة';
  end if;
  return jsonb_populate_record(q, copy);
end
$$;

-- Why the latest version cannot be approved now, in Lev Yam's words, or null:
-- the version on screen is not the latest, the quote is not waiting for an
-- answer (sent, within its validity), its event's day has passed, or the contract it would make cannot be
-- made (an empty template; a version published before this file kept no copy).
-- The caller has checked that the quote is open (quotes.share_closed).
create or replace function quotes.approve_problem(q quotes.quotes, p_version integer)
returns text language sql stable
set search_path = pg_catalog, quotes
as $$
  select case
    when p_version is distinct from quotes.latest_version(q.id)
      then 'גרסה חדשה יותר כבר פורסמה — טענו את ההצעה מחדש / نُشرت نسخة أحدث — أعيدوا تحميل العرض'
    when q.status <> 'sent' or q.valid_until < quotes.local_today()
      then 'אפשר לאשר רק הצעה שממתינה לתשובה ועוד בתוקף / يمكن الموافقة فقط على عرض ينتظر ردًّا وما زال ساريًا'
    -- the day the version says: the working copy may hold another, not published yet
    when (select (v.doc ->> 'date')::date from quotes.quote_versions v where v.quote_id = q.id and v.version = p_version) < quotes.local_today()
      then 'תאריך האירוע עבר — עדכנו אותו ופרסמו גרסה חדשה לפני האישור / مرّ تاريخ المناسبة — حدّثوه وانشروا نسخة جديدة قبل الموافقة'
    when coalesce((select s.contract_template from quotes.settings s where s.id), '{}'::jsonb) = '{}'::jsonb
      then 'תבנית ההסכם ריקה — מלאו אותה בהגדרות לפני האישור / قالب الاتفاقية فارغ — املؤوه في الإعدادات قبل الموافقة'
    when (select v.appendix from quotes.quote_versions v where v.quote_id = q.id and v.version = p_version) is null
      then 'הגרסה הזאת פורסמה לפני שנשמר ממנה עותק להסכם — פרסמו גרסה חדשה / نُشرت هذه النسخة قبل حفظ نسخة للاتفاقية — انشروا نسخة جديدة'
  end
$$;

-- Once both sides approved the latest version: 'approved', and the contract
-- built from it — made, or built again in place of an unsigned one. Called by
-- an approval, under the quote's lock. Returns whether the quote is agreed.
create or replace function quotes.agree_if_both(p_quote uuid)
returns boolean language plpgsql
set search_path = pg_catalog, quotes
as $$
begin
  if not quotes.is_agreed(p_quote) then
    return false;
  end if;
  update quotes.quotes set status = 'approved' where id = p_quote and status <> 'approved';
  perform quotes.build_contract(p_quote,
    case when exists (select 1 from quotes.contracts c where c.quote_id = p_quote) then 'rebuild' else 'create' end);
  return true;
end
$$;

-- The status of a published quote follows the agreement: 'approved' only when
-- both sides approved the latest version (or its contract was signed — the
-- signing trigger of 30 sets it), and an agreed quote never waits for an answer
-- again (draft, sent, expired), from whatever status; that is a new version, which publishing makes
-- (its first act sets the version, so the agreement is gone by the time it
-- sends the quote). SECURITY DEFINER: it reads the approvals whoever writes.
create or replace function quotes.check_agreed_status()
returns trigger language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
begin
  if new.status is not distinct from old.status
     or not exists (select 1 from quotes.quote_versions v where v.quote_id = new.id) then
    return new;
  end if;
  if new.status = 'approved' and not quotes.is_agreed(new.id)
     and not exists (select 1 from quotes.contracts c where c.quote_id = new.id and c.status = 'signed') then
    raise exception 'הצעה שפורסמה מאושרת כששני הצדדים אישרו את הגרסה שהלקוח רואה — בלשונית שיתוף / العرض المنشور يُعتمد عندما يوافق الطرفان على النسخة التي يراها الزبون — في تبويب المشاركة';
  end if;
  -- from any status: declined and back to sent would otherwise wait again with the contract on the link
  if new.status in ('draft', 'sent', 'expired') and quotes.is_agreed(new.id) then
    raise exception 'שני הצדדים אישרו את ההצעה — שינוי הוא גרסה חדשה, בלשונית שיתוף / وافق الطرفان على العرض — التغيير نسخة جديدة، في تبويب المشاركة';
  end if;
  return new;
end
$$;
drop trigger if exists quotes_quotes_agreed_status on quotes.quotes;
create trigger quotes_quotes_agreed_status
  before update of status on quotes.quotes
  for each row execute function quotes.check_agreed_status();

-- ---------------------------------------------------------------------
--  3) Lev Yam's side: approving needs quotes.manage, quotes.view and — as it
--     commits Lev Yam to the contract, and lets its saved signature onto it —
--     quotes.contracts. Recording the customer's approval needs the first two;
--     what stands in the way is read with quotes.view.
-- ---------------------------------------------------------------------
-- Why Lev Yam cannot approve a version now — or record the customer's approval
-- of it — in their words; null when they can. The quote is closed or signed, the
-- version cannot be approved (approve_problem), or the working copy holds a change
-- the customer does not see yet: what the next publish would show differs from it.
create or replace function quotes.approve_refusal(q quotes.quotes, p_version integer)
returns text language sql stable
set search_path = pg_catalog, quotes
as $$
  select case quotes.share_closed(q)
    when 'closed' then 'הצעה שנדחתה, שולמה או הועברה לארכיון אינה מאושרת / لا يُعتمد عرض مرفوض أو مدفوع أو مؤرشف'
    when 'signed' then 'ההסכם כבר נחתם / الاتفاقية موقّعة'
    else coalesce(quotes.approve_problem(q, p_version),
      case when quotes.version_doc(q) is distinct from
                (select v.doc from quotes.quote_versions v where v.quote_id = q.id and v.version = p_version)
        then 'בהצעה יש שינויים שהלקוח עוד לא רואה — פרסמו אותם, ואשרו את הגרסה החדשה / في العرض تغييرات لا يراها الزبون بعد — انشروها ووافقوا على النسخة الجديدة'
      end)
  end
$$;

-- For the share tab: why the version the customer sees cannot be approved now,
-- or null (also before the first version, when there is nothing to approve).
create or replace function quotes.approve_blocker(p_quote uuid)
returns text language plpgsql stable security definer
set search_path = pg_catalog, quotes
as $$
begin
  perform core.require('quotes.view');
  return (select quotes.approve_refusal(q, quotes.latest_version(q.id))
          from quotes.quotes q where q.id = p_quote and quotes.latest_version(q.id) is not null);
end
$$;

-- p_note null: Lev Yam approves the version. A note: the customer approved it
-- outside the link (by phone, in person) and Lev Yam records it, saying how.
-- Either way only the version the customer sees, with nothing unpublished on the
-- quote; the same approval twice is one. Returns the quote as it now stands.
create or replace function quotes.approve_version(p_quote uuid, p_version integer, p_note text default null)
returns quotes.quotes language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
declare
  q       quotes.quotes;
  v_side  text := case when p_note is null then 'owner' else 'customer' end;
  problem text;
begin
  perform core.require('quotes.manage');
  perform core.require('quotes.view');
  if p_note is null then
    perform core.require('quotes.contracts');
  end if;
  select * into q from quotes.quotes where id = p_quote for update;
  if not found then
    raise exception 'ההצעה לא נמצאה / لم يُعثر على العرض';
  end if;
  if exists (select 1 from quotes.approvals a where a.quote_id = p_quote and a.version = p_version and a.side = v_side) then
    return q;
  end if;
  problem := quotes.approve_refusal(q, p_version);
  if problem is not null then
    raise exception '%', problem;
  end if;
  if p_note is not null and quotes.talk_text_problem(p_note, 140, true) is not null then
    raise exception 'כתבו בשורה אחת, עד 140 תווים, איך הלקוח אישר / اكتبوا بسطر واحد، حتى 140 حرفًا، كيف وافق الزبون';
  end if;
  insert into quotes.approvals (quote_id, version, side, method, note, by_user)
  values (p_quote, p_version, v_side, case when p_note is null then 'owner' else 'owner_manual' end,
          quotes.talk_trim(p_note), auth.uid());
  perform quotes.agree_if_both(p_quote);
  select * into q from quotes.quotes where id = p_quote;
  return q;
end
$$;

-- ---------------------------------------------------------------------
--  4) The customer's side: called by the quote-link Edge Function alone.
-- ---------------------------------------------------------------------
-- The contract as the customer's page shows it, once both sides agreed on the
-- latest version: its clauses, and the lines of "עיקרי ההסכם" that hold a value —
-- without the phone and the e-mail (the contract keeps them for the paper; the
-- link needs neither). Null before.
create or replace function quotes.link_contract(p_quote uuid)
returns jsonb language sql stable
set search_path = pg_catalog, quotes
as $$
  select jsonb_build_object(
    'clauses', coalesce((select jsonb_agg(jsonb_build_object('id', k ->> 'id', 'title', k ->> 'title', 'text', k ->> 'text') order by o)
                         from jsonb_array_elements(c.content -> 'clauses') with ordinality e(k, o)), '[]'::jsonb),
    'facts',   coalesce((select jsonb_agg(jsonb_build_object('label', f ->> 'label', 'value', f ->> 'value', 'note', coalesce(f ->> 'note', '')) order by o)
                         from jsonb_array_elements(c.content -> 'facts') with ordinality e(f, o)
                         where f ->> 'key' not in ('phone', 'email') and btrim(coalesce(f ->> 'value', '')) <> ''), '[]'::jsonb))
  from quotes.contracts c
  where c.quote_id = p_quote and c.content ->> 'v' = '2' and quotes.is_agreed(p_quote)
$$;

-- 66's rule, with the clauses of the contract the page shows.
create or replace function quotes.anchor_shown(p_quote uuid, p_doc jsonb, p_anchor text)
returns boolean language sql stable
set search_path = pg_catalog, quotes
as $$
  select p_anchor = 'general'
      or (p_anchor like 'line:%' and exists (
            select 1 from jsonb_array_elements(coalesce(p_doc -> 'lines', '[]')) l
            where l ->> 'id' = substr(p_anchor, 6)))
      or (p_anchor like 'clause:%' and exists (
            select 1 from quotes.contracts c, jsonb_array_elements(coalesce(c.content -> 'clauses', '[]')) k
            where c.quote_id = p_quote and c.content ->> 'v' = '2' and k ->> 'id' = substr(p_anchor, 8))
          and quotes.is_agreed(p_quote))
$$;

-- Who approved the version on screen, and whether the customer may approve it
-- now: on an open link, a quote waiting for an answer they have not given.
create or replace function quotes.link_agreement(p_quote uuid, p_version integer, p_open boolean)
returns jsonb language sql stable
set search_path = pg_catalog, quotes
as $$
  with a as (
    select coalesce(bool_or(side = 'owner'), false) as us, coalesce(bool_or(side = 'customer'), false) as you
    from quotes.approvals where quote_id = p_quote and version = p_version
  )
  select jsonb_build_object(
    'us', a.us,
    'you', a.you,
    'canApprove', p_open and not a.you and exists (
      select 1 from quotes.quotes q where q.id = p_quote and quotes.approve_problem(q, p_version) is null))
  from a
$$;

-- What the page shows beside the version: the conversation, the agreement, the contract.
create or replace function quotes.link_more(p_quote uuid, p_version integer, p_open boolean)
returns jsonb language sql stable
set search_path = pg_catalog, quotes
as $$
  select jsonb_build_object(
    'talk',      quotes.link_talk(p_quote, p_version, p_open),
    'agreement', quotes.link_agreement(p_quote, p_version, p_open),
    'contract',  quotes.link_contract(p_quote))
$$;

create or replace function quotes.link_view(p_token text, p_ip text)
returns jsonb language plpgsql volatile security definer
set search_path = pg_catalog, quotes
as $$
declare
  r jsonb := quotes.link_open(p_token, p_ip, null);
begin
  if r ? 'error' then
    return r;
  end if;
  return r || quotes.link_more((select quote_id from quotes.share_links where token = p_token),
                               (r ->> 'version')::integer, r ->> 'state' = 'open');
end
$$;

-- The customer approves the version on their screen, with their name. The link's
-- checks and limits first, then the quote's turn (66's link_write_gate and
-- link_turn); an approval already given — on the link or recorded by Lev Yam — is
-- answered as it stands. Answers with the conversation, the agreement and, once
-- agreed, the contract; or an error: those of the gate, and
--   closed  — the quote no longer waits for an answer
--   invalid — a name that cannot be stored, or a contract that cannot be made now
create or replace function quotes.link_approve(p_token text, p_ip text, p_version integer, p_name text)
returns jsonb language plpgsql volatile security definer
set search_path = pg_catalog, quotes
as $$
declare
  qid uuid := (select quote_id from quotes.share_links where token = p_token);
  err jsonb;
  q   quotes.quotes;
begin
  err := quotes.link_write_gate(p_token, p_ip, p_version);
  if err is not null then
    return err;
  end if;
  err := quotes.link_turn(qid, p_token, p_version);
  if err is not null then
    return err;
  end if;
  if not exists (select 1 from quotes.approvals a where a.quote_id = qid and a.version = p_version and a.side = 'customer') then
    select * into q from quotes.quotes where id = qid;
    if q.status <> 'sent' then
      return '{"error":"closed"}';
    end if;
    if quotes.approve_problem(q, p_version) is not null then
      return jsonb_build_object('error', 'invalid', 'why', 'אי אפשר לאשר את ההצעה כרגע — כתבו לנו בוואטסאפ / لا يمكن الموافقة على العرض حاليًا — اكتبوا لنا على واتساب');
    end if;
    err := quotes.link_name_problem(p_name);
    if err is not null then
      return err;
    end if;
    insert into quotes.approvals (quote_id, version, side, method, name)
    values (qid, p_version, 'customer', 'link', quotes.talk_trim(p_name));
    perform quotes.agree_if_both(qid);
  end if;
  return quotes.link_more(qid, p_version, true);
end
$$;

-- ---------------------------------------------------------------------
--  5) Row-Level Security and grants. Read at quotes.view; no client writes.
-- ---------------------------------------------------------------------
alter table quotes.approvals enable row level security;
drop policy if exists "quotes_approvals_select" on quotes.approvals;
create policy "quotes_approvals_select" on quotes.approvals for select to authenticated
  using ((select core.has_permission('quotes.view')));
revoke all on quotes.approvals from public, anon, authenticated;
grant select on quotes.approvals to authenticated;

revoke all on function quotes.approval_immutable() from public, anon, authenticated;
revoke all on function quotes.version_published() from public, anon, authenticated;
revoke all on function quotes.is_published(quotes.quotes) from public, anon, authenticated;
revoke all on function quotes.publish_due(uuid) from public, anon, authenticated;
grant execute on function quotes.publish_due(uuid) to authenticated;
revoke all on function quotes.latest_version(uuid) from public, anon, authenticated;
revoke all on function quotes.is_agreed(uuid) from public, anon, authenticated;
revoke all on function quotes.contract_basis(quotes.quotes) from public, anon, authenticated;
revoke all on function quotes.approve_problem(quotes.quotes, integer) from public, anon, authenticated;
revoke all on function quotes.approve_refusal(quotes.quotes, integer) from public, anon, authenticated;
revoke all on function quotes.agree_if_both(uuid) from public, anon, authenticated;
revoke all on function quotes.check_agreed_status() from public, anon, authenticated;
revoke all on function quotes.link_contract(uuid) from public, anon, authenticated;
revoke all on function quotes.anchor_shown(uuid, jsonb, text) from public, anon, authenticated;
revoke all on function quotes.link_agreement(uuid, integer, boolean) from public, anon, authenticated;
revoke all on function quotes.link_more(uuid, integer, boolean) from public, anon, authenticated;

revoke all on function quotes.approve_blocker(uuid) from public, anon, authenticated;
grant execute on function quotes.approve_blocker(uuid) to authenticated;
revoke all on function quotes.approve_version(uuid, integer, text) from public, anon, authenticated;
grant execute on function quotes.approve_version(uuid, integer, text) to authenticated;

-- the Edge Function's calls: link_view (redefined above keeps its grant) and this one
revoke all on function quotes.link_view(text, text) from public, anon, authenticated;
grant execute on function quotes.link_view(text, text) to service_role;
revoke all on function quotes.link_approve(text, text, integer, text) from public, anon, authenticated;
grant execute on function quotes.link_approve(text, text, integer, text) to service_role;

-- =====================================================================
-- schema/68_quotes_signing.sql
-- =====================================================================
-- =====================================================================
--  Lev Yam platform — QUOTES: the contract is signed
--  (shared-quote plan, stage 6; ADR 0084 decisions 5–8).
--  Run AFTER 67_quotes_agreement.sql (and 50_storage.sql, which holds the
--  quotes-docs policies of the signed file). Idempotent; safe to re-run. One
--  management-API call per tier.
--
--    * quotes.contract_signatures — the record of a signing, never changed:
--      on the link ('link') the name, the ID or company number, the drawn
--      signature as strokes, the time, the address and the device, the hash of
--      the contract signed and Lev Yam's signature as it stood at that moment;
--      on paper ('paper', the owner's fallback) the name, the signed file in
--      quotes-docs and the user who recorded it; closed by Lev Yam alone
--      ('owner', the customer did not sign) Lev Yam's signature and the user
--      who closed it. The signer's name then says so wherever it is shown.
--    * The terms of a contract (quotes.contract_terms) are exactly what the link
--      shows: the parties, Lev Yam's signer, the key facts, the clauses and the
--      customer's declaration. The link carries their hash; signing sends it
--      back, and terms changed since are refused, so nobody signs what they did
--      not see. The record keeps the hash.
--    * Signing is one call: the record, then 'signed' and the signer fields
--      (the triggers of 30 and 40 then confirm the event and plan the money).
--      It takes the quote's lock first, then the contract's — the order
--      every writer of both keeps (publishing deletes an unsigned contract under
--      the quote's lock) — and a second signature is refused.
--    * quotes.link_sign — the quote-link Edge Function's call; quotes.mark_signed_paper
--      — Lev Yam's, with the signed file; quotes.sign_without_customer — Lev Yam's
--      alone, for holders of quotes.sign_alone (the owner role). The link's contract now carries its hash and,
--      once signed, the signature (quotes.link_contract, redefined here).
--    * The money of a quote: no total below zero, no deposit past 100%, and a
--      signed or paid quote's lines and totals never change (checked on every
--      write from now on, after the totals are worked out; rows already stored
--      are not re-checked).
--
--  Redefines quotes.link_contract (67): re-applying 67 alone brings back its
--  earlier form, so apply this file after it again (as with 30 and 65).
-- =====================================================================

-- ---------------------------------------------------------------------
--  1) Tables
-- ---------------------------------------------------------------------
-- Lev Yam's signature as the settings hold it, fit to add to a signed contract:
-- a PNG data URL of up to 400 KB. The record's check and link_sign's copy both ask this.
create or replace function quotes.owner_signature_ok(p text)
returns boolean language sql immutable
set search_path = pg_catalog
as $$
  select p ~ '^data:image/png;base64,[A-Za-z0-9+/]+={0,2}$' and octet_length(p) <= 400000
$$;

create table if not exists quotes.contract_signatures (
  id              bigint generated always as identity primary key,
  contract_id     uuid not null unique references quotes.contracts(id) on delete cascade,
  quote_id        uuid not null references quotes.quotes(id) on delete cascade,
  -- the published version the customer signed on the link; null on paper
  version         integer,
  method          text not null,
  signer_name     text not null check (char_length(signer_name) between 1 and 80),
  -- an Israeli ID or company number, nine digits, its check digit right (quotes.id_number)
  id_number       text check (id_number ~ '^[0-9]{9}$'),
  -- the drawn signature: [{ aspect, pts: [x, y, …] }], rebuilt by quotes.sig_strokes
  strokes         jsonb,
  -- Lev Yam's signature at the moment the customer signed (owner_secrets), or none saved then
  owner_signature text check (quotes.owner_signature_ok(owner_signature)),
  ip              inet,
  user_agent      text check (char_length(user_agent) between 1 and 300),
  -- the signed file in quotes-docs, '<quote id>/signed-<ms>.<ext>'
  document_path   text,
  -- who recorded a paper signature
  by_user         uuid references auth.users(id),
  -- the hash of what was signed: the terms (quotes.contract_terms); an old page's contract, all of it
  content_hash    text not null check (content_hash ~ '^[0-9a-f]{64}$'),
  signed_at       timestamptz not null default clock_timestamp(),
  check (method <> 'link' or (version is not null and id_number is not null and strokes is not null
                              and document_path is null and by_user is null)),
  check (method <> 'paper' or (document_path is not null and by_user is not null and id_number is null
                               and strokes is null and owner_signature is null and ip is null and user_agent is null))
);
-- apart from the table, so a table made before a kind was added takes it too
alter table quotes.contract_signatures
  drop constraint if exists contract_signatures_method_check,
  drop constraint if exists contract_signatures_owner_check,
  add constraint contract_signatures_method_check check (method in ('link', 'paper', 'owner')),
  add constraint contract_signatures_owner_check
    check (method <> 'owner' or (owner_signature is not null and by_user is not null and version is not null and id_number is null
                                 and strokes is null and document_path is null and ip is null and user_agent is null));
-- how the contract was signed, on the contract itself: the record is read only with
-- quotes.contracts, and whoever sees the contract must see that the customer did not sign it
alter table quotes.contracts add column if not exists signed_method text;
create index if not exists contract_signatures_quote_idx on quotes.contract_signatures (quote_id);

-- A signing is a legal record: never changed, never removed (the signed
-- contract it belongs to cannot be deleted either — 30's guard).
create or replace function quotes.signature_immutable()
returns trigger language plpgsql
set search_path = pg_catalog
as $$
begin
  raise exception 'רישום חתימה אינו משתנה ואינו נמחק / سجل التوقيع لا يتغير ولا يُحذف';
end
$$;
drop trigger if exists quotes_signatures_immutable on quotes.contract_signatures;
create trigger quotes_signatures_immutable
  before update or delete on quotes.contract_signatures
  for each row execute function quotes.signature_immutable();

-- ---------------------------------------------------------------------
--  2) What a signature is
-- ---------------------------------------------------------------------
create or replace function quotes.contract_hash(p_content jsonb)
returns text language sql immutable
set search_path = pg_catalog
as $$
  select encode(sha256(convert_to(p_content::text, 'UTF8')), 'hex')
$$;

-- What the customer reads and signs of a contract built by 64 ("v": 2): the
-- parties, Lev Yam's signer, the key facts (not the customer's own phone and
-- e-mail, which the link never carries, nor an empty line), the clauses and the
-- declaration. The link shows this and nothing else of the contract, so this is
-- what its hash covers.
create or replace function quotes.contract_terms(c quotes.contracts)
returns jsonb language sql immutable
set search_path = pg_catalog
as $$
  select jsonb_build_object(
    'company',     coalesce(c.content ->> 'company', ''),
    'customer',    coalesce(c.content ->> 'customer', ''),
    'signer',      coalesce(c.content ->> 'signer', ''),
    'declaration', coalesce(c.content ->> 'declaration', ''),
    'clauses', coalesce((select jsonb_agg(jsonb_build_object('id', k ->> 'id', 'title', k ->> 'title', 'text', k ->> 'text') order by o)
                         from jsonb_array_elements(c.content -> 'clauses') with ordinality e(k, o)), '[]'::jsonb),
    'facts',   coalesce((select jsonb_agg(jsonb_build_object('label', f ->> 'label', 'value', f ->> 'value', 'note', coalesce(f ->> 'note', '')) order by o)
                         from jsonb_array_elements(c.content -> 'facts') with ordinality e(f, o)
                         where f ->> 'key' not in ('phone', 'email') and btrim(coalesce(f ->> 'value', '')) <> ''), '[]'::jsonb))
$$;

-- The hash a signing keeps: of the terms; of an old page's contract (not "v": 2,
-- never on a link, signed on paper only), of all of it.
create or replace function quotes.signed_hash(c quotes.contracts)
returns text language sql immutable
set search_path = pg_catalog, quotes
as $$
  select quotes.contract_hash(case when c.content ->> 'v' = '2' then quotes.contract_terms(c) else c.content end)
$$;

-- An Israeli ID number or company number (ח.פ., ע.מ.) as nine digits, or null
-- when it is not one: 5 to 9 digits — Arabic-Indic and Persian digits read as
-- the digits they are, spaces, dashes and dots dropped — padded
-- with zeros, whose check digit is right (the Population Authority's rule, which
-- company numbers keep too).
create or replace function quotes.id_number(p text)
returns text language plpgsql immutable
set search_path = pg_catalog
as $$
declare
  d text := translate(regexp_replace(coalesce(p, ''), '[[:space:].-]', '', 'g'),
                      '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', '01234567890123456789');
  s integer := 0;
  k integer;
begin
  if d !~ '^[0-9]{5,9}$' then
    return null;
  end if;
  d := lpad(d, 9, '0');
  if d = '000000000' then
    return null;
  end if;
  for i in 1 .. 9 loop
    k := substr(d, i, 1)::integer * (2 - i % 2);
    s := s + case when k > 9 then k - 9 else k end;
  end loop;
  return case when s % 10 = 0 then d end;
end
$$;

-- A drawn signature as the page's pad keeps it — 1 to 80 strokes, each the pad's
-- width ÷ height (0.2–10) and its points as fractions of it (0–1), 3 to 2,000
-- points in all — rebuilt from its numbers alone (rounded to three places, any
-- other key dropped), or null for anything else. What is stored is only ever
-- this: nothing the page sent passes through as it came.
create or replace function quotes.sig_strokes(p jsonb)
returns jsonb language plpgsql immutable
set search_path = pg_catalog
as $$
begin
  -- one check per statement, so each cast below runs only on what the one before let through
  if p is null or jsonb_typeof(p) <> 'array' or jsonb_array_length(p) not between 1 and 80
     or octet_length(p::text) > 60000 then
    return null;
  end if;
  if exists (select 1 from jsonb_array_elements(p) s
             where jsonb_typeof(s) <> 'object' or jsonb_typeof(s -> 'aspect') is distinct from 'number'
                or jsonb_typeof(s -> 'pts') is distinct from 'array') then
    return null;
  end if;
  if exists (select 1 from jsonb_array_elements(p) s
             where (s ->> 'aspect')::numeric not between 0.2 and 10
                or jsonb_array_length(s -> 'pts') = 0 or jsonb_array_length(s -> 'pts') % 2 <> 0)
     or (select sum(jsonb_array_length(s -> 'pts')) from jsonb_array_elements(p) s) not between 6 and 4000 then
    return null;
  end if;
  if exists (select 1 from jsonb_array_elements(p) s, jsonb_array_elements(s -> 'pts') x
             where jsonb_typeof(x) <> 'number') then
    return null;
  end if;
  if exists (select 1 from jsonb_array_elements(p) s, jsonb_array_elements(s -> 'pts') x
             where (x #>> '{}')::numeric not between 0 and 1) then
    return null;
  end if;
  return (
    select jsonb_agg(jsonb_build_object(
             'aspect', round((s ->> 'aspect')::numeric, 3),
             'pts', (select jsonb_agg(round((x #>> '{}')::numeric, 3) order by xo)
                     from jsonb_array_elements(s -> 'pts') with ordinality e(x, xo)))
           order by so)
    from jsonb_array_elements(p) with ordinality u(s, so));
end
$$;

-- ---------------------------------------------------------------------
--  3) The money of a signed or paid quote stays as it was agreed
-- ---------------------------------------------------------------------
-- NOT VALID: every write from now on is checked; the rows already stored are
-- not (none is known to break it — staging and production are counted before
-- this file is applied there). The trigger below says why in both languages;
-- the checks hold whatever writes past it.
alter table quotes.quotes drop constraint if exists quotes_quotes_deposit_range;
alter table quotes.quotes add constraint quotes_quotes_deposit_range
  check (deposit_pct between 0 and 100) not valid;
alter table quotes.quotes drop constraint if exists quotes_quotes_total_nonneg;
alter table quotes.quotes add constraint quotes_quotes_total_nonneg
  check (final_price >= 0) not valid;

-- Judges the totals as 62's quotes_quotes_totals worked them out: its name sorts
-- after that trigger's, and Postgres fires a table's triggers in name order.
-- SECURITY DEFINER: a writer who cannot read contracts is held by it too.
create or replace function quotes.money_rules()
returns trigger language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
begin
  if tg_op = 'UPDATE'
     and (new.content, new.subtotal, new.discount_pct, new.final_price, new.vat_rate, new.deposit_pct)
         is not distinct from
         (old.content, old.subtotal, old.discount_pct, old.final_price, old.vat_rate, old.deposit_pct) then
    return new;
  end if;
  if new.final_price < 0 then
    raise exception 'סה״כ ההצעה אינו יכול להיות מתחת לאפס / لا يمكن أن يكون مجموع العرض أقل من صفر';
  end if;
  if new.deposit_pct not between 0 and 100 then
    raise exception 'המקדמה היא בין 0 ל־100 אחוז / العربون بين 0 و100 بالمئة';
  end if;
  -- an update the owner approved (69, ADR 0100) is the one way past it
  if tg_op = 'UPDATE' and coalesce(current_setting('levyam.quote_amend', true), '') <> 'on'
     and (old.status = 'paid'
          or exists (select 1 from quotes.contracts c where c.quote_id = old.id and c.status = 'signed')) then
    raise exception 'הצעה שנחתמה או שולמה אינה משתנה — שינוי הוא הצעה חדשה / العرض الموقّع أو المدفوع لا يتغير — التغيير عرض جديد';
  end if;
  return new;
end
$$;
drop trigger if exists quotes_quotes_totals_rules on quotes.quotes;
create trigger quotes_quotes_totals_rules
  before insert or update of content, subtotal, discount_pct, final_price, vat_rate, deposit_pct on quotes.quotes
  for each row execute function quotes.money_rules();

-- ---------------------------------------------------------------------
--  4) Signing. Both writers lock the quote, then the contract.
-- ---------------------------------------------------------------------
-- The quote now differs from its latest published version: signing would plan
-- the money from (and then freeze) lines the customer never agreed to. False
-- before the first version.
create or replace function quotes.unpublished_changes(p_quote uuid)
returns boolean language sql stable
set search_path = pg_catalog, quotes
as $$
  select exists (select 1 from quotes.quotes q
                 join quotes.quote_versions v on v.quote_id = q.id and v.version = quotes.latest_version(q.id)
                 where q.id = p_quote and v.doc is distinct from quotes.version_doc(q))
$$;

-- A published quote whose latest version both sides have not approved: its contract is neither signed nor refreshed.
create or replace function quotes.awaits_agreement(p_quote uuid)
returns boolean language sql stable
set search_path = pg_catalog, quotes
as $$
  select exists (select 1 from quotes.quote_versions v where v.quote_id = p_quote) and not quotes.is_agreed(p_quote)
$$;

-- Why a contract cannot be signed now, in Lev
-- Yam's words, or null: the quote is off or already paid (signing would bring
-- it, its event and its money back), it holds changes not published (an edit, a
-- change request accepted), or the contract's appendix (נספח א׳) is not the
-- version both sides agreed to — the money signing plans, and the appendix
-- the signed copy prints, are the agreed ones or nothing is signed. A quote
-- never published has no version: its contract must hold the quote as it stands.
-- The caller has checked that both sides agreed to a published one.
create or replace function quotes.sign_blocker(c quotes.contracts)
returns text language sql stable
set search_path = pg_catalog, quotes
as $$
  select case
    when exists (select 1 from quotes.quotes q where q.id = c.quote_id and (q.archived or q.status in ('declined', 'paid'))) then
      'הצעה שנדחתה, שולמה או הועברה לארכיון אינה נחתמת — שנו קודם את מצב ההצעה / لا يُوقَّع عرض مرفوض أو مدفوع أو مؤرشف — غيّروا حالة العرض أولًا'
    when quotes.unpublished_changes(c.quote_id) then
      'בהצעה יש שינויים שלא פורסמו — פרסמו ואשרו אותם, או בטלו אותם, לפני החתימה / في العرض تغييرات غير منشورة — انشروها ووافقوا عليها، أو ألغوها، قبل التوقيع'
    when c.content ->> 'v' = '2'
         and c.content -> 'appendix' is distinct from
             (select quotes.contract_appendix(quotes.contract_basis(q)) from quotes.quotes q where q.id = c.quote_id) then
      case when exists (select 1 from quotes.quote_versions v where v.quote_id = c.quote_id) then
        'נספח ההסכם אינו הגרסה שאושרה — רעננו את ההסכם מההצעה / ملحق الاتفاقية ليس النسخة المعتمدة — حدّثوا الاتفاقية من العرض'
      else
        'ההצעה השתנתה אחרי שההסכם נבנה — רעננו את ההסכם מההצעה / تغيّر العرض بعد إنشاء الاتفاقية — حدّثوا الاتفاقية من العرض'
      end
  end
$$;

-- For the contract screen: why the customer cannot sign this contract now, or
-- null — signed, or not yet agreed (the screen says those itself).
create or replace function quotes.contract_sign_blocker(p_contract uuid)
returns text language plpgsql stable security definer
set search_path = pg_catalog, quotes
as $$
declare
  c quotes.contracts;
begin
  perform core.require('quotes.view');
  select * into c from quotes.contracts where id = p_contract;
  if not found or c.status = 'signed'
     or quotes.awaits_agreement(c.quote_id) then
    return null;
  end if;
  return quotes.sign_blocker(c);
end
$$;

-- For the contract screen: refreshing this contract from its quote would change it. False when it is
-- signed, on the previous template, or waits for both sides to agree again: nothing is refreshed then.
create or replace function quotes.contract_stale(p_contract uuid)
returns boolean language plpgsql stable security definer
set search_path = pg_catalog, quotes
as $$
declare
  c quotes.contracts;
begin
  perform core.require('quotes.view');
  select * into c from quotes.contracts where id = p_contract;
  if not found or c.status = 'signed' or c.content ->> 'v' is distinct from '2'
     or quotes.awaits_agreement(c.quote_id) then
    return false;
  end if;
  return (select c.content is distinct from quotes.refreshed_content(c.content, quotes.contract_basis(q))
          from quotes.quotes q where q.id = c.quote_id);
end
$$;

-- What the contracts made from now on will lack, for the screens to say before Lev Yam approves
-- (it stops nothing — ADR 0096): the template's fees its clauses charge "as set in the key facts"
-- and that hold no amount, and Lev Yam's own signature, which signing on the link adds.
create or replace function quotes.contract_gaps()
returns jsonb language plpgsql stable security definer
set search_path = pg_catalog, quotes
as $$
begin
  perform core.require('quotes.view');
  return (select jsonb_build_object(
    'fees', coalesce((select jsonb_agg(f ->> 'label' order by o)
                      from jsonb_array_elements(coalesce(s.contract_template -> 'facts', '[]')) with ordinality e(f, o)
                      where f ->> 'key' in ('cleaningFee', 'lateFee') and btrim(coalesce(f ->> 'value', '')) = ''), '[]'::jsonb),
    'signature', not exists (select 1 from quotes.owner_secrets o where o.id and quotes.owner_signature_ok(o.owner_signature)))
    from quotes.settings s where s.id);
end
$$;

-- The contract signed: its record (with the hash of what was signed), then the
-- contract — whose own signer columns keep no address and no device: the record
-- holds those, read only with quotes.contracts and quotes.view. The caller holds the quote's lock and the contract's, and has
-- checked everything. Returns the contract as it now stands.
create or replace function quotes.sign_contract(c quotes.contracts, p_method text, p_name text,
                                                p_version integer default null, p_id text default null,
                                                p_ink jsonb default null, p_us text default null,
                                                p_addr inet default null, p_agent text default null,
                                                p_path text default null, p_by uuid default null)
returns quotes.contracts language plpgsql volatile
set search_path = pg_catalog, quotes
as $$
declare
  v_at timestamptz;
  k    quotes.contracts;
begin
  insert into quotes.contract_signatures (contract_id, quote_id, version, method, signer_name, id_number,
                                          strokes, owner_signature, ip, user_agent, document_path, by_user,
                                          content_hash)
  values (c.id, c.quote_id, p_version, p_method, p_name, p_id, p_ink, p_us, p_addr, p_agent, p_path, p_by,
          quotes.signed_hash(c))
  returning signed_at into v_at;
  update quotes.contracts
  set status = 'signed',
      signed_name = p_name,
      signed_method = p_method,
      signed_at = v_at,
      signed_date = (v_at at time zone 'Asia/Jerusalem')::date,
      document_path = p_path
  where id = c.id
  returning * into k;
  return k;
end
$$;

-- The contract the link shows: its terms (quotes.contract_terms) and their
-- hash, and — once signed — the signature: the name, the day and the time in
-- Israel, how it was signed, the strokes drawn on the link and Lev Yam's
-- signature added then (ADR 0084 decision 7: shown only once the customer
-- signed). Never the ID number, the address or the device. Null before both
-- sides agreed.
create or replace function quotes.link_contract(p_quote uuid)
returns jsonb language sql stable
set search_path = pg_catalog, quotes
as $$
  select t.terms || jsonb_build_object(
    'hash',    quotes.contract_hash(t.terms),
    'signed',  case when c.status = 'signed' then jsonb_build_object(
                 'name',    coalesce(nullif(btrim(c.signed_name), ''), s.signer_name, ''),
                 'd',       to_char(coalesce((c.signed_at at time zone 'Asia/Jerusalem')::date, c.signed_date), 'DD.MM.YYYY'),
                 't',       coalesce(to_char(c.signed_at at time zone 'Asia/Jerusalem', 'HH24:MI'), ''),
                 'method',  coalesce(s.method, 'paper'),
                 'strokes', s.strokes,
                 'us',      s.owner_signature) end)
  from quotes.contracts c
  cross join lateral (select quotes.contract_terms(c) as terms) t
  left join quotes.contract_signatures s on s.contract_id = c.id
  where c.quote_id = p_quote and c.content ->> 'v' = '2' and quotes.is_agreed(p_quote)
$$;

-- The customer signs the contract on their screen: the version and the hash of
-- the contract it shows, the name, the ID or company number and the drawn
-- signature; the function adds the caller's address and device. The link's
-- checks and limits first, then the quote's turn (66's link_write_gate and
-- link_turn, which lock the quote), then the contract's. A contract signed
-- already is answered as it stands — nothing is stored a second time. Answers
-- with the conversation, the agreement and the contract (signed); or an error:
-- those of the gate, and
--   stale   — the contract on the screen is not the one there now (changed,
--             rebuilt, or none: a new version took it)
--   invalid — a name, a number or a signature that cannot be stored
create or replace function quotes.link_sign(p_token text, p_ip text, p_version integer, p_hash text,
                                            p_name text, p_id text, p_strokes jsonb, p_addr text, p_agent text)
returns jsonb language plpgsql volatile security definer
set search_path = pg_catalog, quotes
as $$
declare
  qid     uuid := (select quote_id from quotes.share_links where token = p_token);
  err     jsonb;
  c       quotes.contracts;
  v_id    text;
  v_ink   jsonb;
  v_addr  inet;
  v_us    text;
begin
  err := quotes.link_write_gate(p_token, p_ip, p_version);
  if err is not null then
    return err;
  end if;
  err := quotes.link_turn(qid, p_token, p_version);
  if err is not null then
    if err ->> 'error' = 'closed'
       and exists (select 1 from quotes.contracts k where k.quote_id = qid and k.status = 'signed') then
      return quotes.link_more(qid, p_version, true);
    end if;
    return err;
  end if;
  if not quotes.is_agreed(qid) then
    return '{"error":"stale"}';
  end if;
  select * into c from quotes.contracts where quote_id = qid and content ->> 'v' = '2' for update;
  if not found or p_hash is distinct from quotes.contract_hash(quotes.contract_terms(c)) then
    return '{"error":"stale"}';
  end if;
  -- not what was agreed (Lev Yam sees why on the contract screen): waiting does not change it
  if quotes.sign_blocker(c) is not null then
    return jsonb_build_object('error', 'invalid', 'why',
      'בהצעה או בהסכם יש שינויים שלב ים עוד לא סיימו — כתבו לנו כאן ונעדכן / في العرض أو الاتفاقية تغييرات ما خلّصها ليف يام بعد — اكتبوا لنا هون ومنحدّثكم');
  end if;
  err := quotes.link_name_problem(p_name);
  if err is not null then
    return err;
  end if;
  v_id := quotes.id_number(p_id);
  if v_id is null then
    return jsonb_build_object('error', 'invalid', 'why',
      'מספר הזהות או מספר החברה אינו תקין — 5 עד 9 ספרות / رقم الهوية أو رقم الشركة غير صحيح — من 5 إلى 9 أرقام');
  end if;
  v_ink := quotes.sig_strokes(p_strokes);
  if v_ink is null then
    return jsonb_build_object('error', 'invalid', 'why',
      'החתימה ריקה או גדולה מדי — נקו וחתמו שוב / التوقيع فارغ أو كبير جدًا — امسحوا ووقّعوا مجددًا');
  end if;
  begin
    v_addr := nullif(btrim(p_addr), '')::inet;
  exception when others then
    v_addr := null;
  end;
  select o.owner_signature into v_us from quotes.owner_secrets o
  where o.id and quotes.owner_signature_ok(o.owner_signature);
  perform quotes.sign_contract(c, 'link', quotes.talk_trim(p_name),
    p_version => p_version, p_id => v_id, p_ink => v_ink, p_us => v_us, p_addr => v_addr,
    p_agent => nullif(left(regexp_replace(coalesce(p_agent, ''), '[[:cntrl:]]', '', 'g'), 300), ''));
  return quotes.link_more(qid, p_version, true);
end
$$;

-- The contract Lev Yam is about to record as signed: its quote and then itself
-- locked, and refused when it is signed already, changed since the screen read
-- it (p_seen), not what both sides approved, or held by quotes.sign_blocker.
-- The caller has checked the permissions.
create or replace function quotes.contract_to_sign(p_contract uuid, p_seen timestamptz)
returns quotes.contracts language plpgsql volatile
set search_path = pg_catalog, quotes
as $$
declare
  qid uuid;
  c   quotes.contracts;
begin
  select quote_id into qid from quotes.contracts where id = p_contract;
  -- the quote first, as every writer of both
  perform 1 from quotes.quotes where id = qid for update;
  select * into c from quotes.contracts where id = p_contract for update;
  if not found then
    raise exception 'ההסכם לא נמצא / لم يُعثر على الاتفاقية';
  end if;
  if c.status = 'signed' then
    raise exception 'ההסכם כבר נחתם / الاتفاقية موقّعة';
  end if;
  if c.updated_at is distinct from p_seen then
    raise exception 'ההסכם השתנה מאז שנפתח — טענו את הדף מחדש / تغيّرت الاتفاقية منذ فتحها — أعيدوا تحميل الصفحة';
  end if;
  if quotes.awaits_agreement(qid) then
    raise exception 'להצעה שפורסמה נחתם הסכם כששני הצדדים אישרו את הגרסה האחרונה / يُوقَّع اتفاق العرض المنشور عندما يوافق الطرفان على النسخة الأخيرة';
  end if;
  if quotes.sign_blocker(c) is not null then
    raise exception '%', quotes.sign_blocker(c);
  end if;
  return c;
end
$$;

-- Lev Yam records a contract signed on paper, with the signed file already
-- uploaded to quotes-docs under the quote's folder (50_storage.sql), the name
-- of who signed it, and the moment the screen last read the contract. Needs
-- quotes.contracts and quotes.view, as building one does. Returns the contract
-- as it now stands.
create or replace function quotes.mark_signed_paper(p_contract uuid, p_seen timestamptz, p_path text, p_name text)
returns quotes.contracts language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
declare
  c quotes.contracts;
begin
  perform core.require('quotes.contracts');
  perform core.require('quotes.view');
  c := quotes.contract_to_sign(p_contract, p_seen);
  if quotes.talk_text_problem(p_name, 80, true) is not null then
    raise exception 'כתבו בשורה אחת, עד 80 תווים, את שם החותם / اكتبوا بسطر واحد، حتى 80 حرفًا، اسم الموقّع';
  end if;
  if p_path is null or p_path !~ ('^' || c.quote_id::text || '/signed-[0-9]{13}\.(pdf|jpg|png)$')
     or not exists (select 1 from storage.objects o where o.bucket_id = 'quotes-docs' and o.name = p_path) then
    raise exception 'הקובץ החתום לא נמצא — העלו אותו שוב / لم يُعثر على الملف الموقّع — ارفعوه مجددًا';
  end if;
  return quotes.sign_contract(c, 'paper', quotes.talk_trim(p_name), p_path => p_path, p_by => auth.uid());
end
$$;

insert into core.permissions (key, module, action, label) values
  ('quotes.sign_alone', 'quotes', 'sign_alone', 'סגירת הסכם בחתימת לב ים, בלי חתימת הלקוח')
on conflict (key) do nothing;
insert into core.role_permissions (role_id, permission_id)
select r.id, p.id from core.roles r join core.permissions p on p.key = 'quotes.sign_alone'
where r.key = 'owner'
on conflict do nothing;

-- Lev Yam closes a contract the customer will not sign: with Lev Yam's own
-- signature, as the settings hold it now, and never as if the customer had
-- signed. The customer's approval of the version it is built from is what
-- stands behind it, so a quote never published and approved is refused. Needs
-- quotes.sign_alone, the owner role's alone, beside what building one needs.
create or replace function quotes.sign_without_customer(p_contract uuid, p_seen timestamptz)
returns quotes.contracts language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
declare
  c    quotes.contracts;
  v_us text;
begin
  perform core.require('quotes.contracts');
  perform core.require('quotes.view');
  perform core.require('quotes.sign_alone');
  c := quotes.contract_to_sign(p_contract, p_seen);
  if not quotes.is_agreed(c.quote_id) then
    raise exception 'בלי חתימת הלקוח סוגרים רק הסכם להצעה שפורסמה ושהלקוח אישר / بدون توقيع الزبون تُغلق فقط اتفاقية لعرض منشور وافق عليه الزبون';
  end if;
  select o.owner_signature into v_us from quotes.owner_secrets o
  where o.id and quotes.owner_signature_ok(o.owner_signature);
  if v_us is null then
    raise exception 'אין חתימה שמורה של לב ים — שמרו אותה בהגדרות / لا يوجد توقيع محفوظ لليف يام — احفظوه في الإعدادات';
  end if;
  return quotes.sign_contract(c, 'owner',
    left(coalesce(nullif(btrim(c.content ->> 'signer'), ''), 'לב ים'), 45) || ' (לב ים, ללא חתימת הלקוח)',
    p_version => quotes.latest_version(c.quote_id), p_us => v_us, p_by => auth.uid());
end
$$;

-- ---------------------------------------------------------------------
--  5) Row-Level Security and grants. The record holds an ID number: it is
--     read with quotes.contracts and quotes.view together (the contract's
--     builders, who also see the whole quote); nobody writes it directly.
-- ---------------------------------------------------------------------
alter table quotes.contract_signatures enable row level security;
drop policy if exists "quotes_signatures_select" on quotes.contract_signatures;
create policy "quotes_signatures_select" on quotes.contract_signatures for select to authenticated
  using ((select core.has_permission('quotes.contracts')) and (select core.has_permission('quotes.view')));
revoke all on quotes.contract_signatures from public, anon, authenticated;
grant select on quotes.contract_signatures to authenticated;

revoke all on function quotes.signature_immutable() from public, anon, authenticated;
revoke all on function quotes.contract_hash(jsonb) from public, anon, authenticated;
revoke all on function quotes.contract_terms(quotes.contracts) from public, anon, authenticated;
revoke all on function quotes.signed_hash(quotes.contracts) from public, anon, authenticated;
revoke all on function quotes.id_number(text) from public, anon, authenticated;
revoke all on function quotes.sig_strokes(jsonb) from public, anon, authenticated;
revoke all on function quotes.owner_signature_ok(text) from public, anon, authenticated;
revoke all on function quotes.money_rules() from public, anon, authenticated;
revoke all on function quotes.unpublished_changes(uuid) from public, anon, authenticated;
revoke all on function quotes.awaits_agreement(uuid) from public, anon, authenticated;
revoke all on function quotes.sign_blocker(quotes.contracts) from public, anon, authenticated;
revoke all on function quotes.contract_gaps() from public, anon, authenticated;
grant execute on function quotes.contract_gaps() to authenticated;
revoke all on function quotes.contract_stale(uuid) from public, anon, authenticated;
grant execute on function quotes.contract_stale(uuid) to authenticated;
revoke all on function quotes.contract_sign_blocker(uuid) from public, anon, authenticated;
grant execute on function quotes.contract_sign_blocker(uuid) to authenticated;
revoke all on function quotes.sign_contract(quotes.contracts, text, text, integer, text, jsonb, text, inet, text, text, uuid) from public, anon, authenticated;
revoke all on function quotes.link_contract(uuid) from public, anon, authenticated;

revoke all on function quotes.contract_to_sign(uuid, timestamptz) from public, anon, authenticated;
revoke all on function quotes.sign_without_customer(uuid, timestamptz) from public, anon, authenticated;
grant execute on function quotes.sign_without_customer(uuid, timestamptz) to authenticated;
revoke all on function quotes.mark_signed_paper(uuid, timestamptz, text, text) from public, anon, authenticated;
grant execute on function quotes.mark_signed_paper(uuid, timestamptz, text, text) to authenticated;

-- the Edge Function's call
revoke all on function quotes.link_sign(text, text, integer, text, text, text, jsonb, text, text) from public, anon, authenticated;
grant execute on function quotes.link_sign(text, text, integer, text, text, text, jsonb, text, text) to service_role;

-- =====================================================================
-- schema/69_quotes_amendments.sql
-- =====================================================================
-- =====================================================================
--  69_quotes_amendments.sql — what the owner approves on a quote: the final
--  participants and price of a signed one, and a deposit that is not collected
--  (docs/plans/quotes-final-price.md; ADR 0100).
--
--  Run AFTER 68 and BEFORE 71, 63, 72 and 73, whose functions read the table and
--  the column made here. Re-runnable.
--
--    * A REQUEST CHANGES NOTHING. Whoever edits quotes asks (quotes.manage); the
--      quote changes when a holder of quotes.approve_changes — the owner role —
--      approves. The owner's own request is approved as it is made. One waits at
--      a time.
--    * 'final': participants, and the quantity, price and discount of the lines
--      that are there. A vertical quote from its signing on, paid and closed
--      included; an old quote (read-only since ADR 0095) that was not declined
--      and did not expire.
--    * 'waive_deposit': the deposit becomes 0 and the balance is all of it, as
--      long as no payment was recorded.
--    * THE CONTRACT IS NOT TOUCHED. What was approved is kept here, before and
--      after, with how the customer agreed: the addendum beside it.
--    * THE MONEY FOLLOWS (71): the plan is laid out again; a paid quote with more
--      to collect waits for payment again, and one with money to give back is
--      not closed before the refund is recorded.
--    * An old quote marked paid by hand has no payments behind it. Its first
--      update keeps what it was paid for in paid_before, so only the difference
--      is ever collected, given back or posted.
-- =====================================================================

alter table quotes.quotes add column if not exists paid_before numeric(12,2);

create table if not exists quotes.amendments (
  id            uuid primary key default gen_random_uuid(),
  quote_id      uuid not null references quotes.quotes(id) on delete cascade,
  kind          text not null check (kind in ('final', 'waive_deposit')),
  state         text not null default 'pending' check (state in ('pending', 'approved', 'declined', 'withdrawn')),
  reason        text not null,
  -- how the customer agreed, in Lev Yam's words; '' where it is not asked
  customer_ok   text not null default '',
  after_signing boolean not null,
  -- what the quote said and what it is to say, for the eye: participants, lines, total, deposit
  before        jsonb not null,
  after         jsonb not null,
  -- the mark of what it was worked out from (quotes.amend_mark); of 'final', what is written
  content       jsonb,
  guests        text,
  mark          text not null,
  created_by    uuid default auth.uid() references auth.users(id),
  created_at    timestamptz not null default clock_timestamp(),
  decided_by    uuid references auth.users(id),
  decided_at    timestamptz,
  decision_note text not null default '',
  check ((state = 'pending') = (decided_at is null))
);
create unique index if not exists quotes_amendments_pending_uniq on quotes.amendments (quote_id) where state = 'pending';
create index if not exists quotes_amendments_quote_idx on quotes.amendments (quote_id);
alter table quotes.amendments enable row level security;
revoke all on quotes.amendments from public, anon, authenticated;

-- A decided request is a record: it does not change, whoever writes.
create or replace function quotes.amendment_stays()
returns trigger language plpgsql
set search_path = pg_catalog
as $$
begin
  raise exception 'בקשה שהוכרעה אינה משתנה / طلب حُسم لا يتغيّر';
end
$$;
drop trigger if exists quotes_amendments_stay on quotes.amendments;
create trigger quotes_amendments_stay before update on quotes.amendments
  for each row when (old.state <> 'pending') execute function quotes.amendment_stays();
-- ...and an approved one is not deleted either, with its quote or alone: that quote is archived.
create or replace function quotes.amendment_kept()
returns trigger language plpgsql
set search_path = pg_catalog
as $$
begin
  raise exception 'להצעה הזאת יש עדכון שאושר — העבירו אותה לארכיון במקום למחוק / لهذا العرض تحديث تمت الموافقة عليه — انقلوه إلى الأرشيف بدل حذفه';
end
$$;
drop trigger if exists quotes_amendments_kept on quotes.amendments;
create trigger quotes_amendments_kept before delete on quotes.amendments
  for each row when (old.state = 'approved') execute function quotes.amendment_kept();

insert into core.permissions (key, module, action, label) values
  ('quotes.approve_changes', 'quotes', 'approve_changes', 'אישור מחיר סופי וביטול מקדמה')
on conflict (key) do nothing;
insert into core.role_permissions (role_id, permission_id)
select r.id, p.id from core.roles r join core.permissions p on p.key = 'quotes.approve_changes'
where r.key = 'owner'
on conflict do nothing;

-- ---------------------------------------------------------------------
--  1) What may be asked
-- ---------------------------------------------------------------------
-- Why this quote cannot take such a request, in both languages; null when it can.
create or replace function quotes.amend_blocker(q quotes.quotes, p_kind text)
returns text language plpgsql stable
set search_path = pg_catalog, quotes, finance
as $$
declare
  booked boolean := exists (select 1 from finance.expected x where x.source_module = 'quotes' and x.paid_amount > 0
                            and x.source_ref in (q.id || ':deposit', q.id || ':balance'));
begin
  return case
    when q.archived or q.status in ('declined', 'expired') then
      'ההצעה אינה פעילה / العرض غير فعّال'
    when p_kind = 'final' and quotes.is_vertical(q.content) and not quotes.is_signed(q.id) then
      'לפני החתימה משנים את ההצעה עצמה / قبل التوقيع يُعدَّل العرض نفسه'
    -- written into a body with no lines, either would take the price an old quote was given away with it (62)
    when coalesce(jsonb_typeof(q.content -> 'items') <> 'array' or q.content -> 'items' = '[]', true) then
      'בהצעה הזאת אין שורות לעדכן / لا سطور للتحديث في هذا العرض'
    -- an old quote's plan, part paid from the finance screen: only finance can say what is left of it
    when p_kind = 'final' and not quotes.by_payments(q) and q.status <> 'paid' and booked then
      'נרשם כבר תשלום להצעה הזאת בכספים / سُجّلت دفعة لهذا العرض في المالية'
    when p_kind = 'waive_deposit' and quotes.planned_deposit(q) = 0 then
      'בהצעה הזאת אין מקדמה / لا عربون في هذا العرض'
    when p_kind = 'waive_deposit'
         and (q.status = 'paid' or quotes.received(q.id) <> 0 or booked) then
      'כבר נרשם תשלום — אין מקדמה לבטל / سُجّلت دفعة — لا عربون لإلغائه'
  end;
end
$$;

-- What a quote comes to; of an old one that kept no total (62), what its lines do.
create or replace function quotes.price_of(q quotes.quotes)
returns numeric language sql immutable
set search_path = pg_catalog, quotes
as $$
  select coalesce(q.final_price, (quotes.compute_totals(q.content) ->> 'total')::numeric, 0)
$$;

-- What a request was worked out from: approving is refused once it is not what the quote says any more.
-- An old quote's status is set by hand and decides what counts as received; a shared one's follows its
-- payments, and the plan follows them too. A waiver outlives an edit that moves neither price nor deposit.
create or replace function quotes.amend_mark(q quotes.quotes, p_kind text)
returns text language plpgsql stable
set search_path = pg_catalog, quotes
as $$
begin
  return md5(jsonb_build_array(
    quotes.is_signed(q.id), case when not quotes.by_payments(q) then q.status end, q.final_price, quotes.planned_deposit(q),
    case when p_kind = 'final' then q.content end, case when p_kind = 'final' then q.guests end)::text);
end
$$;

-- A quote's participants, lines and totals, as a request shows them.
create or replace function quotes.amend_view(content jsonb, p_guests text, p_total numeric, p_deposit numeric)
returns jsonb language sql immutable
set search_path = pg_catalog, quotes
as $$
  select jsonb_build_object(
    'guests',  coalesce(p_guests, ''),
    'total',   coalesce(p_total, 0),
    'deposit', coalesce(p_deposit, 0),
    'lines',   coalesce((
      select jsonb_agg(jsonb_build_object(
               'name',  coalesce(nullif(btrim(quotes.jstr(e -> 'name')), ''), quotes.jstr(e -> 'desc')),
               'qty',   quotes.num(e -> 'qty'),
               'price', quotes.num(e -> 'price'),
               'disc',  e -> 'disc') order by o)
      from jsonb_array_elements(content -> 'items') with ordinality x(e, o)), '[]'))
$$;

-- The body with new quantities, prices and discounts: p_lines has one entry per line, in their order,
-- and an entry names only what it changes ("disc": null takes a discount off).
create or replace function quotes.amend_lines(content jsonb, p_lines jsonb)
returns jsonb language plpgsql immutable
set search_path = pg_catalog, quotes
as $$
declare
  out_ jsonb;
begin
  if jsonb_typeof(p_lines) is distinct from 'array'
     or jsonb_array_length(p_lines) <> jsonb_array_length(content -> 'items')
     or exists (select 1 from jsonb_array_elements(p_lines) l
                where jsonb_typeof(l) <> 'object' or (l - 'qty' - 'price' - 'disc') <> '{}'::jsonb) then
    raise exception 'השורות אינן השורות של ההצעה — טענו אותה מחדש / السطور ليست سطور العرض — أعيدوا تحميله';
  end if;
  if exists (select 1 from jsonb_array_elements(p_lines) l, jsonb_each(l - 'disc') f
             where quotes.strict_amount(f.value, 2) not between 0 and 9999999) then
    raise exception 'כמות ומחיר אינם מתחת לאפס / الكمية والسعر ليسا أقل من صفر';
  end if;
  select jsonb_agg(case when l -> 'disc' = 'null'::jsonb then (e || l) - 'disc' else e || l end order by o)
    into out_
  from jsonb_array_elements(content -> 'items') with ordinality x(e, o)
  join jsonb_array_elements(p_lines) with ordinality y(l, p) on p = o;
  return jsonb_set(content, '{items}', out_);
end
$$;

-- ---------------------------------------------------------------------
--  2) An approved request, written into the quote. The caller holds its lock.
-- ---------------------------------------------------------------------
create or replace function quotes.apply_amendment(a quotes.amendments)
returns void language plpgsql volatile
set search_path = pg_catalog, quotes, finance
as $$
declare
  q       quotes.quotes;
  problem text;
  was     numeric;
begin
  select * into q from quotes.quotes where id = a.quote_id;
  problem := quotes.amend_blocker(q, a.kind);
  if problem is not null then
    raise exception '%', problem;
  end if;
  if a.mark <> quotes.amend_mark(q, a.kind) then
    raise exception 'ההצעה השתנתה מאז הבקשה — דחו אותה ובקשו מחדש / تغيّر العرض منذ الطلب — ارفضوه واطلبوا من جديد';
  end if;

  was := quotes.price_of(q);
  perform set_config('levyam.quote_amend', 'on', true);
  if a.kind = 'final' then
    -- what an old quote was paid for by hand counts as received from now on
    update quotes.quotes
    set content = a.content, guests = a.guests,
        paid_before = case when q.status = 'paid' and not quotes.by_payments(q)
                                and (a.after ->> 'total')::numeric <> was
                           then was else q.paid_before end
    where id = q.id returning * into q;
  else
    update quotes.quotes set content = jsonb_set(content, '{depositPct}', '0') where id = q.id returning * into q;
  end if;
  perform set_config('levyam.quote_amend', '', true);

  if quotes.takes_payments(q) then
    perform quotes.settle(q.id);
  -- an old quote still to be paid by hand: its plan follows where it has one. What finance cancelled stays so
  elsif q.status <> 'paid' and exists (select 1 from finance.expected x where x.source_module = 'quotes' and (x.status = 'open' or x.let_go)
                                       and x.source_ref in (q.id || ':deposit', q.id || ':balance')) then
    perform set_config('levyam.finance_posting', 'on', true);
    perform quotes.lay_out_plan(q.id);
    perform set_config('levyam.finance_posting', '', true);
  end if;
end
$$;

-- ---------------------------------------------------------------------
--  3) The doors
-- ---------------------------------------------------------------------
-- The requests of a quote, the newest first, and what may be asked now.
create or replace function quotes.quote_amendments(p_quote uuid)
returns jsonb language plpgsql stable security definer
set search_path = pg_catalog, quotes, core
as $$
begin
  perform core.require('quotes.view');
  return (
    select jsonb_build_object(
      'final', quotes.amend_blocker(q, 'final'),
      'waive', quotes.amend_blocker(q, 'waive_deposit'),
      'list',  coalesce((
        select jsonb_agg(jsonb_build_object(
                 'id', a.id, 'kind', a.kind, 'state', a.state, 'reason', a.reason, 'customerOk', a.customer_ok,
                 'afterSigning', a.after_signing, 'before', a.before, 'after', a.after,
                 'mine', a.created_by is not distinct from auth.uid(),
                 'by', case when core.has_permission('quotes.approve_changes') then (select u.email from auth.users u where u.id = a.created_by) end,
                 'at', a.created_at, 'decidedAt', a.decided_at, 'note', a.decision_note) order by a.created_at desc)
        from quotes.amendments a where a.quote_id = q.id), '[]'))
    from quotes.quotes q where q.id = p_quote);
end
$$;

-- p_seen: the quote's updated_at as the screen read it. p_guests and p_lines are 'final''s alone.
create or replace function quotes.request_amendment(p_quote uuid, p_kind text, p_seen timestamptz, p_reason text,
                                                    p_customer_ok text default '', p_guests text default null, p_lines jsonb default null)
returns jsonb language plpgsql volatile security definer
set search_path = pg_catalog, quotes, core
as $$
declare
  q       quotes.quotes;
  a       quotes.amendments;
  reason_ text := quotes.talk_trim(coalesce(p_reason, ''));
  ok_     text := quotes.talk_trim(coalesce(p_customer_ok, ''));
  guests_ text;
  body    jsonb;
  t       jsonb;
  problem text;
begin
  perform core.require('quotes.manage');
  perform core.require('quotes.view');
  if p_kind is null or p_kind not in ('final', 'waive_deposit') then
    raise exception 'amendment kind';
  end if;
  select * into q from quotes.quotes where id = p_quote for update;
  if not found then
    raise exception 'ההצעה לא נמצאה / لم يُعثر على العرض';
  end if;
  problem := quotes.amend_blocker(q, p_kind);
  if problem is not null then
    raise exception '%', problem;
  end if;
  if p_seen is distinct from q.updated_at then
    raise exception 'ההצעה השתנתה בינתיים — בדקו אותה ושלחו שוב / تغيّر العرض في الأثناء — راجعوه وأرسلوا من جديد';
  end if;
  if exists (select 1 from quotes.amendments x where x.quote_id = q.id and x.state = 'pending') then
    raise exception 'כבר יש בקשה שמחכה לאישור בהצעה הזאת / يوجد طلب ينتظر الموافقة في هذا العرض';
  end if;
  if quotes.talk_text_problem(reason_, 200, true) is not null then
    raise exception 'כתבו את הסיבה בשורה אחת, עד 200 תווים / اكتبوا السبب بسطر واحد، حتى 200 حرف';
  end if;

  -- agreed to already, signed or by hand: the customer is asked about a change of it
  if (quotes.is_signed(q.id) or (p_kind = 'final' and q.status in ('approved', 'paid')) or ok_ <> '') and quotes.talk_text_problem(ok_, 140, true) is not null then
    raise exception 'כתבו בשורה אחת, עד 140 תווים, איך הלקוח הסכים / اكتبوا بسطر واحد، حتى 140 حرفًا، كيف وافق الزبون';
  end if;

  if p_kind = 'final' then
    guests_ := coalesce(btrim(p_guests), q.guests);
    if guests_ is distinct from q.guests and guests_ !~ '^[1-9][0-9]{0,3}$' then
      raise exception 'מספר המשתתפים הוא מספר שלם / عدد المشاركين رقم صحيح';
    end if;
    body := quotes.amend_lines(q.content, p_lines);
    if quotes.is_vertical(body) then
      perform quotes.assert_vertical_body(body);
    end if;
    if (body, guests_) is not distinct from (q.content, q.guests) then
      raise exception 'לא השתנה דבר / لم يتغيّر شيء';
    end if;
    t := quotes.compute_totals(body);
    if (t ->> 'total')::numeric < 0 then
      raise exception 'סה״כ ההצעה אינו יכול להיות מתחת לאפס / لا يمكن أن يكون مجموع العرض أقل من صفر';
    end if;
    if greatest((t ->> 'total')::numeric, (t ->> 'subtotal')::numeric) > 99999999 then
      raise exception 'הסכום גבוה מדי — בדקו את הכמויות והמחירים / المبلغ مرتفع جدًا — راجعوا الكميات والأسعار';
    end if;
  else
    body := jsonb_set(q.content, '{depositPct}', '0');
    t := quotes.compute_totals(body);
  end if;
  -- lines that do not change leave the price the quote has, even where an old one's is not their sum (62)
  if body is not distinct from q.content then
    t := jsonb_build_object('total', quotes.price_of(q), 'deposit', quotes.planned_deposit(q));
  end if;

  insert into quotes.amendments (quote_id, kind, reason, customer_ok, after_signing, before, after, content, guests, mark)
  values (q.id, p_kind, reason_, ok_, quotes.is_signed(q.id),
          quotes.amend_view(q.content, q.guests, quotes.price_of(q), quotes.planned_deposit(q)),
          quotes.amend_view(body, coalesce(guests_, q.guests), (t ->> 'total')::numeric, (t ->> 'deposit')::numeric),
          case p_kind when 'final' then body end, guests_, quotes.amend_mark(q, p_kind))
  returning * into a;
  if core.has_permission('quotes.approve_changes') then
    return quotes.decide_amendment(a.id, true, '');
  end if;
  return quotes.quote_amendments(q.id);
end
$$;

create or replace function quotes.decide_amendment(p_id uuid, p_approve boolean, p_note text default '')
returns jsonb language plpgsql volatile security definer
set search_path = pg_catalog, quotes, core
as $$
declare
  a     quotes.amendments;
  note_ text := quotes.talk_trim(coalesce(p_note, ''));
begin
  perform core.require('quotes.approve_changes');
  perform core.require('quotes.view');
  if p_approve is null then
    raise exception 'approve';
  end if;
  if note_ <> '' and quotes.talk_text_problem(note_, 200, true) is not null then
    raise exception 'ההערה היא שורה אחת, עד 200 תווים / الملاحظة سطر واحد، حتى 200 حرف';
  end if;
  -- the quote first, as every writer of it
  perform 1 from quotes.quotes q where q.id = (select x.quote_id from quotes.amendments x where x.id = p_id) for update;
  select * into a from quotes.amendments where id = p_id for update;
  if not found or a.state <> 'pending' then
    raise exception 'הבקשה כבר הוכרעה או בוטלה / الطلب حُسم أو أُلغي';
  end if;
  if p_approve then
    perform quotes.apply_amendment(a);
  end if;
  update quotes.amendments
  set state = case when p_approve then 'approved' else 'declined' end,
      decided_by = auth.uid(), decided_at = clock_timestamp(), decision_note = note_
  where id = a.id;
  return quotes.quote_amendments(a.quote_id);
end
$$;

create or replace function quotes.withdraw_amendment(p_id uuid)
returns jsonb language plpgsql volatile security definer
set search_path = pg_catalog, quotes, core
as $$
declare
  v_quote uuid;
begin
  perform core.require('quotes.manage');
  perform core.require('quotes.view');
  perform 1 from quotes.quotes q where q.id = (select x.quote_id from quotes.amendments x where x.id = p_id) for update;
  update quotes.amendments set state = 'withdrawn', decided_by = auth.uid(), decided_at = clock_timestamp()
  where id = p_id and state = 'pending'
    -- whoever asked takes it back; for anybody else's, the owner declines
    and (created_by = auth.uid() or core.has_permission('quotes.approve_changes'))
  returning quote_id into v_quote;
  if v_quote is null then
    raise exception 'הבקשה כבר הוכרעה או בוטלה / الطلب حُسم أو أُلغي';
  end if;
  return quotes.quote_amendments(v_quote);
end
$$;

revoke all on function quotes.amendment_stays() from public, anon, authenticated;
revoke all on function quotes.amendment_kept() from public, anon, authenticated;
revoke all on function quotes.price_of(quotes.quotes) from public, anon, authenticated;
revoke all on function quotes.amend_mark(quotes.quotes, text) from public, anon, authenticated;
revoke all on function quotes.amend_blocker(quotes.quotes, text) from public, anon, authenticated;
revoke all on function quotes.amend_view(jsonb, text, numeric, numeric) from public, anon, authenticated;
revoke all on function quotes.amend_lines(jsonb, jsonb) from public, anon, authenticated;
revoke all on function quotes.apply_amendment(quotes.amendments) from public, anon, authenticated;
revoke all on function quotes.quote_amendments(uuid) from public, anon, authenticated;
revoke all on function quotes.request_amendment(uuid, text, timestamptz, text, text, text, jsonb) from public, anon, authenticated;
revoke all on function quotes.decide_amendment(uuid, boolean, text) from public, anon, authenticated;
revoke all on function quotes.withdraw_amendment(uuid) from public, anon, authenticated;
grant execute on function quotes.quote_amendments(uuid) to authenticated;
grant execute on function quotes.request_amendment(uuid, text, timestamptz, text, text, text, jsonb) to authenticated;
grant execute on function quotes.decide_amendment(uuid, boolean, text) to authenticated;
grant execute on function quotes.withdraw_amendment(uuid) to authenticated;

-- =====================================================================
-- schema/70_function_execute_hardening.sql
-- =====================================================================
-- =====================================================================
--  Lev Yam platform — no function executable by PUBLIC (mandate step 1,
--  ADR 0080 §3; the run sheet: docs/plans/hygiene-2026-12.md, part A).
--  Run AFTER every file that creates the functions below (61 and lower).
--  Idempotent; safe to re-run. One management-API call per tier.
--
--  Postgres grants EXECUTE to PUBLIC on every new function. The files
--  revoked it from most, but 18 kept it: 15 trigger functions (calling one
--  directly fails — "trigger functions can only be called as triggers" — and
--  PostgREST never exposes a function that returns `trigger`) and 3 pure
--  helpers that read nothing but their arguments. No private data was ever
--  reachable; this closes the class so a fresh install is not wide open.
--
--  The 3 helpers keep exactly the callers they need:
--    events.next_occurrence    anon + authenticated — inside the
--                              security_invoker views events.feed /
--                              events.passed (the public /happening/ pages and
--                              their deploy-time render) and events.next_date
--    events.publishable        authenticated — CHECK constraints on
--    events.valid_image_paths  events.events run with the writer's privileges
--
--  Trigger functions need no grant: a trigger runs its function whatever the
--  writer holds (as finance.audit_expected_override, finance.touch_category_actor
--  and pos.autorepost already do).
--
--  Later files are born revoked (revoke-before-grant, 30_quotes.sql:333); the
--  RLS matrix asserts no PUBLIC-executable function in the project schemas,
--  and audit-grants.mjs fails on one.
-- =====================================================================

-- ── the 15 trigger functions ──────────────────────────────────────────
revoke all on function finance.set_updated_at() from public, anon, authenticated;
revoke all on function finance.entries_guard() from public, anon, authenticated;
revoke all on function finance.expected_guard() from public, anon, authenticated;
revoke all on function quotes.touch() from public, anon, authenticated;
revoke all on function quotes.stamp_quote_dates() from public, anon, authenticated;
revoke all on function quotes.contract_before_write() from public, anon, authenticated;
revoke all on function quotes.confirm_event_on_sign() from public, anon, authenticated;
revoke all on function quotes.project_event() from public, anon, authenticated;
revoke all on function quotes.plan_money_on_sign() from public, anon, authenticated;
revoke all on function quotes.settle_on_paid() from public, anon, authenticated;
revoke all on function events.touch() from public, anon, authenticated;
revoke all on function events.task_done_stamp() from public, anon, authenticated;
revoke all on function events.guard_source() from public, anon, authenticated;
revoke all on function pos.set_actor_from_jwt() from public, anon, authenticated;
revoke all on function pos.touch_menu_actor() from public, anon, authenticated;

-- ── the 3 helpers: revoke, then grant back to the callers that need them ──
revoke all on function events.next_occurrence(date, smallint[], date) from public, anon, authenticated;
grant execute on function events.next_occurrence(date, smallint[], date) to anon, authenticated;

revoke all on function events.publishable(text, text, text, text, text, text, text) from public, anon, authenticated;
grant execute on function events.publishable(text, text, text, text, text, text, text) to authenticated;

revoke all on function events.valid_image_paths(uuid, text[]) from public, anon, authenticated;
grant execute on function events.valid_image_paths(uuid, text[]) to authenticated;

-- =====================================================================
-- schema/71_quotes_money.sql
-- =====================================================================
-- =====================================================================
--  71_quotes_money.sql — the money of a shared quote: two recorded payments,
--  the expenses of the event, and the profit (stage 7 of
--  docs/plans/quotes-shared-document.md; ADR 0091).
--
--  Run AFTER 68 (and 54–57 of finance). Re-runnable. It redefines link_more
--  (67): re-applying 67 alone brings back its form, so 71 follows it again.
--
--  It speaks of quotes on the vertical layout. An old flat quote keeps its
--  manual 'paid' step and 40's settle_on_paid.
--
--    * PAYMENTS. A signed quote is paid by its deposit, then its balance. Each
--      is recorded once, with what was received; the balance only in full. A
--      deposit other than the planned one moves the difference to the balance.
--    * THE PLAN FOLLOWS THE PAYMENTS. Signing planned both in finance.expected
--      (40); quotes.lay_out_plan writes those rows from the quote's total and
--      its live payments, so the plan, the books and the quote agree.
--      A payment recorded from the finance screen would leave the quote unpaid:
--      a trigger refuses any paid amount that is not the quote's own payments'.
--    * 'PAID' IS A FACT, NOT A CHOICE: the status is 'paid' exactly when the
--      recorded payments cover the total.
--    * CLOSED BY HAND. A paid quote stays in the work until Lev Yam closes it
--      (closed_at, ADR 0099); a closed one's status and money do not change.
--    * AFTER AN APPROVED UPDATE (69, ADR 0100) the total can part from what was received: once the
--      balance is recorded, what is missing is an 'extra' charge and what is over is a 'refund',
--      stored and posted below zero. The one recorded last is taken back first.
--    * EXPENSES. Their amounts live in finance.entries alone. An expense is
--      posted there once, or an expense typed there is attached.
--    * A VOID IS A REVERSAL in the period of what it reverses, never an edit;
--      it takes back what the books hold, an owner's correction (56) included.
--
--  No client role reads or writes the two tables: everything goes through the
--  functions below, which check the permissions themselves.
-- =====================================================================

-- ---------------------------------------------------------------------
--  1) The three expense categories the quotes module writes
-- ---------------------------------------------------------------------
insert into finance.categories (kind, key, label_he, label_ar, owned_by_module, active, sort) values
  ('expense', 'event_venue',   'אירועים — מקום', 'مناسبات — المكان',  'quotes', true, 220),
  ('expense', 'event_food',    'אירועים — אוכל', 'مناسبات — الطعام',  'quotes', true, 230),
  ('expense', 'event_content', 'אירועים — תוכן', 'مناسبات — المحتوى', 'quotes', true, 240)
on conflict (kind, key) do nothing;

-- ---------------------------------------------------------------------
--  2) Tables
-- ---------------------------------------------------------------------
create table if not exists quotes.payments (
  id           uuid primary key default gen_random_uuid(),
  quote_id     uuid not null references quotes.quotes(id),
  kind         text not null check (kind in ('deposit', 'balance')),
  amount       numeric(12,2) not null check (amount > 0),
  received_on  date not null,
  method       text not null,
  reference    text not null default '',
  entry_id     uuid not null unique references finance.entries(id),
  created_by   uuid default auth.uid() references auth.users(id),
  created_at   timestamptz not null default now(),
  voided_at    timestamptz,
  voided_by    uuid references auth.users(id)
);
-- the time of the recording itself, so two in one transaction, or one that waited for the lock, keep their order
alter table quotes.payments alter column created_at set default clock_timestamp();
alter table quotes.payments drop constraint if exists payments_kind_check;
alter table quotes.payments add constraint payments_kind_check check (kind in ('deposit', 'balance', 'extra', 'refund'));
alter table quotes.payments drop constraint if exists payments_amount_check;
alter table quotes.payments add constraint payments_amount_check check (amount <> 0 and (amount < 0) = (kind = 'refund'));
-- a second deposit, or a second balance, is refused whoever writes; every update may leave its own extra or refund
drop index if exists quotes.quotes_payments_live_uniq;
create unique index if not exists quotes_payments_once_uniq
  on quotes.payments (quote_id, kind) where voided_at is null and kind in ('deposit', 'balance');
create index if not exists quotes_payments_quote_idx on quotes.payments (quote_id);

create table if not exists quotes.expenses (
  id           uuid primary key default gen_random_uuid(),
  quote_id     uuid not null references quotes.quotes(id),
  vertical     text not null check (vertical in ('venue', 'food', 'content')),
  -- posted here: what it was for and from whom. Null = attached: the entry says
  what         text,
  supplier     text not null default '',
  entry_id     uuid not null references finance.entries(id),
  -- attaching gave the entry its event, so detaching takes it back
  gave_event   boolean not null default false,
  created_by   uuid default auth.uid() references auth.users(id),
  created_at   timestamptz not null default now(),
  voided_at    timestamptz,
  voided_by    uuid references auth.users(id)
);
-- one entry is one expense of one quote
create unique index if not exists quotes_expenses_entry_live_uniq
  on quotes.expenses (entry_id) where voided_at is null;
-- the entry's own lookups: deleting one in finance asks who holds or held it
create index if not exists quotes_expenses_entry_idx on quotes.expenses (entry_id);
create index if not exists quotes_expenses_quote_idx on quotes.expenses (quote_id);

alter table quotes.payments enable row level security;
alter table quotes.expenses enable row level security;
revoke all on quotes.payments from public, anon, authenticated;
revoke all on quotes.expenses from public, anon, authenticated;

-- When Lev Yam closed the quote: everything was done. Only set_closed (below) writes it.
do $$
begin
  if not exists (select 1 from information_schema.columns
                 where table_schema = 'quotes' and table_name = 'quotes' and column_name = 'closed_at') then
    alter table quotes.quotes add column closed_at timestamptz,
                              add column closed_by uuid references auth.users(id);
    -- once, with the column: a quote of the old form, paid and past, was finished long ago. Only the
    -- mark: the triggers rest, so that no calendar event moves (63 counts before it moves any)
    alter table quotes.quotes disable trigger user;
    update quotes.quotes set closed_at = now()
    where status = 'paid' and content ->> 'layout' is distinct from 'verticals'
      and (event_date is null or event_date <= current_date);
    alter table quotes.quotes enable trigger user;
  end if;
end $$;

-- ---------------------------------------------------------------------
--  3) What the rest reads
-- ---------------------------------------------------------------------
create or replace function quotes.is_vertical(content jsonb)
returns boolean language sql immutable
set search_path = pg_catalog
as $$
  select content ->> 'layout' is not distinct from 'verticals'
$$;

-- Built before the vertical editor: read, never shared, published or changed. Some old quotes carry
-- only their totals, with no lines; an empty draft is a new quote.
create or replace function quotes.is_old_form(content jsonb, status text)
returns boolean language sql immutable
set search_path = pg_catalog, quotes
as $$
  select not quotes.is_vertical(content)
     and (status <> 'draft' or coalesce(jsonb_typeof(content -> 'items') = 'array' and content -> 'items' <> '[]', false))
$$;

create or replace function quotes.is_signed(p_quote uuid)
returns boolean language sql stable
set search_path = pg_catalog, quotes
as $$
  select exists (select 1 from quotes.contracts c where c.quote_id = p_quote and c.status = 'signed')
$$;

-- Its status 'paid' follows the recorded payments: a vertical quote, or an old one since an update
-- was approved on it (69). Any other old quote is marked paid by hand.
create or replace function quotes.by_payments(q quotes.quotes)
returns boolean language sql immutable
set search_path = pg_catalog, quotes
as $$
  select quotes.is_vertical(q.content) or q.paid_before is not null
$$;

-- Payments are recorded on it: such a quote once it is signed, or an old one that was updated.
create or replace function quotes.takes_payments(q quotes.quotes)
returns boolean language sql stable
set search_path = pg_catalog, quotes
as $$
  select q.paid_before is not null or (quotes.is_vertical(q.content) and quotes.is_signed(q.id))
$$;

-- The last approved update of a signed quote's price (69); null when there was none.
create or replace function quotes.updated_on(p_quote uuid)
returns timestamptz language sql stable
set search_path = pg_catalog, quotes
as $$
  select max(a.decided_at) from quotes.amendments a
  where a.quote_id = p_quote and a.state = 'approved' and a.kind = 'final' and a.after_signing
$$;

-- What was received: of one kind, or in all — with what an old quote had been marked paid for by
-- hand before its first update.
create or replace function quotes.received(p_quote uuid, p_kind text default null)
returns numeric language sql stable
set search_path = pg_catalog, quotes
as $$
  select coalesce(sum(p.amount), 0)
         + case when p_kind is null then coalesce((select q.paid_before from quotes.quotes q where q.id = p_quote), 0) else 0 end
  from quotes.payments p
  where p.quote_id = p_quote and p.voided_at is null and (p_kind is null or p.kind = p_kind)
$$;

-- The quote's row in the events spine; null before it has one.
create or replace function quotes.event_of(p_quote uuid)
returns uuid language sql stable
set search_path = pg_catalog, events
as $$
  select e.id from events.events e where e.source_module = 'quotes' and e.source_id = p_quote
$$;

-- The day the deposit is due, as signing planned it.
create or replace function quotes.deposit_due(p_quote uuid)
returns date language sql stable
set search_path = pg_catalog, finance
as $$
  select x.due_date from finance.expected x where x.source_module = 'quotes' and x.source_ref = p_quote || ':deposit'
$$;

-- A quote's event was made after money was written for the quote (it had no date): the event takes
-- the plan, what was posted for it, and the expenses attached from finance — those are let go of
-- again when they are taken back (void_expense).
create or replace function quotes.take_money(p_quote uuid, p_event uuid)
returns void language plpgsql
set search_path = pg_catalog, quotes, finance
as $$
declare
  flag text := coalesce(current_setting('levyam.finance_posting', true), '');
  plan uuid[] := array(select x.id from finance.expected x
                       where x.source_module = 'quotes' and x.source_ref in (p_quote || ':deposit', p_quote || ':balance', p_quote || ':extra'));
begin
  perform set_config('levyam.finance_posting', 'on', true);
  -- a balance is due on the event's day, which the plan of a quote with no date could not say
  update finance.expected x
  set event_id = p_event,
      due_date = coalesce(x.due_date, case when x.source_ref = p_quote || ':balance' then (select e.event_date from events.events e where e.id = p_event) end)
  where x.id = any (plan) and x.event_id is null;
  update finance.entries n set event_id = p_event
  where n.source_module = 'quotes' and n.event_id is null
    and (n.source_ref like p_quote || ':expense:%'
         or n.source_ref like p_quote || ':refund:%'
         or exists (select 1 from unnest(plan) e where n.source_ref like 'expected:' || e || '%'));
  with held as (
    update finance.entries n set event_id = p_event
    from quotes.expenses x
    where x.quote_id = p_quote and x.what is null and x.voided_at is null and n.id = x.entry_id and n.event_id is null
    returning n.id)
  update quotes.expenses x set gave_event = true
  from held where x.entry_id = held.id and x.voided_at is null;
  perform set_config('levyam.finance_posting', flag, true);
end
$$;

-- The deposit as signing plans it (63, plan_money_for_quote).
create or replace function quotes.planned_deposit(q quotes.quotes)
returns numeric language sql stable
set search_path = pg_catalog
as $$
  select round(coalesce(q.final_price, 0) * coalesce(q.deposit_pct, 0) / 100, 2)
$$;

-- What the books hold for an entry: itself and the owner's corrections of it
-- (56: 'override:entry:<id>:c<n>').
create or replace function quotes.book_amount(p_entry uuid)
returns numeric language sql stable
set search_path = pg_catalog, finance
as $$
  select e.amount + coalesce((
    select sum(o.amount) from finance.entries o
    where o.source_module = 'override' and o.source_ref like 'override:entry:' || e.id || ':c%'), 0)
  from finance.entries e where e.id = p_entry
$$;

-- The money of a quote is read with quotes.view and finance.view; it is
-- written with quotes.manage and finance.manage on top.
create or replace function quotes.require_money(p_write boolean)
returns void language plpgsql stable
set search_path = pg_catalog, core
as $$
begin
  perform core.require('quotes.view');
  perform core.require('finance.view');
  if p_write then
    perform core.require('quotes.manage');
    perform core.require('finance.manage');
  end if;
end
$$;

-- An amount, a day and a method as typed. An amount finer than an agora is
-- refused, never rounded.
create or replace function quotes.check_money(p_amount numeric, p_day date, p_method text)
returns void language plpgsql stable
set search_path = pg_catalog, quotes
as $$
begin
  if p_amount is null or p_amount <= 0 or p_amount > 9999999 or p_amount <> round(p_amount, 2) then
    raise exception 'הסכום הוא מספר גדול מאפס, עד שתי ספרות אחרי הנקודה / المبلغ رقم أكبر من صفر، حتى منزلتين بعد الفاصلة';
  end if;
  if p_day is null or p_day > quotes.local_today() or p_day < quotes.local_today() - 730 then
    raise exception 'התאריך הוא היום או לפניו, עד שנתיים אחורה / التاريخ هو اليوم أو قبله، حتى سنتين إلى الوراء';
  end if;
  if p_method is null or p_method not in ('cash', 'private', 'grow', 'bank') then
    raise exception 'בחרו אמצעי תשלום / اختاروا وسيلة دفع';
  end if;
end
$$;

-- ---------------------------------------------------------------------
--  4) The plan in finance.expected, from the total and the live payments.
--     The caller holds the quote's lock and the posting switch (21).
-- ---------------------------------------------------------------------
create or replace function quotes.lay_out_plan(p_quote uuid)
returns void language plpgsql volatile
set search_path = pg_catalog, quotes, finance
as $$
declare
  q     quotes.quotes;
  dep   quotes.payments;
  bal   quotes.payments;
  due   numeric;
  got   numeric;
  owed  numeric;
  extra numeric;
  last  uuid;
  -- a payment taken back on a quote that was declined: nothing more is expected of it, unless it is
  -- approved again (63)
  held  boolean;
  r     record;
begin
  select * into q from quotes.quotes where id = p_quote;
  held := quotes.holds_date(q);
  select * into dep from quotes.payments where quote_id = q.id and kind = 'deposit' and voided_at is null;
  select * into bal from quotes.payments where quote_id = q.id and kind = 'balance' and voided_at is null;
  due := coalesce(dep.amount, quotes.planned_deposit(q));
  got := quotes.received(q.id);
  owed := q.final_price - got;
  extra := quotes.received(q.id, 'extra');
  select p.entry_id into last from quotes.payments p
  where p.quote_id = q.id and p.kind = 'extra' and p.voided_at is null order by p.created_at desc limit 1;

  for r in
    select k.kind, k.amount, k.day, k.paid, k.entry
    -- signing planned the deposit, with its day; only a balance can be missing here
    -- (a deposit of the whole amount, received short)
    -- until the balance is recorded it is whatever is left; from then on that is an extra charge, one row for
    -- all of them. An old quote paid by hand (paid_before) has the extra alone.
    from (values ('deposit', case when q.paid_before is null then due end, null::date, dep.amount, dep.entry_id),
                 ('balance', case when q.paid_before is not null then null
                                  when bal.id is not null then bal.amount
                                  else owed - case when dep.id is null then due else 0 end end, q.event_date, bal.amount, bal.entry_id),
                 ('extra', case when bal.id is not null or q.paid_before is not null then extra + greatest(owed, 0) end,
                  quotes.local_today(), nullif(extra, 0), last)) as k(kind, amount, day, paid, entry)
  loop
    if r.amount > 0 then
      perform set_config('levyam.quote_lets_go', case when held then '' else 'on' end, true);
      insert into finance.expected as x
        (direction, category, amount, paid_amount, status, fulfilled_by, due_date, reason, event_id, source_module, source_ref)
      values ('in', 'events', r.amount, coalesce(r.paid, 0), case when r.paid >= r.amount then 'fulfilled' when held then 'open' else 'cancelled' end, r.entry,
              r.day, r.kind, quotes.event_of(q.id), 'quotes', q.id || ':' || r.kind)
      on conflict (source_module, source_ref) where source_module is not null do update
      set amount = excluded.amount, paid_amount = excluded.paid_amount, status = excluded.status, fulfilled_by = excluded.fulfilled_by,
          -- an extra that was settled and is owed again is due from now
          due_date = case when r.kind = 'extra' and x.status <> 'open' and excluded.status = 'open' then excluded.due_date else x.due_date end
      -- of a declined quote, a row finance cancelled itself stays its own
      -- and so is one of an old quote, whose plan is finance's to keep
      where x.status <> 'cancelled' or x.let_go or (held and quotes.by_payments(q));
      perform set_config('levyam.quote_lets_go', '', true);
    else
      -- nothing left to expect: the deposit took it all. A row let go of is settled too, or it would come back
      update finance.expected set status = 'cancelled'
      where source_module = 'quotes' and source_ref = q.id || ':' || r.kind and (status = 'open' or let_go);
      -- ...and one whose payment was taken back while there was money to give back is not fulfilled any more.
      -- (What an old quote's own plan was paid stays as finance has it.)
      if r.paid is null and quotes.by_payments(q) and (q.paid_before is null or r.kind = 'extra') then
        update finance.expected set status = 'cancelled', paid_amount = 0, fulfilled_by = null
        where source_module = 'quotes' and source_ref = q.id || ':' || r.kind and status = 'fulfilled';
      end if;
    end if;
  end loop;
end
$$;

-- After a payment, a refund, one taken back, or an update: the plan, and a status that says whether all of
-- the price came in. A closed quote opens when there is money to collect or to give back. The caller holds
-- the quote's lock; one that is no longer agreed keeps its status.
create or replace function quotes.settle(p_quote uuid, p_day date default null)
returns void language plpgsql volatile
set search_path = pg_catalog, quotes
as $$
declare
  q   quotes.quotes;
  got numeric := quotes.received(p_quote);
begin
  perform set_config('levyam.finance_posting', 'on', true);
  perform quotes.lay_out_plan(p_quote);
  perform set_config('levyam.finance_posting', '', true);
  select * into q from quotes.quotes where id = p_quote;
  if q.status not in ('approved', 'paid') then
    return;
  end if;
  if got < q.final_price then
    update quotes.quotes set status = 'approved', paid_date = null, closed_at = null, closed_by = null where id = q.id and status = 'paid';
  elsif q.status = 'approved' then
    update quotes.quotes set status = 'paid', paid_date = coalesce(p_day, quotes.local_today()) where id = q.id;
  elsif got > q.final_price and q.closed_at is not null then
    update quotes.quotes set closed_at = null, closed_by = null where id = q.id;
  end if;
end
$$;

-- The plan of a shared quote says paid only what its payments say.
create or replace function quotes.expected_paid_guard()
returns trigger language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
declare
  moved boolean := (new.source_module, new.source_ref) is distinct from (old.source_module, old.source_ref);
begin
  if not moved and new.paid_amount is not distinct from old.paid_amount then
    return new;
  end if;
  -- both names: a row renamed away and back would dodge the rule
  if exists (
    select 1
    from (values (old.source_module, old.source_ref), (new.source_module, new.source_ref)) e(module, ref)
    join quotes.quotes q on e.module = 'quotes' and e.ref in (q.id || ':deposit', q.id || ':balance', q.id || ':extra')
    where quotes.by_payments(q)
      and (moved or new.paid_amount is distinct from quotes.received(q.id, split_part(e.ref, ':', 2)))
  ) then
    raise exception 'תשלום של הצעה נרשם במסך ההצעה, בלשונית שיתוף / دفعة العرض تُسجَّل في شاشة العرض، في تبويب المشاركة';
  end if;
  return new;
end
$$;
drop trigger if exists finance_expected_quote_paid on finance.expected;
create trigger finance_expected_quote_paid
  before update of paid_amount, source_module, source_ref on finance.expected
  for each row execute function quotes.expected_paid_guard();

-- 'paid' exactly when a signed quote's payments cover its total.
create or replace function quotes.paid_status()
returns trigger language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
declare
  was_paid boolean := tg_op = 'UPDATE' and old.status = 'paid';
  covered  boolean;
begin
  -- declined, a payment taken back or not, and agreed again: with all of it in the books it is paid, and
  -- what is over is given back from there
  if tg_op = 'UPDATE' and new.status = 'approved' and old.status not in ('approved', 'paid')
     and quotes.takes_payments(new) and quotes.received(new.id) > 0 and quotes.received(new.id) >= new.final_price then
    new.status := 'paid';
    new.paid_date := quotes.local_today();
    return new;
  end if;
  if (new.status = 'paid') = was_paid
     or not quotes.by_payments(new) then
    return new;
  end if;
  covered := quotes.takes_payments(new) and coalesce(quotes.received(new.id) >= new.final_price, false);
  if new.status = 'paid' and not covered then
    raise exception 'הצעה מסומנת כשולמה כשכל הסכום נרשם — בלשונית שיתוף, תשלומים / يُعلَّم العرض مدفوعًا عندما يُسجَّل كامل المبلغ — في تبويب المشاركة، الدفعات';
  end if;
  -- where nothing was received there is no payment to take back
  if was_paid and covered and quotes.received(new.id) > 0 then
    raise exception 'כל התשלום התקבל — כדי לשנות, בטלו את רישום התשלום / استُلم كامل المبلغ — للتغيير، ألغوا تسجيل الدفعة';
  end if;
  return new;
end
$$;
-- Named to run after quotes_quotes_totals (62) — triggers fire in name order —
-- so it reads the total the database computed, never the one a client sent.
drop trigger if exists quotes_quotes_totals_status on quotes.quotes;
create trigger quotes_quotes_totals_status
  before insert or update of status on quotes.quotes
  for each row execute function quotes.paid_status();

-- A quote on the vertical layout stays on it: an old flat body keeps its manual
-- 'paid', and dropping the layout first would borrow that.
create or replace function quotes.layout_stays()
returns trigger language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
begin
  if quotes.is_vertical(old.content) and not quotes.is_vertical(new.content) then
    raise exception 'מבנה ההצעה לא משתנה / بنية العرض لا تتغيّر';
  end if;
  return new;
end
$$;
drop trigger if exists quotes_quotes_layout_stays on quotes.quotes;
create trigger quotes_quotes_layout_stays
  before update of content on quotes.quotes
  for each row execute function quotes.layout_stays();

-- A signed quote that comes to 0 has nothing to wait for. Named to run after
-- quotes_contracts_confirm (30), which approves the quote on signing.
create or replace function quotes.paid_when_free()
returns trigger language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
begin
  if new.status = 'signed' and old.status is distinct from 'signed' then
    update quotes.quotes q set status = 'paid', paid_date = quotes.local_today()
    where q.id = new.quote_id and q.final_price = 0 and quotes.is_vertical(q.content);
  end if;
  return new;
end
$$;
drop trigger if exists quotes_contracts_paid_when_free on quotes.contracts;
create trigger quotes_contracts_paid_when_free
  after update on quotes.contracts
  for each row execute function quotes.paid_when_free();

-- A quote whose money is in the books is archived, not deleted. One that only
-- held entries of finance, and let them go, takes that record with it.
create or replace function quotes.money_keeps_quote()
returns trigger language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
begin
  if exists (select 1 from quotes.payments p where p.quote_id = old.id)
     or exists (select 1 from quotes.expenses x where x.quote_id = old.id and (x.what is not null or x.voided_at is null)) then
    raise exception 'להצעה הזאת יש תשלומים או הוצאות בכספים — העבירו אותה לארכיון במקום למחוק / لهذا العرض دفعات أو مصاريف في المالية — انقلوه إلى الأرشيف بدل حذفه';
  end if;
  delete from quotes.expenses x where x.quote_id = old.id;
  return old;
end
$$;
drop trigger if exists quotes_quotes_money_keeps on quotes.quotes;
create trigger quotes_quotes_money_keeps
  before delete on quotes.quotes
  for each row execute function quotes.money_keeps_quote();

-- ---------------------------------------------------------------------
--  5) Payments
-- ---------------------------------------------------------------------
-- A new row in the books, or the reversal of one: `p_from` is what it reverses,
-- by what the books hold for it now, in the same category and period.
create or replace function quotes.reverse_entry(p_from uuid, p_ref text, p_note text)
returns void language plpgsql volatile
set search_path = pg_catalog, quotes, finance
as $$
declare
  held numeric;
begin
  -- the entry's lock first: a correction being posted is counted, or refused after
  perform 1 from finance.entries where id = p_from for update;
  held := quotes.book_amount(p_from);
  if held = 0 then
    return;                       -- an owner's correction already took it all back
  end if;
  insert into finance.entries (kind, category, amount, payment_method, entry_date, note, source_module, source_ref, event_id)
  select e.kind, e.category, -held, e.payment_method, e.entry_date, p_note, 'quotes', p_ref, e.event_id
  from finance.entries e where e.id = p_from;
end
$$;

-- What was taken back is settled: a correction (56) of it, or of the reversal,
-- would count money the books no longer hold. And a payment is corrected on its
-- quote alone — taken back there and recorded again — or the quote, the plan and
-- the customer's page would go on saying the old amount.
create or replace function quotes.voided_correction_guard()
returns trigger language plpgsql security definer
set search_path = pg_catalog, quotes, finance
as $$
declare
  e finance.entries;
begin
  select * into e from finance.entries where id = split_part(new.source_ref, ':', 3)::uuid for update;
  if e.source_module = 'quotes'
     and (e.amount < 0
          or exists (select 1 from quotes.payments p where p.entry_id = e.id and p.voided_at is not null)
          or exists (select 1 from quotes.expenses x where x.entry_id = e.id and x.voided_at is not null)) then
    raise exception 'הרישום הזה בוטל בהצעה — אין מה לתקן / أُلغي هذا التسجيل في العرض — لا شيء لتصحيحه';
  end if;
  if exists (select 1 from quotes.payments p where p.entry_id = e.id) then
    raise exception 'תשלום של הצעה מתקנים במסך ההצעה, בלשונית שיתוף: מבטלים את הרישום ורושמים אותו מחדש / تُصحَّح دفعة العرض في شاشة العرض، في تبويب المشاركة: يُلغى التسجيل ويُسجَّل من جديد';
  end if;
  return new;
end
$$;
drop trigger if exists finance_entries_voided_correction on finance.entries;
create trigger finance_entries_voided_correction
  before insert on finance.entries
  for each row when (new.source_module = 'override' and new.source_ref like 'override:entry:%')
  execute function quotes.voided_correction_guard();

-- The corrections of an entry (56) belong to the event it belongs to: a quote's
-- event is made late (take_money), and an attached expense takes and leaves one.
create or replace function quotes.corrections_follow()
returns trigger language plpgsql security definer
set search_path = pg_catalog, finance
as $$
declare
  flag text := coalesce(current_setting('levyam.finance_posting', true), '');
begin
  perform set_config('levyam.finance_posting', 'on', true);
  update finance.entries o set event_id = new.event_id
  where o.source_module = 'override' and o.source_ref like 'override:entry:' || new.id || ':c%';
  perform set_config('levyam.finance_posting', flag, true);
  return null;
end
$$;
drop trigger if exists finance_entries_corrections_follow on finance.entries;
create trigger finance_entries_corrections_follow
  after update of event_id on finance.entries
  for each row when (new.event_id is distinct from old.event_id and new.source_module is distinct from 'override')
  execute function quotes.corrections_follow();

-- The next reference of a payment on this expectation (21's grammar).
create or replace function quotes.payment_ref(p_expected uuid)
returns text language sql stable
set search_path = pg_catalog, finance
as $$
  select 'expected:' || p_expected || ':p' || (count(*) + 1)
  from finance.entries where source_module = 'quotes' and source_ref like 'expected:' || p_expected || '%'
$$;

-- Money given back, after an update left the total under what was received: the whole difference, once,
-- under zero in the income it came from. The caller (record_payment) checked who asks and holds the lock.
create or replace function quotes.record_refund(q quotes.quotes, p_over numeric, p_amount numeric, p_day date, p_method text, p_ref text)
returns jsonb language plpgsql volatile
set search_path = pg_catalog, quotes, finance
as $$
declare
  entry uuid;
  pay   uuid := gen_random_uuid();
begin
  if p_over <= 0 then
    raise exception 'אין החזר לרשום בהצעה הזאת / لا مبلغ لإرجاعه في هذا العرض';
  end if;
  if p_amount <> p_over then
    raise exception 'ההחזר הוא ₪% ונרשם במלואו / المبلغ المُرجع ₪% ويُسجَّل كاملًا', p_over, p_over;
  end if;
  perform set_config('levyam.finance_posting', 'on', true);
  insert into finance.entries (kind, category, amount, payment_method, entry_date, note, source_module, source_ref, event_id)
  values ('income', 'events', -p_amount, p_method, p_day,
          concat_ws(' · ', 'החזר — ' || q.customer_name || ' (' || q.quote_number || ')', nullif(p_ref, '')),
          'quotes', q.id || ':refund:' || pay, quotes.event_of(q.id))
  returning id into entry;
  insert into quotes.payments (id, quote_id, kind, amount, received_on, method, reference, entry_id)
  values (pay, q.id, 'refund', -p_amount, p_day, p_method, p_ref, entry);
  perform quotes.settle(q.id, p_day);
  return quotes.money(q.id);
end
$$;

-- Lev Yam records that a payment arrived. Needs all four permissions.
create or replace function quotes.record_payment(p_quote uuid, p_kind text, p_amount numeric, p_day date,
                                                 p_method text, p_reference text default '')
returns jsonb language plpgsql volatile security definer
set search_path = pg_catalog, quotes, finance
as $$
declare
  q     quotes.quotes;
  x     finance.expected;
  owed  numeric;
  entry uuid;
  ref   text := quotes.talk_trim(coalesce(p_reference, ''));
begin
  perform quotes.require_money(true);
  select * into q from quotes.quotes where id = p_quote for update;
  if not found or q.status not in ('approved', 'paid') or not quotes.takes_payments(q) then
    raise exception 'תשלום נרשם להצעה שמסומנת ״סוכמה״ ושההסכם שלה נחתם / تُسجَّل دفعة لعرض حالته «متفق عليه» ووُقّعت اتفاقيته';
  end if;
  perform quotes.check_money(p_amount, p_day, p_method);
  if ref <> '' and quotes.talk_text_problem(ref, 40, true) is not null then
    raise exception 'האסמכתה היא שורה אחת, עד 40 תווים / المرجع سطر واحد، حتى 40 حرفًا';
  end if;
  if p_kind is null or p_kind not in ('deposit', 'balance', 'extra', 'refund')
     or (q.paid_before is not null and p_kind in ('deposit', 'balance')) then
    raise exception 'payment kind';
  end if;
  if p_kind in ('deposit', 'balance') and quotes.received(q.id, p_kind) > 0 then
    raise exception 'התשלום הזה כבר נרשם / هذه الدفعة مسجّلة';
  end if;
  owed := q.final_price - quotes.received(q.id);
  if p_kind = 'refund' then
    return quotes.record_refund(q, -owed, p_amount, p_day, p_method, ref);
  end if;
  if p_kind = 'extra' and (owed <= 0 or (q.paid_before is null and quotes.received(q.id, 'balance') = 0)) then
    raise exception 'אין תוספת לגבייה בהצעה הזאת / لا مبلغ إضافي للتحصيل في هذا العرض';
  end if;
  if p_kind = 'deposit' and quotes.planned_deposit(q) = 0 then
    raise exception 'בהצעה הזאת אין מקדמה / لا عربون في هذا العرض';
  end if;
  if p_kind = 'balance' and quotes.planned_deposit(q) > 0 and quotes.received(q.id, 'deposit') = 0 then
    raise exception 'היתרה נרשמת אחרי המקדמה / يُسجَّل الباقي بعد العربون';
  end if;
  if p_amount > owed then
    raise exception 'הסכום גבוה ממה שנותר לגבייה (₪%) / المبلغ أعلى مما بقي للتحصيل (₪%)', owed, owed;
  end if;
  if p_kind in ('balance', 'extra') and p_amount <> owed then
    raise exception 'היתרה היא ₪% ונרשמת רק כשהתקבלה במלואה / الباقي ₪% ويُسجَّل فقط عند استلامه كاملًا', owed, owed;
  end if;

  -- signing planned it (40); without the row there is nothing to record against
  select * into x from finance.expected where source_module = 'quotes' and source_ref = q.id || ':' || p_kind for update;
  if not found then
    raise exception 'התשלום הזה חסר בצפי של הכספים / هذه الدفعة غير موجودة في توقعات المالية';
  end if;
  perform set_config('levyam.finance_posting', 'on', true);
  insert into finance.entries (kind, category, amount, payment_method, entry_date, note, source_module, source_ref, event_id)
  values ('income', 'events', p_amount, p_method, p_day,
          concat_ws(' · ', case p_kind when 'deposit' then 'מקדמה' when 'extra' then 'תוספת' else 'יתרה' end || ' — ' || q.customer_name || ' (' || q.quote_number || ')',
                    nullif(ref, '')),
          'quotes', quotes.payment_ref(x.id), x.event_id)
  returning id into entry;
  insert into quotes.payments (quote_id, kind, amount, received_on, method, reference, entry_id)
  values (q.id, p_kind, p_amount, p_day, p_method, ref, entry);
  perform quotes.settle(q.id, p_day);
  return quotes.money(q.id);
end
$$;

-- A payment recorded by mistake, taken back: the books get its reversal, the
-- plan expects it again, and a paid quote is waiting for payment again. The one
-- recorded last goes first.
create or replace function quotes.void_payment(p_payment uuid)
returns jsonb language plpgsql volatile security definer
set search_path = pg_catalog, quotes, finance
as $$
declare
  p quotes.payments;
  q quotes.quotes;
begin
  perform quotes.require_money(true);
  select * into q from quotes.quotes where id = (select quote_id from quotes.payments where id = p_payment) for update;
  select * into p from quotes.payments where id = p_payment;
  if not found or p.voided_at is not null then
    raise exception 'רישום התשלום לא נמצא או כבר בוטל / تسجيل الدفعة غير موجود أو أُلغي';
  end if;
  if exists (select 1 from quotes.payments l where l.quote_id = q.id and l.voided_at is null and l.created_at > p.created_at) then
    raise exception 'בטלו קודם את מה שנרשם אחריו / ألغوا أولًا ما سُجّل بعده';
  end if;
  update quotes.payments set voided_at = clock_timestamp(), voided_by = auth.uid() where id = p.id;
  perform set_config('levyam.finance_posting', 'on', true);
  perform quotes.reverse_entry(p.entry_id,
    case when p.kind = 'refund' then q.id || ':refund:' || p.id || ':void'
         else (select quotes.payment_ref(x.id) from finance.expected x where x.source_module = 'quotes' and x.source_ref = q.id || ':' || p.kind) end,
    'ביטול רישום תשלום — ' || q.customer_name || ' (' || q.quote_number || ')');
  perform quotes.settle(q.id);
  return quotes.money(q.id);
end
$$;

-- A payment recorded with a mistake, put right: taken back and recorded again in
-- one step, so the books keep both. The same rules hold: a deposit is corrected
-- before the balance is recorded, a balance is always what is left.
create or replace function quotes.correct_payment(p_payment uuid, p_amount numeric, p_day date, p_method text, p_reference text default '')
returns jsonb language plpgsql volatile security definer
set search_path = pg_catalog, quotes, finance
as $$
declare
  p quotes.payments;
begin
  perform quotes.require_money(true);
  perform 1 from quotes.quotes where id = (select quote_id from quotes.payments where id = p_payment) for update;
  select * into p from quotes.payments where id = p_payment;
  if found and p.voided_at is null and (abs(p.amount), p.received_on, p.method, p.reference)
       is not distinct from (p_amount, p_day, p_method, quotes.talk_trim(coalesce(p_reference, ''))) then
    return quotes.money(p.quote_id);     -- nothing to put right
  end if;
  perform quotes.void_payment(p_payment);
  return quotes.record_payment(p.quote_id, p.kind, p_amount, p_day, p_method, p_reference);
end
$$;

-- ---------------------------------------------------------------------
--  5b) Closing: Lev Yam says that everything is done (ADR 0099)
-- ---------------------------------------------------------------------
create or replace function quotes.set_closed(p_quote uuid, p_closed boolean)
returns quotes.quotes language plpgsql volatile security definer
set search_path = pg_catalog, quotes
as $$
declare
  q quotes.quotes;
begin
  perform core.require('quotes.manage');
  perform core.require('quotes.view');
  select * into q from quotes.quotes where id = p_quote for update;
  if not found then
    raise exception 'ההצעה לא נמצאה / لم يُعثر على العرض';
  end if;
  if p_closed is null then
    raise exception 'closed';
  end if;
  if p_closed = (q.closed_at is not null) then
    return q;
  end if;
  if p_closed and (q.status <> 'paid' or q.archived or q.event_date > quotes.local_today()) then
    raise exception 'סוגרים הצעה אחרי שהאירוע התקיים והכול שולם / يُغلق العرض بعد إقامة الفعالية ودفع كامل المبلغ';
  end if;
  if p_closed and quotes.by_payments(q) and quotes.received(q.id) > q.final_price then
    raise exception 'התקבל יותר מהמחיר הסופי — רשמו את ההחזר לפני הסגירה / استُلم أكثر من السعر النهائي — سجّلوا المبلغ المُرجع قبل الإغلاق';
  end if;
  update quotes.quotes set closed_at = case when p_closed then clock_timestamp() end,
                           closed_by = case when p_closed then auth.uid() end
  where id = q.id returning * into q;
  return q;
end
$$;

-- A closed quote's status, payments and expenses stand still, whoever writes: it is opened again first.
create or replace function quotes.closed_guard()
returns trigger language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
begin
  -- on quotes the trigger's own condition has said it; nested, because a quote has no quote_id to read
  if tg_table_name <> 'quotes' then
    if not exists (select 1 from quotes.quotes q where q.id = new.quote_id and q.closed_at is not null) then
      return new;
    end if;
  end if;
  raise exception 'ההצעה סגורה — פתחו אותה מחדש כדי לשנות / العرض مغلق — أعيدوا فتحه للتغيير';
end
$$;
drop trigger if exists quotes_quotes_closed on quotes.quotes;
create trigger quotes_quotes_closed before update on quotes.quotes
  for each row when (old.closed_at is not null and new.closed_at is not null and new.status is distinct from old.status)
  execute function quotes.closed_guard();
drop trigger if exists quotes_payments_closed on quotes.payments;
create trigger quotes_payments_closed before insert or update on quotes.payments
  for each row execute function quotes.closed_guard();
drop trigger if exists quotes_expenses_closed on quotes.expenses;
create trigger quotes_expenses_closed before insert or update on quotes.expenses
  for each row execute function quotes.closed_guard();

-- ---------------------------------------------------------------------
--  6) Expenses
-- ---------------------------------------------------------------------
-- The quote, locked, if an expense may be put on it: agreed, or paid.
create or replace function quotes.expense_turn(p_quote uuid, p_vertical text)
returns quotes.quotes language plpgsql volatile
set search_path = pg_catalog, quotes
as $$
declare
  q quotes.quotes;
begin
  perform quotes.require_money(true);
  select * into q from quotes.quotes where id = p_quote for update;
  if not found or not quotes.is_vertical(q.content) or q.status not in ('approved', 'paid') then
    raise exception 'הוצאות נרשמות להצעה ששני הצדדים אישרו / تُسجَّل المصاريف لعرض وافق عليه الطرفان';
  end if;
  if p_vertical is null or p_vertical not in ('venue', 'food', 'content') then
    raise exception 'expense vertical';
  end if;
  return q;
end
$$;

-- `p_id` is the form's own: sent again when the answer was lost, it posts nothing twice.
create or replace function quotes.add_expense(p_quote uuid, p_id uuid, p_vertical text, p_what text, p_amount numeric, p_day date,
                                              p_method text, p_supplier text default '')
returns jsonb language plpgsql volatile security definer
set search_path = pg_catalog, quotes, finance, events
as $$
declare
  q     quotes.quotes := quotes.expense_turn(p_quote, p_vertical);
  entry uuid;
  item  text := quotes.talk_trim(coalesce(p_what, ''));
  supp  text := quotes.talk_trim(coalesce(p_supplier, ''));
begin
  if p_id is null then
    raise exception 'expense id';
  end if;
  if exists (select 1 from quotes.expenses x where x.id = p_id) then
    -- the same form again is answered as it stands; a changed one is not dropped in silence
    if exists (select 1 from quotes.expenses x join finance.entries e on e.id = x.entry_id
               where x.id = p_id and x.quote_id = q.id and x.voided_at is null
                 and (x.vertical, x.what, x.supplier, e.amount, e.entry_date, e.payment_method)
                     is not distinct from (p_vertical, item, supp, p_amount, p_day, p_method)) then
      return quotes.money(q.id);
    end if;
    raise exception 'ההוצאה כבר נשמרה — סגרו את הטופס; כדי לשנות, בטלו אותה ורשמו מחדש / المصروف محفوظ — أغلقوا النموذج؛ للتغيير، ألغوه وسجّلوه من جديد';
  end if;
  perform quotes.check_money(p_amount, p_day, p_method);
  if quotes.talk_text_problem(item, 80, true) is not null
     or (supp <> '' and quotes.talk_text_problem(supp, 60, true) is not null) then
    raise exception 'כתבו על מה ההוצאה, בשורה אחת עד 80 תווים; ספק עד 60 / اكتبوا لأجل ماذا المصروف، سطر واحد حتى 80 حرفًا؛ المورّد حتى 60';
  end if;
  perform set_config('levyam.finance_posting', 'on', true);
  insert into finance.entries (kind, category, amount, payment_method, entry_date, note, source_module, source_ref, event_id)
  values ('expense', 'event_' || p_vertical, p_amount, p_method, p_day,
          concat_ws(' · ', item, nullif(supp, ''), q.customer_name || ' (' || q.quote_number || ')'),
          'quotes', q.id || ':expense:' || p_id,
          quotes.event_of(q.id))
  returning id into entry;
  perform set_config('levyam.finance_posting', '', true);
  insert into quotes.expenses (id, quote_id, vertical, what, supplier, entry_id)
  values (p_id, q.id, p_vertical, item, supp, entry);
  return quotes.money(q.id);
end
$$;

-- The expenses typed in finance that may be attached: no module wrote them, no
-- quote holds them, and they are of no other event. The newest first.
create or replace function quotes.attachable_expenses(p_quote uuid)
returns jsonb language plpgsql stable security definer
set search_path = pg_catalog, quotes, finance, events
as $$
begin
  perform quotes.require_money(true);
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', e.id, 'amount', e.amount, 'date', e.entry_date, 'note', coalesce(e.note, ''),
                                        'he', c.label_he, 'ar', c.label_ar)
                     order by e.entry_date desc, e.id)
    from (
      select * from finance.entries n
      where n.kind = 'expense' and n.source_module is null
        and (n.event_id is null
             or n.event_id = quotes.event_of(p_quote))
        and not exists (select 1 from quotes.expenses x where x.entry_id = n.id and x.voided_at is null)
      order by n.entry_date desc, n.id limit 60) e
    left join finance.categories c on c.kind = e.kind and c.key = e.category), '[]');
end
$$;

create or replace function quotes.attach_expense(p_quote uuid, p_vertical text, p_entry uuid)
returns jsonb language plpgsql volatile security definer
set search_path = pg_catalog, quotes, finance, events
as $$
declare
  q  quotes.quotes := quotes.expense_turn(p_quote, p_vertical);
  e  finance.entries;
  ev uuid := quotes.event_of(p_quote);
begin
  select * into e from finance.entries where id = p_entry for update;
  if not found or e.kind <> 'expense' or e.source_module is not null
     or (e.event_id is not null and e.event_id is distinct from ev)
     or exists (select 1 from quotes.expenses x where x.entry_id = p_entry and x.voided_at is null) then
    raise exception 'ההוצאה הזאת לא פנויה לצירוף / هذا المصروف غير متاح للإرفاق';
  end if;
  insert into quotes.expenses (quote_id, vertical, entry_id, gave_event)
  values (q.id, p_vertical, e.id, e.event_id is null and ev is not null);
  if e.event_id is null and ev is not null then
    update finance.entries set event_id = ev where id = e.id;
  end if;
  return quotes.money(q.id);
end
$$;

-- An expense posted here gets its reversal in the books; an attached one stays
-- in finance and is only let go. Whatever became of the quote since.
create or replace function quotes.void_expense(p_expense uuid)
returns jsonb language plpgsql volatile security definer
set search_path = pg_catalog, quotes, finance
as $$
declare
  x quotes.expenses;
  q quotes.quotes;
begin
  perform quotes.require_money(true);
  select * into q from quotes.quotes where id = (select quote_id from quotes.expenses where id = p_expense) for update;
  select * into x from quotes.expenses where id = p_expense;
  if not found or x.voided_at is not null then
    raise exception 'ההוצאה לא נמצאה או כבר בוטלה / المصروف غير موجود أو أُلغي';
  end if;
  update quotes.expenses set voided_at = clock_timestamp(), voided_by = auth.uid() where id = x.id;
  if x.what is null then
    if x.gave_event then
      -- unless finance has since moved it to another event
      update finance.entries set event_id = null where id = x.entry_id and event_id = quotes.event_of(q.id);
    end if;
  else
    perform set_config('levyam.finance_posting', 'on', true);
    perform quotes.reverse_entry(x.entry_id, q.id || ':expense:' || x.id || ':void',
      'ביטול הוצאה — ' || x.what || ' · ' || q.customer_name || ' (' || q.quote_number || ')');
    perform set_config('levyam.finance_posting', '', true);
  end if;
  return quotes.money(q.id);
end
$$;

-- An expense a quote holds is not deleted in finance, nor turned into income:
-- let go of it on the quote first. Its amount and its note stay finance's.
create or replace function quotes.attached_entry_guard()
returns trigger language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
declare
  num text;
begin
  if tg_op = 'DELETE' or new.kind is distinct from old.kind then
    select q.quote_number into num from quotes.expenses x join quotes.quotes q on q.id = x.quote_id where x.entry_id = old.id and x.voided_at is null;
    if found then
      raise exception 'ההוצאה מצורפת להצעה (%) — בטלו את הצירוף שם קודם / المصروف مرفق بعرض (%) — ألغوا الإرفاق هناك أولًا', num, num;
    end if;
  end if;
  -- let go of: the record of having held it goes with the entry
  if tg_op = 'DELETE' then
    delete from quotes.expenses x where x.entry_id = old.id and x.what is null;
    return old;
  end if;
  return new;
end
$$;
drop trigger if exists finance_entries_attached on finance.entries;
create trigger finance_entries_attached
  before delete or update of kind on finance.entries
  for each row execute function quotes.attached_entry_guard();

-- ---------------------------------------------------------------------
--  7) The money of a quote, as the screen shows it
-- ---------------------------------------------------------------------
-- Income and expense per vertical. Income is before VAT, the discount spread
-- over the verticals in agorot so that they sum to the quote's own net.
create or replace function quotes.profit(q quotes.quotes)
returns jsonb language sql stable
set search_path = pg_catalog, quotes
as $$
  with t as (select quotes.compute_totals(q.content) as j),
  v as (
    select k, o, coalesce((t.j -> 'byVertical' ->> k)::numeric, 0) as gross
    from t, unnest(array['venue', 'food', 'content']) with ordinality u(k, o)
  ),
  c as (
    select k, o, gross, sum(gross) over (order by o) as upto, (select (j ->> 'discountPct')::numeric from t) as pct from v
  )
  select jsonb_agg(jsonb_build_object(
    'vertical', k,
    'income', gross - (quotes.round_half_up(upto * pct * 0.01, 2) - quotes.round_half_up((upto - gross) * pct * 0.01, 2)),
    'expense', coalesce((select sum(quotes.book_amount(x.entry_id)) from quotes.expenses x
                         where x.quote_id = q.id and x.vertical = k and x.voided_at is null), 0)) order by o)
  from c
$$;

-- What the caller may see was checked by whoever calls this.
create or replace function quotes.money(p_quote uuid)
returns jsonb language sql stable
set search_path = pg_catalog, quotes, finance
as $$
  select jsonb_build_object(
    'open',    q.status in ('approved', 'paid'),
    'total',   coalesce(q.final_price, 0),
    'got',     r.got,
    'left',    coalesce(q.final_price, 0) - r.got,
    'deposit', quotes.planned_deposit(q),
    'depositDue', quotes.deposit_due(q.id),
    -- an old quote marked paid by hand before its first update (69); null for any other
    'before',  q.paid_before,
    -- the planned deposit is no longer what the recorded one is measured by
    'updated', quotes.updated_on(q.id) is not null,
    'payments', coalesce((
      select jsonb_agg(jsonb_build_object('id', p.id, 'kind', p.kind, 'amount', p.amount, 'date', p.received_on,
                                          'method', p.method, 'reference', p.reference)
                       order by p.created_at)
      from quotes.payments p where p.quote_id = q.id and p.voided_at is null), '[]'),
    'profit',  quotes.profit(q),
    'expenses', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', x.id, 'vertical', x.vertical, 'what', coalesce(x.what, nullif(btrim(e.note), ''), c.label_he, ''),
               'supplier', x.supplier, 'attached', x.what is null, 'voided', x.voided_at is not null,
               'amount', case when x.voided_at is null then quotes.book_amount(e.id) else e.amount end,
               'date', e.entry_date, 'method', e.payment_method) order by e.entry_date, x.created_at)
      from quotes.expenses x join finance.entries e on e.id = x.entry_id
      left join finance.categories c on c.kind = e.kind and c.key = e.category
      where x.quote_id = q.id), '[]'))
  from quotes.quotes q, lateral (select quotes.received(q.id) as got) r
  where q.id = p_quote
$$;

create or replace function quotes.quote_money(p_quote uuid)
returns jsonb language plpgsql stable security definer
set search_path = pg_catalog, quotes
as $$
begin
  perform quotes.require_money(false);
  return quotes.money(p_quote);
end
$$;

-- ---------------------------------------------------------------------
--  8) The customer's page: where the payment stands, once signed. What was
--     received and what is left; never how, by whom, or anything of the expenses.
-- ---------------------------------------------------------------------
create or replace function quotes.link_payment(p_quote uuid)
returns jsonb language sql stable
set search_path = pg_catalog, quotes, finance
as $$
  select jsonb_build_object(
    -- recorded, and then given back whole: what is left is one payment
    'deposit',    case when p.got = 0 and p.deposit is not null then 0 else coalesce(p.deposit, quotes.planned_deposit(q)) end,
    'depositDue', quotes.deposit_due(q.id),
    'got',        p.got,
    -- money still to be given back is said between the two sides, not here
    'left',       greatest(coalesce(q.final_price, 0) - p.got, 0),
    -- the total as it now stands, and the last approved update of it (69); null when there was none
    'total',      coalesce(q.final_price, 0),
    'update',     case when u.at is not null then
                    jsonb_build_object('d', to_char(u.at at time zone 'Asia/Jerusalem', 'DD.MM.YYYY'), 'guests', q.guests) end,
    -- what is left was added after all was received: it is not what the event's day was to bring
    'extra',      p.whole and coalesce(q.final_price, 0) > p.got)
  from quotes.quotes q, lateral (select quotes.updated_on(q.id) as at) u, lateral (
    select coalesce(sum(y.amount), 0) as got, sum(y.amount) filter (where y.kind = 'deposit') as deposit,
           coalesce(bool_or(y.kind = 'balance'), false) as whole
    from quotes.payments y where y.quote_id = q.id and y.voided_at is null) p
  -- as link_contract (68) shows the contract: the page has both or neither
  where q.id = p_quote and quotes.is_agreed(q.id)
    and exists (select 1 from quotes.contracts c where c.quote_id = q.id and c.status = 'signed' and c.content ->> 'v' = '2')
$$;

create or replace function quotes.link_more(p_quote uuid, p_version integer, p_open boolean)
returns jsonb language sql stable
set search_path = pg_catalog, quotes
as $$
  select jsonb_build_object(
    'talk',      quotes.link_talk(p_quote, p_version, p_open),
    'agreement', quotes.link_agreement(p_quote, p_version, p_open),
    'contract',  quotes.link_contract(p_quote),
    'payment',   quotes.link_payment(p_quote))
$$;

-- ---------------------------------------------------------------------
--  9) Grants: the doors to a signed-in user, everything else to nobody
-- ---------------------------------------------------------------------
revoke all on function quotes.is_vertical(jsonb) from public, anon, authenticated;
revoke all on function quotes.is_old_form(jsonb, text) from public, anon, authenticated;
revoke all on function quotes.by_payments(quotes.quotes) from public, anon, authenticated;
revoke all on function quotes.settle(uuid, date) from public, anon, authenticated;
revoke all on function quotes.takes_payments(quotes.quotes) from public, anon, authenticated;
revoke all on function quotes.updated_on(uuid) from public, anon, authenticated;
revoke all on function quotes.record_refund(quotes.quotes, numeric, numeric, date, text, text) from public, anon, authenticated;
revoke all on function quotes.is_signed(uuid) from public, anon, authenticated;
revoke all on function quotes.received(uuid, text) from public, anon, authenticated;
revoke all on function quotes.event_of(uuid) from public, anon, authenticated;
revoke all on function quotes.planned_deposit(quotes.quotes) from public, anon, authenticated;
revoke all on function quotes.deposit_due(uuid) from public, anon, authenticated;
revoke all on function quotes.take_money(uuid, uuid) from public, anon, authenticated;
revoke all on function quotes.book_amount(uuid) from public, anon, authenticated;
revoke all on function quotes.require_money(boolean) from public, anon, authenticated;
revoke all on function quotes.check_money(numeric, date, text) from public, anon, authenticated;
revoke all on function quotes.lay_out_plan(uuid) from public, anon, authenticated;
revoke all on function quotes.expected_paid_guard() from public, anon, authenticated;
revoke all on function quotes.paid_status() from public, anon, authenticated;
revoke all on function quotes.layout_stays() from public, anon, authenticated;
revoke all on function quotes.paid_when_free() from public, anon, authenticated;
revoke all on function quotes.money_keeps_quote() from public, anon, authenticated;
revoke all on function quotes.voided_correction_guard() from public, anon, authenticated;
revoke all on function quotes.corrections_follow() from public, anon, authenticated;
revoke all on function quotes.reverse_entry(uuid, text, text) from public, anon, authenticated;
revoke all on function quotes.payment_ref(uuid) from public, anon, authenticated;
revoke all on function quotes.expense_turn(uuid, text) from public, anon, authenticated;
revoke all on function quotes.attached_entry_guard() from public, anon, authenticated;
revoke all on function quotes.profit(quotes.quotes) from public, anon, authenticated;
revoke all on function quotes.money(uuid) from public, anon, authenticated;
revoke all on function quotes.link_payment(uuid) from public, anon, authenticated;
revoke all on function quotes.link_more(uuid, integer, boolean) from public, anon, authenticated;

revoke all on function quotes.quote_money(uuid) from public, anon, authenticated;
revoke all on function quotes.record_payment(uuid, text, numeric, date, text, text) from public, anon, authenticated;
revoke all on function quotes.void_payment(uuid) from public, anon, authenticated;
revoke all on function quotes.add_expense(uuid, uuid, text, text, numeric, date, text, text) from public, anon, authenticated;
revoke all on function quotes.attachable_expenses(uuid) from public, anon, authenticated;
revoke all on function quotes.attach_expense(uuid, text, uuid) from public, anon, authenticated;
revoke all on function quotes.void_expense(uuid) from public, anon, authenticated;
grant execute on function quotes.quote_money(uuid) to authenticated;
grant execute on function quotes.record_payment(uuid, text, numeric, date, text, text) to authenticated;
grant execute on function quotes.void_payment(uuid) to authenticated;
revoke all on function quotes.correct_payment(uuid, numeric, date, text, text) from public, anon, authenticated;
grant execute on function quotes.correct_payment(uuid, numeric, date, text, text) to authenticated;
revoke all on function quotes.set_closed(uuid, boolean) from public, anon, authenticated;
grant execute on function quotes.set_closed(uuid, boolean) to authenticated;
revoke all on function quotes.closed_guard() from public, anon, authenticated;
grant execute on function quotes.add_expense(uuid, uuid, text, text, numeric, date, text, text) to authenticated;
grant execute on function quotes.attachable_expenses(uuid) to authenticated;
grant execute on function quotes.attach_expense(uuid, text, uuid) to authenticated;
grant execute on function quotes.void_expense(uuid) to authenticated;

-- =====================================================================
-- schema/72_quotes_board.sql
-- =====================================================================
-- =====================================================================
--  72_quotes_board.sql — the stage of every quote, its next step and whose turn
--  it is (stage 8 of docs/plans/quotes-shared-document.md; ADR 0091).
--
--  Run AFTER 63 and 71. Re-runnable; nothing is stored.
--
--  quotes.next_step is the ONE place that rule lives. The home list, the
--  calendar, the table and the quote screen show its answer; no screen works it
--  out for itself. The words are the screen's (i18n.ts), by the step's name.
--
--    stage  draft · sent · agreed · signed · deposit · paid · declined · expired
--           ('signed' and 'deposit' are read from the contract and the payments;
--           the six stored status values stay)
--    who    us        Lev Yam's turn: the quote is on the to-do list
--           customer  the customer's
--           later     nobody's now; it comes back by itself on a day
--           done      nothing is left
--           none      not active
--           A request that waits for the owner's approval (69) goes before all of it.
--    gap    the customer has another version than Lev Yam sees, or null:
--           changed   it was changed since it was published (68)
--           unseen    a new version was published and they have not opened it on their
--                     link. A first version has nothing older to be mistaken for.
--    seen   the latest version the customer opened on the link
--    rev    a mark that moves with anything the quote's screens show: they ask for
--           the board every few seconds and read the rest again only when it moved
-- =====================================================================

-- What the customer wrote that Lev Yam has not answered or marked handled, and
-- the requests not decided (talk.ts, waitingCount, counts the same).
create or replace function quotes.unseen(p_quote uuid)
returns integer language sql stable
set search_path = pg_catalog, quotes
as $$
  select ((select count(*) from quotes.comments c
           left join quotes.comment_threads t on t.quote_id = c.quote_id and t.anchor = c.anchor
           where c.quote_id = p_quote and c.side = 'customer'
             and (t.handled_at is null or c.created_at >= t.handled_at))
        + (select count(*) from quotes.change_requests r where r.quote_id = p_quote and r.status = 'pending'))::integer
$$;

-- What the screens of one quote show, as one mark. Counts and stamps, never the
-- values: an opaque text for any holder of quotes.view, the money's rows included.
create or replace function quotes.rev(q quotes.quotes)
returns text language sql stable
set search_path = pg_catalog, quotes
as $$
  select md5(concat_ws('|', q::text,
    (select concat_ws(',', c.id, c.status, c.updated_at) from quotes.contracts c where c.quote_id = q.id),
    (select concat_ws(',', l.enabled, l.created_at, l.replaced_at, l.seen_version, l.seen_at) from quotes.share_links l where l.quote_id = q.id),
    (select concat_ws(',', count(*), max(v.version)) from quotes.quote_versions v where v.quote_id = q.id),
    (select concat_ws(',', count(*), max(a.created_at)) from quotes.approvals a where a.quote_id = q.id),
    (select concat_ws(',', count(*), max(c.id)) from quotes.comments c where c.quote_id = q.id),
    (select string_agg(concat_ws(',', t.anchor, t.resolved, t.handled_at), ';' order by t.anchor) from quotes.comment_threads t where t.quote_id = q.id),
    (select string_agg(concat_ws(',', r.id, r.status), ';' order by r.id) from quotes.change_requests r where r.quote_id = q.id),
    (select concat_ws(',', count(*), count(p.voided_at), max(p.created_at)) from quotes.payments p where p.quote_id = q.id),
    (select concat_ws(',', count(*), count(x.voided_at), max(x.created_at)) from quotes.expenses x where x.quote_id = q.id),
    (select concat_ws(',', count(*), count(a.decided_at), max(a.created_at)) from quotes.amendments a where a.quote_id = q.id)))
$$;

-- p_money: the caller may see amounts received (finance.view).
create or replace function quotes.next_step(q quotes.quotes, p_money boolean)
returns jsonb language plpgsql stable
set search_path = pg_catalog, quotes
as $$
declare
  today    date := quotes.local_today();
  lines    boolean := coalesce(jsonb_typeof(q.content -> 'items') = 'array' and jsonb_array_length(q.content -> 'items') > 0, false);
  old_form boolean := quotes.is_old_form(q.content, q.status);
  c        quotes.contracts;
  signed   boolean;
  sharing  boolean := (select s.sharing_enabled from quotes.settings s where s.id);
  ver      integer := quotes.latest_version(q.id);
  agreed   boolean := quotes.is_agreed(q.id);
  link     quotes.share_links;
  no_link  boolean;
  us       boolean;
  them     boolean;
  got      numeric;
  dep      numeric;
  n        integer := quotes.unseen(q.id);
  stage    text;
  who      text := 'us';
  step     text;
  late     boolean := false;
  amount   numeric;
  day      date;
  changed  boolean := false;
  has_cost boolean;
begin
  select * into c from quotes.contracts k where k.quote_id = q.id;
  select * into link from quotes.share_links l where l.quote_id = q.id;
  -- with sharing off for everyone the link is no step: the customer answers by phone (65)
  no_link := sharing and not coalesce(link.enabled, false);
  signed := coalesce(c.status = 'signed', false);
  got := quotes.received(q.id);
  stage := case
    when q.status in ('declined', 'expired', 'paid') then q.status
    -- an old contract could be signed while its quote still said 'sent'
    when signed then case when got > 0 then 'deposit' else 'signed' end
    when q.status = 'approved' then 'agreed'
    -- the sweep (65, auto_expire) runs when the home opens; a link can be read before it
    when q.status = 'sent' and q.valid_until < today then 'expired'
    else q.status end;
  -- a published quote still open to change: whatever Lev Yam wrote since is not what the customer reads
  if ver is not null and not q.archived and stage in ('sent', 'agreed', 'expired') then
    changed := not lines or quotes.unpublished_changes(q.id);
  end if;

  if q.archived then
    who := 'none'; step := 'archived';
  elsif stage = 'declined' then
    who := 'none'; step := 'declined';
  elsif stage = 'paid' then
    if got > q.final_price and quotes.by_payments(q) then
      -- an approved update left the total under what was received (69)
      step := 'refund'; amount := got - q.final_price;
    -- done only when Lev Yam closed it (71, ADR 0099)
    elsif q.closed_at is not null then
      who := 'done'; step := 'done';
    else
      has_cost := old_form or exists (select 1 from quotes.expenses x where x.quote_id = q.id and x.voided_at is null);
      if q.event_date > today then
        who := 'later'; day := q.event_date;
        step := case when has_cost then 'close_later' else 'expenses_later' end;
      else
        step := case when has_cost then 'close' else 'expenses' end;
      end if;
    end if;

  elsif q.paid_before is not null then
    -- an old quote, paid by hand and updated since: what the update added is still to come in
    step := 'extra'; amount := q.final_price - got;

  elsif old_form then
    -- no payments are recorded on it: it is marked paid by hand after the event
    if stage = 'expired' then
      who := 'none'; step := 'expired_old';
    elsif stage = 'draft' then
      if q.event_date < today then who := 'none'; step := 'date_passed'; else step := 'old_draft'; end if;
    elsif stage = 'sent' then
      who := 'customer'; step := 'old_sent';
    elsif q.event_date > today then
      who := 'later'; step := 'collect_later'; day := q.event_date; amount := q.final_price;
    else
      step := 'collect_old'; amount := q.final_price; day := q.event_date; late := q.event_date < today;
    end if;

  elsif stage in ('signed', 'deposit') then
    dep := quotes.planned_deposit(q);
    -- (one that was recorded and then given back whole is not asked for again: what is left is the balance)
    if dep > 0 and got = 0 and quotes.received(q.id, 'deposit') = 0 then
      step := 'deposit'; amount := dep;
      day := quotes.deposit_due(q.id);
      -- a plan made before 63 may be due after the event itself
      late := day < today or q.event_date < today;
    elsif quotes.received(q.id, 'balance') > 0 then
      step := 'extra'; amount := q.final_price - got;
    else
      -- the balance is Lev Yam's from the event day, and late from the day after
      amount := q.final_price - got;
      day := q.event_date;
      if q.event_date > today then
        who := 'later'; step := 'collect_later';
      else
        step := 'balance'; late := q.event_date < today;
      end if;
    end if;

  elsif stage = 'expired' then
    day := q.valid_until;
    -- nothing to extend once the event's own day is gone
    if q.event_date < today then who := 'none'; step := 'date_passed'; else step := 'extend'; end if;
  elsif n > 0 then
    step := 'answer';

  elsif stage = 'agreed' then
    if c.id is null then
      step := 'contract';
    elsif ver is not null and not agreed then
      -- no door leads here (67); sign_blocker would raise, and take every other quote's answer with it
      step := 'approve';
    elsif changed then
      -- publishing asks for a validity that has not passed
      if q.valid_until < today then step := 'extend'; day := q.valid_until; else step := 'publish_update'; end if;
    elsif quotes.sign_blocker(c) is not null then
      step := 'contract_fix';
    elsif q.event_date <= today then
      -- it took place, or does today, unsigned: no payment can be recorded until it is signed
      step := 'sign_now'; day := q.event_date; late := q.event_date < today;
    elsif ver is not null and no_link then
      step := 'link';
    else
      who := 'customer'; step := 'sign';
    end if;

  -- a draft, or sent and waiting
  elsif q.event_date < today then
    step := 'date_change'; day := q.event_date;
  elsif not lines then
    step := 'build';
  elsif q.valid_until < today then
    step := 'extend'; day := q.valid_until;
  elsif ver is null then
    step := 'publish';
  elsif changed then
    step := 'publish_update';
  else
    select coalesce(bool_or(a.side = 'owner'), false), coalesce(bool_or(a.side = 'customer'), false) into us, them
    from quotes.approvals a where a.quote_id = q.id and a.version = ver;
    if not them and no_link then
      step := 'link';
    elsif sharing and not them and coalesce(link.seen_version, 0) < ver then
      step := 'send';
    elsif not us then
      step := case when them then 'approve_last' else 'approve' end;
    else
      who := 'customer'; step := 'approve_customer'; day := q.valid_until;
    end if;
  end if;

  return jsonb_build_object('id', q.id, 'stage', stage, 'who', who, 'step', step, 'late', coalesce(late, false), 'unseen', n,
                            'day', day, 'amount', case when p_money then amount end, 'version', ver,
                            -- both sides approved it: the statuses offered by hand follow (67)
                            'agreed', agreed,
                            'gap', case
                              -- closed, or its day has passed: nothing is published to them any more
                              when who = 'none' then null
                              when changed then 'changed'
                              when stage in ('sent', 'agreed', 'expired') and sharing and link.enabled
                                   and ver > 1 and coalesce(link.seen_version, 0) < ver then 'unseen'
                            end,
                            'seen', link.seen_version,
                            'rev', quotes.rev(q));
end
$$;

-- A request that waits is the owner's to decide, and everybody else's to wait for: it takes the step's place.
create or replace function quotes.waiting_step(p_next jsonb, p_waits boolean, p_approver boolean)
returns jsonb language sql stable
set search_path = pg_catalog, quotes
as $$
  select p_next || case when p_waits and p_next ->> 'who' <> 'none'
    then jsonb_build_object('who', case when p_approver then 'us' else 'later' end,
                            'step', case when p_approver then 'approve_change' else 'change_waits' end,
                            'late', false, 'day', null, 'amount', null)
    else '{}' end
$$;

-- Every quote, or one. Needs quotes.view.
create or replace function quotes.board(p_quote uuid default null)
returns jsonb language plpgsql stable security definer
set search_path = pg_catalog, quotes, core
as $$
declare
  money boolean;
  boss  boolean;
begin
  perform core.require('quotes.view');
  boss := core.has_permission('quotes.approve_changes');
  money := core.has_permission('finance.view');
  return coalesce((
    select jsonb_agg(quotes.waiting_step(quotes.next_step(q, money), a.id is not null, boss))
    from quotes.quotes q
    left join quotes.amendments a on a.quote_id = q.id and a.state = 'pending'     -- one at most (69)
    where p_quote is null or q.id = p_quote), '[]');
end
$$;

revoke all on function quotes.unseen(uuid) from public, anon, authenticated;
revoke all on function quotes.rev(quotes.quotes) from public, anon, authenticated;
revoke all on function quotes.next_step(quotes.quotes, boolean) from public, anon, authenticated;
revoke all on function quotes.waiting_step(jsonb, boolean, boolean) from public, anon, authenticated;
revoke all on function quotes.board(uuid) from public, anon, authenticated;
grant execute on function quotes.board(uuid) to authenticated;

-- =====================================================================
-- schema/73_quotes_lockdown.sql
-- =====================================================================
-- =====================================================================
--  73_quotes_lockdown.sql — what a signed-in user may still write to a quote
--  and a contract by hand (stage 9 of docs/plans/quotes-shared-document.md).
--
--  Run last of the quotes files. Re-runnable. On a tier it goes in just before
--  the client that calls quotes.set_contract_status: the page before it writes
--  contracts directly, and stops being able to. The way back, for a reverted
--  client, is supabase/undo/73_quotes_lockdown_undo.sql.
--
--    * CONTRACTS are written by functions alone: generate_contract and
--      save_contract_text (64), sign_contract (68) and set_contract_status
--      (here). No client role holds insert, update or delete on the table, and
--      its three write policies are gone.
--    * 'signed' needs its record: a contract becomes signed only after its row
--      in contract_signatures, whoever updates it. (A contract signed before
--      this system is imported as signed, by the table's owner alone.)
--    * QUOTES keep direct writes, on the columns the screens edit: the event's
--      details, the lead source, the body, the status, the notes, the
--      preparations list and the archive. The totals, the dates the database
--      stamps, the validity (extend_validity), event_confirmed, the number and
--      the author are not writable.
--    * What a client writes into a quote (quotes.client_write):
--        - nothing of the offer after it was signed or paid: a change is a new
--          quote. The status, the notes, the preparations and the archive stay;
--        - nothing of an old quote (flat lines, or only its totals) either, and no
--          new lines in that shape (nor does it go back to an empty draft: 63);
--        - a vertical body the editor can open again: known verticals, no
--          negative quantity or price, percents from 0 to 100, VAT from 0 to 1.
--
--  Before applying it on a tier, count the rows the shape check would refuse to
--  update from then on, a status or a note included, and fix any (none expected):
--    select count(*) from quotes.quotes where jsonb_typeof(content) <> 'object'
--      or jsonb_typeof(prep_checklist) <> 'array';
--
--  Re-applying 30 or 64 alone brings the direct writes back: 73 follows them
--  again. The grant audit reports the table grants if it did not.
-- =====================================================================

-- ---------------------------------------------------------------------
--  1) Contracts: functions only
-- ---------------------------------------------------------------------
-- A contract as sent, or a draft again. Never 'signed': that is the customer's on the link, or a
-- paper signature recorded with its file (68).
create or replace function quotes.set_contract_status(p_contract uuid, p_status text)
returns quotes.contracts language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
declare
  c quotes.contracts;
begin
  perform core.require('quotes.contracts');
  perform core.require('quotes.view');
  if p_status is null or p_status not in ('draft', 'sent') then
    raise exception 'ההסכם מסומן כטיוטה או כנשלח; חתימה נרשמת עם הקובץ החתום / تُعلَّم الاتفاقية كمسودة أو كمُرسَلة؛ التوقيع يُسجَّل مع الملف الموقّع';
  end if;
  -- the quote first, as every writer of both
  perform 1 from quotes.quotes q where q.id = (select k.quote_id from quotes.contracts k where k.id = p_contract) for update;
  select * into c from quotes.contracts where id = p_contract for update;
  if not found then
    raise exception 'ההסכם לא נמצא / لم يُعثر على الاتفاقية';
  end if;
  update quotes.contracts set status = p_status where id = c.id returning * into c;
  return c;
end
$$;
revoke all on function quotes.set_contract_status(uuid, text) from public, anon, authenticated;
grant execute on function quotes.set_contract_status(uuid, text) to authenticated;

revoke insert, update, delete on quotes.contracts from authenticated;
drop policy if exists quotes_contracts_write on quotes.contracts;
drop policy if exists quotes_contracts_insert on quotes.contracts;
drop policy if exists quotes_contracts_update on quotes.contracts;
drop policy if exists quotes_contracts_delete on quotes.contracts;

create or replace function quotes.signed_has_record()
returns trigger language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
begin
  if not exists (select 1 from quotes.contract_signatures s where s.contract_id = new.id) then
    raise exception 'הסכם נחתם רק עם רישום של החתימה / تُوقَّع الاتفاقية فقط مع تسجيل التوقيع';
  end if;
  return new;
end
$$;
revoke all on function quotes.signed_has_record() from public, anon, authenticated;
drop trigger if exists quotes_contracts_signed_has_record on quotes.contracts;
-- what the undo script leaves in this file's place
drop trigger if exists quotes_contracts_built on quotes.contracts;
drop function if exists quotes.built_contract_kept();
create trigger quotes_contracts_signed_has_record
  before update of status on quotes.contracts
  for each row when (new.status = 'signed' and old.status is distinct from 'signed')
  execute function quotes.signed_has_record();

-- ---------------------------------------------------------------------
--  2) Quotes: the columns the screens edit
-- ---------------------------------------------------------------------
revoke insert, update on quotes.quotes from authenticated;
grant insert (customer_name, contact_person, phone, email, event_type, event_date, guests, hours, lead_source_id, content)
  on quotes.quotes to authenticated;
grant update (customer_name, contact_person, phone, email, event_type, event_date, guests, hours, lead_source_id, content,
              status, archived, notes, prep_checklist)
  on quotes.quotes to authenticated;

-- ---------------------------------------------------------------------
--  3) Quotes: what may be written in them. For a client's own statement only
--     (the trigger's WHEN reads the role that wrote): the functions hold
--     their own rules.
-- ---------------------------------------------------------------------
create or replace function quotes.assert_vertical_body(content jsonb)
returns void language plpgsql immutable
set search_path = pg_catalog, quotes
as $$
declare
  t jsonb;
begin
  if jsonb_typeof(content -> 'items') is distinct from 'array' then
    raise exception 'גוף ההצעה אינו תקין / نص العرض غير صالح';
  end if;
  if exists (select 1 from jsonb_array_elements(content -> 'items') e
             where jsonb_typeof(e) is distinct from 'object'
                or coalesce(e ->> 'vertical', '') not in ('venue', 'food', 'content')
                or jsonb_typeof(e -> 'id') is distinct from 'string') then
    raise exception 'בהצעה יש שורה שאינה תקינה / في العرض سطر غير صالح';
  end if;
  if exists (select 1 from jsonb_array_elements(content -> 'items') e
             where quotes.strict_num(e -> 'qty') < 0 or quotes.strict_num(e -> 'price') < 0) then
    raise exception 'כמות ומחיר אינם מתחת לאפס / الكمية والسعر ليسا أقل من صفر';
  end if;
  -- the rates as the total itself reads them, defaults included (62)
  t := quotes.compute_totals(content);
  if (t ->> 'discountPct')::numeric not between 0 and 100
     or (t ->> 'depositPct')::numeric not between 0 and 100
     or (t ->> 'vatRate')::numeric not between 0 and 1 then
    raise exception 'הנחה ומקדמה הן בין 0 ל־100 אחוז, והמע״מ בין 0 ל־1 / الخصم والعربون بين 0 و100 بالمئة، والضريبة بين 0 و1';
  end if;
end
$$;

-- The deposit percent a vertical body names, or the totals rule's own (62).
create or replace function quotes.body_deposit(content jsonb)
returns numeric language sql immutable
set search_path = pg_catalog, quotes
as $$
  select quotes.num(coalesce(content -> 'depositPct', '30'))
$$;

create or replace function quotes.client_write()
returns trigger language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
begin
  -- the screens read both as what they are
  if jsonb_typeof(new.content) is distinct from 'object' or jsonb_typeof(new.prep_checklist) is distinct from 'array' then
    raise exception 'גוף ההצעה אינו תקין / نص العرض غير صالح';
  end if;
  if tg_op = 'UPDATE' then
    if (new.customer_name, new.contact_person, new.phone, new.email, new.event_type, new.event_date, new.guests, new.hours,
        new.lead_source_id, new.content)
       is distinct from
       (old.customer_name, old.contact_person, old.phone, old.email, old.event_type, old.event_date, old.guests, old.hours,
        old.lead_source_id, old.content) then
      -- the lines of a signed or paid quote are frozen for every writer (quotes.money_rules, 68); here the details with them
      if old.status = 'paid' or quotes.is_signed(old.id) then
        raise exception 'הצעה שנחתמה או שולמה אינה משתנה — שינוי הוא הצעה חדשה / العرض الموقّع أو المدفوع لا يتغير — التغيير عرض جديد';
      end if;
      if quotes.is_old_form(old.content, old.status) then
        raise exception 'הצעה מהמבנה הקודם אינה משתנה — שינוי הוא הצעה חדשה / عرض من الشكل السابق لا يتغير — التغيير عرض جديد';
      end if;
    end if;
    if new.content is not distinct from old.content then
      return new;
    end if;
  end if;
  if quotes.is_vertical(new.content) then
    perform quotes.assert_vertical_body(new.content);
    -- no deposit is the owner's to approve (69, ADR 0100), unless new quotes start without one
    if quotes.body_deposit(new.content) < 1
       and (tg_op = 'INSERT' or not quotes.is_vertical(old.content) or quotes.body_deposit(old.content) >= 1)
       and quotes.body_deposit((select s.quote_defaults from quotes.settings s where s.id)) >= 1 then
      raise exception 'ביטול המקדמה הוא באישור בעלים — בכפתור ״ביטול מקדמה״ / إلغاء العربون بموافقة المالك — عبر زر «إلغاء العربون»';
    end if;
    -- a screen opened before a waiver was approved would put the deposit back with whatever else it saves:
    -- after a waiver the deposit comes back only as a change of its own
    if tg_op = 'UPDATE' and quotes.body_deposit(old.content) < 1 and quotes.body_deposit(new.content) >= 1
       and new.content - 'depositPct' is distinct from old.content - 'depositPct'
       and exists (select 1 from quotes.amendments a where a.quote_id = new.id and a.kind = 'waive_deposit' and a.state = 'approved') then
      raise exception 'המקדמה בוטלה בינתיים — טענו את ההצעה מחדש / أُلغي العربون في الأثناء — أعيدوا تحميل العرض';
    end if;
  elsif coalesce(new.content -> 'items', '[]') <> '[]' then
    raise exception 'הצעה חדשה נבנית במבנה החדש / يُبنى العرض الجديد بالشكل الجديد';
  end if;
  return new;
end
$$;
-- ...and that new quotes start without one is the owner's to say too, or it would be a way around it.
create or replace function quotes.settings_write()
returns trigger language plpgsql security definer
set search_path = pg_catalog, quotes, core
as $$
begin
  if quotes.body_deposit(new.quote_defaults) < 1 and quotes.body_deposit(old.quote_defaults) >= 1 then
    perform core.require('quotes.approve_changes');
  end if;
  return new;
end
$$;
revoke all on function quotes.settings_write() from public, anon, authenticated;
drop trigger if exists quotes_settings_client_write on quotes.settings;
create trigger quotes_settings_client_write
  before update on quotes.settings
  for each row when (current_user = 'authenticated')
  execute function quotes.settings_write();
revoke all on function quotes.body_deposit(jsonb) from public, anon, authenticated;
revoke all on function quotes.assert_vertical_body(jsonb) from public, anon, authenticated;
revoke all on function quotes.client_write() from public, anon, authenticated;
drop trigger if exists quotes_quotes_client_write on quotes.quotes;
create trigger quotes_quotes_client_write
  before insert or update on quotes.quotes
  for each row when (current_user = 'authenticated')
  execute function quotes.client_write();

-- End bootstrap window (added by build-baseline.mjs):
reset levyam.bootstrap;
