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
