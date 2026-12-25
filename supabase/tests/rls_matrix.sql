-- =====================================================================
--  Lev Yam platform — H1: RLS regression suite (per-role can/can't matrix)
--
--  Run against the LOCAL stack: psql "postgresql://postgres:postgres@127.0.0.1:54322/postgres" -1 -f
--  (or paste-run the WHOLE file in the staging SQL editor during a staging sign-off; never prod).
--  Everything happens inside one transaction that always ROLLS BACK —
--  test users, seed rows, and any writes vanish.
--
--  Fail-fast: the first failed assertion raises 'FAIL: <label>' and aborts
--  (the rollback still discards everything). Success ends with
--  'RLS MATRIX: ALL ASSERTIONS PASSED' in the messages panel.
--
--  If a run ends WITHOUT that message (partial paste, dropped session),
--  run `rollback;` manually. The test users are inert even if they were
--  ever to persist: random unknown password, unconfirmed email on an
--  unreceivable .test domain, banned forever.
--
--  Extend this file whenever a schema gains a table/policy — the audit's
--  rule (platform-hardening.md H1): nothing widens access silently.
-- =====================================================================
begin;

-- ---------------------------------------------------------------------
--  Helpers (pg_temp: session-local, gone after the rollback)
-- ---------------------------------------------------------------------
-- Impersonate a signed-in user: RLS sees role `authenticated` and
-- auth.uid() = the given id (read from request.jwt.claims).
create function pg_temp.become(uid uuid) returns void language plpgsql as $$
begin
  reset role;
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  set local role authenticated;
end $$;

create function pg_temp.become_anon() returns void language plpgsql as $$
begin
  reset role;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
end $$;

-- Set a resolvable auth.uid() WITHOUT switching role — for the as-postgres phases
-- (seed + functional auto-repost) where a finance row's created_by defaults to
-- auth.uid() but we must stay postgres (bypass RLS / call internal post_day).
-- Unlike become(), this leaves `role` untouched. Uses the test owner.
create function pg_temp.seed_actor() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', 'aaaaaaaa-0000-0000-0000-000000000001', 'role', 'authenticated')::text, true);
end $$;

-- SELECT must return exactly `expected` rows.
create function pg_temp.assert_rows(label text, q text, expected bigint)
returns void language plpgsql as $$
declare n bigint;
begin
  execute 'select count(*) from (' || q || ') s' into n;
  if n is distinct from expected then
    raise exception 'FAIL: % — expected % row(s), got %', label, expected, n;
  end if;
  raise notice 'ok: %', label;
end $$;

-- Statement must be DENIED by the privilege/RLS layer (SQLSTATE 42501:
-- column/table grant missing, or an insert failing a with-check policy).
create function pg_temp.assert_denied(label text, stmt text)
returns void language plpgsql as $$
declare ok boolean := false;
begin
  begin
    execute stmt;
  exception
    when insufficient_privilege then ok := true;
  end;
  if not ok then
    raise exception 'FAIL: % — expected 42501 privilege/RLS denial', label;
  end if;
  raise notice 'ok: %', label;
end $$;

-- Statement must raise the SPECIFIC guard error: SQLSTATE P0001 (every guard
-- in this repo is a plain `raise exception`) with `fragment` in the message.
-- Pinning both keeps the assertion from passing vacuously when the statement
-- fails for an unrelated reason (renamed column, dropped seed row, typo) —
-- any non-P0001 error propagates raw, which is the fail-loud we want.
create function pg_temp.assert_raises(label text, stmt text, fragment text)
returns void language plpgsql as $$
declare ok boolean := false; msg text;
begin
  begin
    execute stmt;
  exception
    when raise_exception then
      get stacked diagnostics msg = message_text;
      if position(fragment in msg) > 0 then
        ok := true;
      else
        raise exception 'FAIL: % — guard raised, but message lacks "%": %',
          label, fragment, msg;
      end if;
  end;
  if not ok then
    raise exception 'FAIL: % — expected the guard to raise', label;
  end if;
  raise notice 'ok: %', label;
end $$;

-- UPDATE/DELETE must silently affect ZERO rows (RLS hides the targets —
-- PostgREST reports 204 in this case, the classic silent-noop trap).
create function pg_temp.assert_noop(label text, stmt text)
returns void language plpgsql as $$
declare n bigint;
begin
  execute stmt;
  get diagnostics n = row_count;
  if n <> 0 then
    raise exception 'FAIL: % — expected 0 affected rows, got %', label, n;
  end if;
  raise notice 'ok: %', label;
end $$;

-- Statement must simply succeed.
create function pg_temp.assert_ok(label text, stmt text)
returns void language plpgsql as $$
begin
  execute stmt;
  raise notice 'ok: %', label;
end $$;

-- A numeric expression must equal `expected` (functional assertions).
create function pg_temp.assert_num(label text, got numeric, expected numeric)
returns void language plpgsql as $$
begin
  if got is distinct from expected then
    raise exception 'FAIL: % — expected %, got %', label, expected, got;
  end if;
  raise notice 'ok: %', label;
end $$;

-- Statement must be rejected by a FOREIGN KEY (SQLSTATE 23503) — the taxonomy
-- FKs added in 54_finance_categories.sql, which enforce both "this category
-- exists" and "it belongs to this kind". Pinned to 23503 like assert_raises
-- pins P0001, so an unrelated failure can never pass the assertion.
create function pg_temp.assert_fk_denied(label text, stmt text)
returns void language plpgsql as $$
declare ok boolean := false;
begin
  begin
    execute stmt;
  exception when foreign_key_violation then ok := true;
  end;
  if not ok then
    raise exception 'FAIL: % — expected a foreign-key violation', label;
  end if;
  raise notice 'ok: %', label;
end $$;

-- Statement must be rejected by a CHECK constraint (SQLSTATE 23514) — the
-- transfer invariants in 57_finance_transfers.sql. Pinned to 23514 for the same
-- reason assert_fk_denied pins 23503: an unrelated failure must never pass.
create function pg_temp.assert_check_denied(label text, stmt text)
returns void language plpgsql as $$
declare ok boolean := false;
begin
  begin
    execute stmt;
  exception when check_violation then ok := true;
  end;
  if not ok then
    raise exception 'FAIL: % — expected a check-constraint violation', label;
  end if;
  raise notice 'ok: %', label;
end $$;

-- Mark contracts signed with no signature behind them, for a test about something else (as postgres):
-- the lockdown (73) refuses it, and has its own section. A real signing goes through sign_contract.
create function pg_temp.sign_by_hand(variadic quote_ids uuid[]) returns void language plpgsql as $$
begin
  alter table quotes.contracts disable trigger quotes_contracts_signed_has_record;
  update quotes.contracts set status = 'signed' where quote_id = any (quote_ids);
  alter table quotes.contracts enable trigger quotes_contracts_signed_has_record;
end $$;

-- The shared "locked-out" baseline — what an identity with ZERO module grants
-- must (not) see. Runs under whatever identity become()/become_anon() set last.
create function pg_temp.assert_locked_out(prefix text)
returns void language plpgsql as $fn$
begin
  perform pg_temp.assert_rows(prefix || ': my_permissions() is empty',
    $q$ select unnest(core.my_permissions()) $q$, 0);
  perform pg_temp.assert_rows(prefix || ': pos tables hidden',
    $q$ select 1 from pos.pos_tables where id like 'rls-test%' $q$, 0);
  perform pg_temp.assert_rows(prefix || ': finance.entries hidden',
    $q$ select 1 from finance.entries where note like 'rls-test%' $q$, 0);
  perform pg_temp.assert_rows(prefix || ': quotes hidden',
    $q$ select 1 from quotes.quotes where customer_name like 'rls-test%' $q$, 0);
  perform pg_temp.assert_rows(prefix || ': sees only the public event',
    $q$ select 1 from events.events where title like 'rls-test%' $q$, 1);
  perform pg_temp.assert_denied(prefix || ': cannot read v_sales_daily (grant revoked)',
    $q$ select 1 from pos.v_sales_daily limit 1 $q$);
end $fn$;

-- ---------------------------------------------------------------------
--  Test identities — one per role + one with no roles. Fixed UUIDs so
--  failures are easy to read; rolled back with everything else.
-- ---------------------------------------------------------------------
-- Password = random unknown hash, banned forever: even a partial paste that never
-- reaches the rollback leaves nothing sign-in-able. The ban and the unknown hash
-- are what make that true — so the manager fixture can carry a *confirmed* email
-- (a fixed literal the admin_list_users assertions below compare against) while
-- the rest stay unconfirmed, covering both states without weakening any of it.
insert into auth.users (instance_id, id, aud, role, email,
                        encrypted_password, email_confirmed_at, banned_until,
                        created_at, updated_at)
select '00000000-0000-0000-0000-000000000000', uid::uuid, 'authenticated', 'authenticated',
       email, extensions.crypt(gen_random_uuid()::text, extensions.gen_salt('bf')),
       confirmed, 'infinity', now(), now()
from (values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'rls-test-owner@levyam.test',   null::timestamptz),
  ('aaaaaaaa-0000-0000-0000-000000000002', 'rls-test-manager@levyam.test', '2020-01-02 03:04:05+00'::timestamptz),
  ('aaaaaaaa-0000-0000-0000-000000000003', 'rls-test-staff@levyam.test',   null),
  ('aaaaaaaa-0000-0000-0000-000000000004', 'rls-test-viewer@levyam.test',  null),
  ('aaaaaaaa-0000-0000-0000-000000000005', 'rls-test-norole@levyam.test',  null)
) v(uid, email, confirmed);

insert into core.user_roles (user_id, role_id)
select v.uid::uuid, r.id
from (values ('aaaaaaaa-0000-0000-0000-000000000001', 'owner'),
             ('aaaaaaaa-0000-0000-0000-000000000002', 'manager'),
             ('aaaaaaaa-0000-0000-0000-000000000003', 'staff'),
             ('aaaaaaaa-0000-0000-0000-000000000004', 'viewer')) v(uid, rkey)
join core.roles r on r.key = v.rkey;

-- ---------------------------------------------------------------------
--  Seed rows (as postgres; RLS bypassed). Tagged so assertions count
--  only their own rows, never live data.
-- ---------------------------------------------------------------------
-- Seeds run as postgres, but give them a resolvable auth.uid() (the test owner)
-- so any finance row whose created_by defaults to auth.uid() gets a valid actor —
-- exactly like a real authenticated request. Without this, seeding a pos_expense
-- on an already-booked day fires the auto re-post (48), whose correction entry
-- would take created_by = auth.uid() = NULL and violate NOT NULL. (become()/
-- become_anon() override this per role test; reset role leaves the claim intact.)
select pg_temp.seed_actor();

-- finance: one manual entry + one module-derived entry (guard-protected)
select set_config('levyam.finance_posting', 'on', true);
insert into finance.entries (id, kind, category, amount, entry_date, note, created_by,
                             source_module, source_ref)
values ('bbbbbbbb-0000-0000-0000-000000000001', 'income', 'pos', 100, current_date,
        'rls-test derived', 'aaaaaaaa-0000-0000-0000-000000000001', 'pos', 'rls-test:pos');
select set_config('levyam.finance_posting', '', true);
insert into finance.entries (id, kind, category, amount, entry_date, note, created_by)
values ('bbbbbbbb-0000-0000-0000-000000000002', 'income', 'other', 50, current_date,
        'rls-test manual', 'aaaaaaaa-0000-0000-0000-000000000001');
-- 'events' is a quotes-OWNED category, so this row is written the only way such
-- a row is legitimately written: behind the posting GUC, exactly as
-- quotes.plan_money_for_quote() does it. Provenance alone is not enough and must
-- not be — source_module is client-writable (see the forging assertion below).
select set_config('levyam.finance_posting', 'on', true);
insert into finance.expected (id, direction, category, amount, note, source_module, source_ref)
values ('bbbbbbbb-0000-0000-0000-000000000003', 'in', 'events', 500, 'rls-test expected',
        'quotes', 'rls-test-quote:seed');
select set_config('levyam.finance_posting', '', true);
-- an archived category, to prove the guard blocks NEW money under it (54)
insert into finance.categories (kind, key, label_he, label_ar, active, sort)
values ('expense', 'rls_archived', 'בדיקה ארכיון', 'اختبار أرشيف', false, 995);

-- quotes: one quote + its SIGNED (immutable) contract
insert into quotes.quotes (id, quote_number, customer_name, created_by)
values ('cccccccc-0000-0000-0000-000000000001', 'RLS-TEST-1', 'rls-test customer',
        'aaaaaaaa-0000-0000-0000-000000000001');
insert into quotes.contracts (id, quote_id, contract_number, status, signed_date, signed_name, signed_at)
values ('cccccccc-0000-0000-0000-000000000002', 'cccccccc-0000-0000-0000-000000000001',
        'C-RLS-TEST-1', 'signed', current_date, 'rls-test signer', now());

-- events: one public + one internal. A public row must carry both languages
-- and a slug since 58_events_public.sql (events_public_bilingual).
insert into events.events (id, title, event_date, status, visibility,
                           slug, title_he, title_ar, summary_he, summary_ar, body_he, body_ar)
values ('dddddddd-0000-0000-0000-000000000001', 'rls-test public',   current_date, 'confirmed', 'public',
        'rls-test-public', 'בדיקה', 'اختبار', 'בדיקה', 'اختبار', 'בדיקה', 'اختبار'),
       ('dddddddd-0000-0000-0000-000000000002', 'rls-test internal', current_date, 'confirmed', 'internal',
        null, '', '', '', '', '', '');

-- 58_events_public: the live rule and the quote-name rule need their own rows.
-- Prefixed 'rls-evt' so the 'rls-test%' event counts above stay what they were.
--   …003 public, dated yesterday      → readable row, but off the live feed
--   …004 public, recurring every day  → on the feed, next date = today
--   …005 internal, projected by quotes (title = a customer name), fully
--        bilingual so only events_public_not_quote can refuse publishing it
insert into events.events (id, title, event_date, status, visibility,
                           slug, title_he, title_ar, summary_he, summary_ar, body_he, body_ar,
                           recur_weekdays, source_module, source_id)
values ('dddddddd-0000-0000-0000-000000000003', 'rls-evt past', current_date - 1, 'confirmed', 'public',
        'rls-evt-past', 'עבר', 'ماضي', 'עבר', 'ماضي', 'עבר', 'ماضي', null, null, null),
       ('dddddddd-0000-0000-0000-000000000004', 'rls-evt weekly', current_date - 30, 'confirmed', 'public',
        'rls-evt-weekly', 'שבועי', 'أسبوعي', 'שבועי', 'أسبوعي', 'שבועי', 'أسبوعي',
        array[0,1,2,3,4,5,6]::smallint[], null, null),
       ('dddddddd-0000-0000-0000-000000000005', 'rls-evt quote', current_date, 'confirmed', 'internal',
        'rls-evt-quote', 'לקוח', 'زبون', 'לקוח', 'زبون', 'לקוח', 'زبون',
        null, 'quotes', 'cccccccc-0000-0000-0000-00000000ffff'),
-- 59_events_landing: events.passed keeps a public item for 90 days after it
-- is over (…003 above, dated yesterday, is the one it shows) and nothing else:
--   …006 public, dated 100 days ago   → over the window, gone
--   …007 internal, dated yesterday    → never public, never shown
       ('dddddddd-0000-0000-0000-000000000006', 'rls-evt long-past', current_date - 100, 'confirmed', 'public',
        'rls-evt-long-past', 'מזמן', 'من زمان', 'מזמן', 'من زمان', 'מזמן', 'من زمان', null, null, null),
       ('dddddddd-0000-0000-0000-000000000007', 'rls-evt past-internal', current_date - 1, 'confirmed', 'internal',
        'rls-evt-past-internal', 'פנימי', 'داخلي', 'פנימי', 'داخلي', 'פנימי', 'داخلي', null, null, null);

-- pos: a live table, a paid bill + line, and one expense of each kind
insert into pos.pos_tables (id, num, name) values ('rls-test-t1', 999, 'rls-test');
insert into pos.pos_bills (id, table_num, name) values ('rls-test-b1', 999, 'rls-test');
insert into pos.pos_bill_items (bill_id, item_name, unit_price, qty)
values ('rls-test-b1', 'rls-test item', 10, 1);
-- explicit ids (overriding the identity seq, harmless — the whole tx rolls back)
-- so the set_expense_* RPC assertions can reference a row a caller can't SELECT.
insert into pos.pos_expenses (id, business_date, kind, amount, note) overriding system value
values (900001, current_date, 'food', 10, 'rls-test'), (900002, current_date, 'labor', 20, 'rls-test');

-- 47_pos_payments: one OPEN table with a payment, plus a payment whose bill is
-- already closed — so the "reopen before editing money" rule can be asserted
-- from both sides.
insert into pos.pos_tables (id, num, name, guests_adults, guests_children, pricing_mode, items)
values ('rls-test-tbl', 991, 'rls-test', 2, 0, 'a_la_carte', '[]'::jsonb);
insert into pos.pos_payments (id, bill_id, method, amount, taken_by) overriding system value
values (990001, 'rls-test-tbl',   'cash', 50, 'rls@test'),   -- bill still open
       (990002, 'rls-test-b1',    'cash', 30, 'rls@test');   -- bill already closed
-- an open table for the legacy (pre-split-payments) 2-arg close-path assertion
insert into pos.pos_tables (id, num, name, pricing_mode, guests_adults, items)
values ('rls-legacy-tbl', 995, 'rls-legacy', 'a_la_carte', 1, '[]'::jsonb);
-- a kitchen line already fired (49_pos_kitchen): sent 2, none done/served — used to
-- assert pos_mark_item now advances `done` ONE unit per tap and clamps to [served, sent].
insert into pos.pos_tables (id, num, name, pricing_mode, guests_adults, items)
values ('rls-kite-tbl', 996, 'rls-kite', 'a_la_carte', 1,
        jsonb_build_array(jsonb_build_object('id','k1','name','rls-test dish',
          'price',10,'qty',2,'sent',2,'done',0,'served',0)));

-- storage: one object in the private bucket, so the denial assertion below is
-- proven against an existing row (not vacuously true on an empty bucket)
insert into storage.buckets (id, name, public) values ('quotes-docs', 'quotes-docs', false)
on conflict (id) do nothing;
insert into storage.objects (bucket_id, name) values ('quotes-docs', 'rls-test/dummy.txt');

-- =====================================================================
--  ANON — the public surface is the events feed, nothing else
-- =====================================================================
select pg_temp.become_anon();
select pg_temp.assert_rows('anon sees ONLY the public event',
  $q$ select 1 from events.events where title like 'rls-test%' $q$, 1);
select pg_temp.assert_denied('anon cannot read events.notes (column grant)',
  $q$ select notes from events.events limit 1 $q$);
select pg_temp.assert_rows('anon reads the public feed view',
  $q$ select 1 from events.feed where title like 'rls-test%' $q$, 1);
select pg_temp.assert_denied('anon cannot read pos.pos_tables',
  $q$ select 1 from pos.pos_tables limit 1 $q$);
select pg_temp.assert_denied('anon cannot read pos.pos_bills',
  $q$ select 1 from pos.pos_bills limit 1 $q$);
select pg_temp.assert_denied('anon cannot read pos.v_sales_daily',
  $q$ select 1 from pos.v_sales_daily limit 1 $q$);
select pg_temp.assert_denied('anon cannot read finance.entries',
  $q$ select 1 from finance.entries limit 1 $q$);
select pg_temp.assert_denied('anon cannot read quotes.quotes',
  $q$ select 1 from quotes.quotes limit 1 $q$);

-- =====================================================================
--  58_events_public — the public "What's happening" surface
-- =====================================================================
-- anon: the feed is the live rule; the table's private columns stay closed
select pg_temp.assert_rows('anon: feed hides a public item whose date has passed',
  $q$ select 1 from events.feed where slug = 'rls-evt-past' $q$, 0);
select pg_temp.assert_rows('anon: feed shows a recurring item with next_date = today (Jerusalem)',
  $q$ select 1 from events.feed where slug = 'rls-evt-weekly'
       and next_date = (now() at time zone 'Asia/Jerusalem')::date $q$, 1);
select pg_temp.assert_rows('anon: feed reads the gallery column (column grant)',
  $q$ select image_paths from events.feed where slug = 'rls-test-public' $q$, 1);
select pg_temp.assert_rows('anon: feed reads the Arabic fields',
  $q$ select title_ar, summary_ar, body_ar from events.feed where slug = 'rls-test-public' $q$, 1);
select pg_temp.assert_rows('anon: never sees a quote-sourced event',
  $q$ select 1 from events.events where title like 'rls-evt quote' $q$, 0);
-- 59_events_landing: the two optional lines and the passed view
select pg_temp.assert_rows('anon: feed reads the optional audience/bring fields (column grant)',
  $q$ select audience_he, audience_ar, bring_he, bring_ar from events.feed where slug = 'rls-test-public' $q$, 1);
select pg_temp.assert_rows('60: the story link column is gone (no row can carry one)',
  $q$ select 1 from information_schema.columns
     where table_schema = 'events' and table_name = 'events' and column_name = 'story_slug' $q$, 0);
select pg_temp.assert_rows('anon: feed reads the cost/booking fields (60, column grant)',
  $q$ select cost_he, cost_ar, booking_required from events.feed where slug = 'rls-test-public' $q$, 1);
select pg_temp.assert_rows('anon: passed shows a public item that ended within 90 days',
  $q$ select 1 from events.passed where slug = 'rls-evt-past' and last_date = current_date - 1 $q$, 1);
select pg_temp.assert_rows('anon: passed hides an item that ended more than 90 days ago',
  $q$ select 1 from events.passed where slug = 'rls-evt-long-past' $q$, 0);
select pg_temp.assert_rows('anon: passed hides an internal item that ended yesterday',
  $q$ select 1 from events.passed where slug = 'rls-evt-past-internal' $q$, 0);
select pg_temp.assert_rows('anon: passed hides a live item and an open-ended recurring one',
  $q$ select 1 from events.passed where slug in ('rls-test-public', 'rls-evt-weekly') $q$, 0);
select pg_temp.assert_denied('anon cannot read events.notes through the passed view',
  $q$ select 1 from events.passed p join events.events e on e.id = p.id where e.notes = '' $q$);
select pg_temp.assert_denied('anon cannot read events.owner_id (column grant)',
  $q$ select owner_id from events.events limit 1 $q$);
select pg_temp.assert_denied('anon cannot read events.source_module (column grant)',
  $q$ select source_module from events.events limit 1 $q$);
select pg_temp.assert_denied('anon cannot create an event',
  $q$ insert into events.events (title, event_date, visibility) values ('rls-evt anon', current_date, 'internal') $q$);
select pg_temp.assert_denied('anon cannot upload to events-public',
  $q$ insert into storage.objects (bucket_id, name) values ('events-public', 'rls-evt/anon.jpg') $q$);

-- staff (events.view, no events.manage, no quotes.view)
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000003');
select pg_temp.assert_rows('staff: quote-sourced event hidden without quotes.view (customer name)',
  $q$ select 1 from events.events where title = 'rls-evt quote' $q$, 0);
select pg_temp.assert_rows('staff: still sees the direct internal event (events.view)',
  $q$ select 1 from events.events where title = 'rls-test internal' $q$, 1);
select pg_temp.assert_denied('staff: cannot create an event (no events.manage)',
  $q$ insert into events.events (title, event_date, visibility) values ('rls-evt staff', current_date, 'internal') $q$);
select pg_temp.assert_noop('staff: event update is a silent noop (no events.manage)',
  $q$ update events.events set notes = 'x' where title = 'rls-test internal' $q$);
select pg_temp.assert_denied('staff: cannot upload to events-public (no events.manage)',
  $q$ insert into storage.objects (bucket_id, name) values ('events-public', 'rls-evt/staff.jpg') $q$);

-- manager (events.manage + quotes.view)
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_rows('manager: next_date computed column matches the feed rule',
  $q$ select 1 from events.events e
     where e.slug = 'rls-evt-weekly'
       and events.next_date(e) = (now() at time zone 'Asia/Jerusalem')::date $q$, 1);
select pg_temp.assert_rows('manager: next_date is null for an item whose date passed',
  $q$ select 1 from events.events e where e.slug = 'rls-evt-past' and events.next_date(e) is null $q$, 1);
select pg_temp.assert_rows('manager: sees the quote-sourced event (quotes.view)',
  $q$ select 1 from events.events where title = 'rls-evt quote' $q$, 1);
select pg_temp.assert_ok('manager: can publish a bilingual dated event',
  $q$ insert into events.events (id, title, event_date, visibility, slug, title_he, title_ar,
       summary_he, summary_ar, body_he, body_ar)
     values ('dddddddd-0000-0000-0000-000000000009', 'rls-evt new', current_date + 7, 'public',
       'rls-evt-new', 'חדש', 'جديد', 'חדש', 'جديد', 'חדש', 'جديد') $q$);
select pg_temp.assert_check_denied('manager: public item without a body refused (60: the page is its own detail page)',
  $q$ insert into events.events (title, event_date, visibility, slug, title_he, title_ar,
       summary_he, summary_ar)
     values ('rls-evt nobody', current_date, 'public', 'rls-evt-nobody', 'סיפור', 'حكاية',
       'סיפור', 'حكاية') $q$);
select pg_temp.assert_check_denied('manager: public event without Arabic refused (invariant 5)',
  $q$ insert into events.events (title, event_date, visibility, slug, title_he,
       summary_he, body_he)
     values ('rls-evt he-only', current_date, 'public', 'rls-evt-he-only', 'רק עברית',
       'רק עברית', 'רק עברית') $q$);
select pg_temp.assert_check_denied('manager: public event without a slug refused',
  $q$ insert into events.events (title, event_date, visibility, title_he, title_ar,
       summary_he, summary_ar, body_he, body_ar)
     values ('rls-evt noslug', current_date, 'public', 'א', 'ا', 'א', 'ا', 'א', 'ا') $q$);
select pg_temp.assert_check_denied('manager: unconfirmed machine Arabic cannot be public (ADR 0055)',
  $q$ update events.events set ar_machine_translated = true where title = 'rls-evt new' $q$);
select pg_temp.assert_ok('manager: a machine-Arabic item can be saved as a draft',
  $q$ update events.events set visibility = 'internal', ar_machine_translated = true
     where title = 'rls-evt new' $q$);
select pg_temp.assert_ok('manager: confirming the Arabic lets it publish again',
  $q$ update events.events set visibility = 'public', ar_machine_translated = false
     where title = 'rls-evt new' $q$);
-- 59_events_landing: an optional line shown in one language only is refused on a public row
select pg_temp.assert_check_denied('manager: public item with audience in Hebrew only refused (invariant 5)',
  $q$ update events.events set audience_he = 'למשפחות' where title = 'rls-evt new' $q$);
select pg_temp.assert_check_denied('manager: public item with bring in Arabic only refused',
  $q$ update events.events set bring_ar = 'جيبوا مي' where title = 'rls-evt new' $q$);
select pg_temp.assert_ok('manager: optional lines in both languages are accepted',
  $q$ update events.events set audience_he = 'למשפחות', audience_ar = 'للعائلات',
       bring_he = 'מים וכובע', bring_ar = 'مي وطاقية' where title = 'rls-evt new' $q$);
-- 60_events_cost: the cost line is optional and bilingual the same way; the booking flag is free
select pg_temp.assert_check_denied('manager: public item with cost in Hebrew only refused',
  $q$ update events.events set cost_he = 'חינם' where title = 'rls-evt new' $q$);
select pg_temp.assert_ok('manager: cost in both languages plus the booking flag accepted',
  $q$ update events.events set cost_he = 'חינם', cost_ar = 'مجانًا', booking_required = true
       where title = 'rls-evt new' $q$);
select pg_temp.assert_ok('manager: a draft may hold one language of an optional line',
  $q$ update events.events set visibility = 'internal', bring_ar = '' where title = 'rls-evt new' $q$);
select pg_temp.assert_check_denied('manager: publishing that draft is refused until the Arabic is filled',
  $q$ update events.events set visibility = 'public' where title = 'rls-evt new' $q$);
select pg_temp.assert_ok('manager: filled in both, it publishes',
  $q$ update events.events set visibility = 'public', bring_ar = 'مي وطاقية' where title = 'rls-evt new' $q$);
select pg_temp.assert_check_denied('manager: cannot make a quote-sourced event public',
  $q$ update events.events set visibility = 'public' where title = 'rls-evt quote' $q$);
select pg_temp.assert_check_denied('manager: slug must be lower-case latin with hyphens',
  $q$ update events.events set slug = 'Bad Slug' where title = 'rls-evt new' $q$);
select pg_temp.assert_ok('manager: a gallery of well-formed photo paths under the row''s own id is accepted',
  $q$ update events.events set image_paths = array[
       'dddddddd-0000-0000-0000-000000000009/cover.jpg',
       'dddddddd-0000-0000-0000-000000000009/two.webp'] where title = 'rls-evt new' $q$);
select pg_temp.assert_check_denied('manager: a gallery photo cannot point outside the bucket layout',
  $q$ update events.events set image_paths = array[
       'dddddddd-0000-0000-0000-000000000009/cover.jpg', '../quotes-docs/x.jpg']
     where title = 'rls-evt new' $q$);
-- 59_events_landing: a path under ANOTHER row's id is refused (two rows can never share an object)
select pg_temp.assert_check_denied('manager: a gallery photo under another item''s id is refused',
  $q$ update events.events set image_paths = array[
       'dddddddd-0000-0000-0000-000000000004/cover.jpg'] where title = 'rls-evt new' $q$);
select pg_temp.assert_check_denied('manager: a gallery holds at most 8 photos',
  $q$ update events.events set image_paths = array(
       select 'dddddddd-0000-0000-0000-000000000009/p' || g || '.jpg' from generate_series(1, 9) g)
     where title = 'rls-evt new' $q$);
select pg_temp.assert_check_denied('manager: recurrence weekday outside 0-6 refused',
  $q$ update events.events set recur_weekdays = array[7]::smallint[] where title = 'rls-evt new' $q$);
select pg_temp.assert_ok('manager: can upload to events-public (events.manage)',
  $q$ insert into storage.objects (bucket_id, name) values ('events-public', 'rls-evt/manager.jpg') $q$);
select pg_temp.assert_rows('manager: reads quotes-docs by its own policy (quotes.contracts + quotes.view), not the events ones',
  $q$ select 1 from storage.objects where bucket_id = 'quotes-docs' $q$, 1);
select pg_temp.assert_denied('manager: cannot write into quotes-docs outside a quote''s signed-file path',
  $q$ insert into storage.objects (bucket_id, name) values ('quotes-docs', 'rls-evt/x.txt') $q$);
select pg_temp.assert_raises('manager: cannot detach an event from its quote (source guard)',
  $q$ update events.events set source_module = null, source_id = null where title = 'rls-evt quote' $q$,
  'מקור');
select pg_temp.assert_denied('manager: cannot create a quote-sourced event directly',
  $q$ insert into events.events (title, event_date, visibility, source_module, source_id)
     values ('rls-evt forged', current_date, 'internal', 'quotes', gen_random_uuid()) $q$);

-- a custom role with events.manage but NOT quotes.view (the gap the split
-- write policies close). Savepoint: the extra user/role must not change the
-- user counts asserted further down.
reset role;
savepoint evt_editor;
insert into auth.users (instance_id, id, aud, role, email, encrypted_password, banned_until,
                        created_at, updated_at)
values ('00000000-0000-0000-0000-000000000000', 'aaaaaaaa-0000-0000-0000-000000000006',
        'authenticated', 'authenticated', 'rls-test-evteditor@levyam.test',
        extensions.crypt(gen_random_uuid()::text, extensions.gen_salt('bf')), 'infinity', now(), now());
insert into core.roles (key, label_he, label_ar) values ('rls-evt-editor', 'בדיקה', 'اختبار');
insert into core.role_permissions (role_id, permission_id)
select r.id, p.id from core.roles r join core.permissions p on p.key in ('events.view', 'events.manage')
where r.key = 'rls-evt-editor';
insert into core.user_roles (user_id, role_id)
select 'aaaaaaaa-0000-0000-0000-000000000006', id from core.roles where key = 'rls-evt-editor';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000006');
select pg_temp.assert_rows('events-only editor: cannot read a quote-sourced event',
  $q$ select 1 from events.events where title = 'rls-evt quote' $q$, 0);
select pg_temp.assert_noop('events-only editor: cannot update a quote-sourced event',
  $q$ update events.events set notes = 'x' where title = 'rls-evt quote' $q$);
select pg_temp.assert_noop('events-only editor: cannot delete a quote-sourced event',
  $q$ delete from events.events where title = 'rls-evt quote' $q$);
select pg_temp.assert_rows('events-only editor: the calendar view hides the quote event too',
  $q$ select 1 from events.calendar where title = 'rls-evt quote' $q$, 0);
select pg_temp.assert_raises('events-only editor: cannot attach a direct event to a quote',
  $q$ update events.events set source_module = 'quotes', source_id = gen_random_uuid()
     where title = 'rls-evt new' $q$, 'מקור');
select pg_temp.assert_denied('events-only editor: an upsert cannot reach a quote row',
  $q$ insert into events.events (id, title, event_date, visibility)
     values ('dddddddd-0000-0000-0000-000000000005', 'x', current_date, 'internal')
     on conflict (id) do update set notes = 'x' $q$);
select pg_temp.assert_ok('events-only editor: still edits direct events',
  $q$ update events.events set notes = 'ok' where title = 'rls-evt new' $q$);
reset role;
rollback to savepoint evt_editor;
-- 61_events_module_label: the launcher tile says "יוזמות", like the public site
select pg_temp.assert_rows('61: the events module is labelled "יוזמות"',
  $q$ select 1 from core.modules where key = 'events' and label = 'יוזמות' $q$, 1);

-- =====================================================================
--  NO-ROLE authenticated user — catalog is readable, module data is not
-- =====================================================================
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000005');
select pg_temp.assert_locked_out('no-role');
select pg_temp.assert_rows('no-role: my_modules() is empty',
  $q$ select 1 from core.my_modules() $q$, 0);
select pg_temp.assert_rows('no-role: admin_list_users() returns nothing',
  $q$ select 1 from core.admin_list_users() $q$, 0);

-- =====================================================================
--  VIEWER — empty placeholder role (owner decision 2026-07-15): zero
--  grants until explicitly given some. Locked-out baseline + write denials.
-- =====================================================================
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000004');
select pg_temp.assert_locked_out('viewer');
select pg_temp.assert_denied('viewer: cannot insert a pos table',
  $q$ insert into pos.pos_tables (id, num) values ('rls-test-nope', 998) $q$);
select pg_temp.assert_noop('viewer: pos table update is a silent noop',
  $q$ update pos.pos_tables set name = 'x' where id = 'rls-test-t1' $q$);
select pg_temp.assert_raises('viewer: cannot mark a kitchen item (no pos.kitchen)',
  $q$ select pos.pos_mark_item('rls-kite-tbl', 'k1', true) $q$, 'pos.kitchen');
select pg_temp.assert_rows('viewer: menu hidden (no pos.view)',
  $q$ select 1 from pos.menu_items where id = 'hummus' $q$, 0);
select pg_temp.assert_rows('viewer: menu option groups hidden (no pos.view)',
  $q$ select 1 from pos.menu_option_groups where id = 'g_hummus_add' $q$, 0);
select pg_temp.assert_rows('viewer: raw pos_expenses hidden (needs pos.reports)',
  $q$ select 1 from pos.pos_expenses where note like 'rls-test%' $q$, 0);
select pg_temp.assert_rows('viewer: finance.expected hidden',
  $q$ select 1 from finance.expected where note like 'rls-test%' $q$, 0);

-- =====================================================================
--  STAFF — works the floor & kitchen, logs food costs; no money views
-- =====================================================================
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000003');
select pg_temp.assert_ok('staff: can edit a pos table (pos.order)',
  $q$ update pos.pos_tables set name = 'rls-test edited' where id = 'rls-test-t1' $q$);
select pg_temp.assert_rows('staff: raw pos_expenses hidden (needs pos.reports)',
  $q$ select 1 from pos.pos_expenses where note like 'rls-test%' $q$, 0);
select pg_temp.assert_ok('staff: can log a FOOD expense (pos.costs_food)',
  $q$ insert into pos.pos_expenses (business_date, kind, amount, note)
      values (current_date, 'food', 5, 'rls-test staff') $q$);
select pg_temp.assert_denied('staff: cannot log a LABOR expense (no pos.costs_labor)',
  $q$ insert into pos.pos_expenses (business_date, kind, amount, note)
      values (current_date, 'labor', 5, 'rls-test staff') $q$);
-- receipt/paid RPCs (46_pos_expenses_tracking): receipt gated to the kind's cost
-- perm, paid gated to pos.manage
select pg_temp.assert_ok('staff: can flag receipt on a FOOD expense (pos.costs_food)',
  $q$ select pos.set_expense_receipt(900001, true) $q$);
select pg_temp.assert_raises('staff: cannot flag receipt on a LABOR expense (no pos.costs_labor)',
  $q$ select pos.set_expense_receipt(900002, true) $q$, 'אין הרשאה');
select pg_temp.assert_raises('staff: cannot mark an expense paid (no pos.manage)',
  $q$ select pos.set_expense_paid(900001, current_date) $q$, 'pos.manage');
select pg_temp.assert_raises('staff: cannot edit an expense (no pos.manage)',
  $q$ select pos.set_expense(900001, 'x', 9) $q$, 'pos.manage');

-- payments + item voids (47_pos_payments): taking money is floor work,
-- correcting recorded money is not.
select pg_temp.assert_ok('staff: can record a payment on an OPEN bill (pos.order)',
  $q$ select pos.add_payment('rls-test-tbl', 'cash', 25, 'rls-test') $q$);
select pg_temp.assert_raises('staff: cannot add a payment to a CLOSED bill (off-books guard)',
  $q$ select pos.add_payment('rls-test-b1', 'cash', 25, null) $q$, 'החשבון סגור');
select pg_temp.assert_raises('staff: cannot edit a recorded payment (no pos.manage)',
  $q$ select pos.edit_payment(990001, 'cash', 60, null) $q$, 'pos.manage');
select pg_temp.assert_raises('staff: cannot void a recorded payment (no pos.manage)',
  $q$ select pos.void_payment(990001) $q$, 'pos.manage');
select pg_temp.assert_ok('staff: can void an item never sent to the kitchen (pos.order)',
  $q$ select pos.void_item('rls-test-tbl', 'rls-test item', 1, 10, false, 'mistake') $q$);
select pg_temp.assert_raises('staff: cannot void an item the kitchen already fired (needs pos.manage)',
  $q$ select pos.void_item('rls-test-tbl', 'rls-test item', 1, 10, true, 'burnt') $q$, 'pos.manage');
select pg_temp.assert_denied('staff: direct pos_payments SELECT denied (RPC-only path)',
  $q$ select 1 from pos.pos_payments where bill_id = 'rls-test-tbl' $q$);
-- 49_pos_kitchen: "mark ready" now moves ONE unit per tap and clamps to [served, sent]
select pg_temp.assert_ok('staff: can mark a kitchen item ready (pos.kitchen)',
  $q$ select pos.pos_mark_item('rls-kite-tbl', 'k1', true) $q$);
select pg_temp.assert_num('staff: one ready tap advances done by exactly one',
  (select (i->>'done')::int from pos.pos_tables t, jsonb_array_elements(t.items) i
   where t.id = 'rls-kite-tbl' and i->>'id' = 'k1'), 1);
select pg_temp.assert_ok('staff: second ready tap advances to sent',
  $q$ select pos.pos_mark_item('rls-kite-tbl', 'k1', true) $q$);
select pg_temp.assert_ok('staff: third ready tap is a clamped no-op',
  $q$ select pos.pos_mark_item('rls-kite-tbl', 'k1', true) $q$);
select pg_temp.assert_num('staff: done clamps at sent (2), never past it',
  (select (i->>'done')::int from pos.pos_tables t, jsonb_array_elements(t.items) i
   where t.id = 'rls-kite-tbl' and i->>'id' = 'k1'), 2);
select pg_temp.assert_ok('staff: undo steps one unit back',
  $q$ select pos.pos_mark_item('rls-kite-tbl', 'k1', false) $q$);
select pg_temp.assert_num('staff: one undo tap steps done back by exactly one',
  (select (i->>'done')::int from pos.pos_tables t, jsonb_array_elements(t.items) i
   where t.id = 'rls-kite-tbl' and i->>'id' = 'k1'), 1);
select pg_temp.assert_ok('staff: undo again toward served',
  $q$ select pos.pos_mark_item('rls-kite-tbl', 'k1', false) $q$);
select pg_temp.assert_ok('staff: undo below served is a clamped no-op',
  $q$ select pos.pos_mark_item('rls-kite-tbl', 'k1', false) $q$);
select pg_temp.assert_num('staff: done clamps at served (0), never negative',
  (select (i->>'done')::int from pos.pos_tables t, jsonb_array_elements(t.items) i
   where t.id = 'rls-kite-tbl' and i->>'id' = 'k1'), 0);
-- 51_pos_menu: the menu is readable by anyone who can see the POS (pos.view),
-- writable only with pos.menu (owner/manager)
select pg_temp.assert_rows('staff: can read the menu (pos.view)',
  $q$ select 1 from pos.menu_items where id = 'hummus' $q$, 1);
select pg_temp.assert_denied('staff: cannot add a menu category (no pos.menu)',
  $q$ insert into pos.menu_categories (id, name_he, name_ar) values ('rls-test-cat', 'x', 'x') $q$);
select pg_temp.assert_noop('staff: menu price edit is a silent noop (no pos.menu)',
  $q$ update pos.menu_items set price = 999 where id = 'hummus' $q$);
select pg_temp.assert_rows('staff: can read menu option groups (pos.view)',
  $q$ select 1 from pos.menu_option_groups where id = 'g_hummus_add' $q$, 1);
select pg_temp.assert_rows('staff: can read menu options (pos.view)',
  $q$ select 1 from pos.menu_options where id = 'o_hummus_egg' $q$, 1);
select pg_temp.assert_denied('staff: cannot add a menu option group (no pos.menu)',
  $q$ insert into pos.menu_option_groups (id, item_id, name_he, name_ar, kind) values ('rls-test-og','hummus','x','x','add') $q$);
select pg_temp.assert_noop('staff: menu option price edit is a silent noop (no pos.menu)',
  $q$ update pos.menu_options set price_delta = 999 where id = 'o_hummus_egg' $q$);
-- 51/53: the price-validation helpers are internal to pos_close_table (SECURITY DEFINER);
-- revoked from public so no role can call them directly (guards the money path).
select pg_temp.assert_denied('staff: pos.menu_price is internal — not directly callable',
  $q$ select pos.menu_price('החומוס של רמי') $q$);
select pg_temp.assert_denied('staff: pos.option_charge is internal — not directly callable',
  $q$ select pos.option_charge('o_hummus_egg', 1) $q$);
select pg_temp.assert_denied('staff: pos.assert_line_prices is internal — not directly callable',
  $q$ select pos.assert_line_prices('[]'::jsonb) $q$);
select pg_temp.assert_raises('staff: cannot post the day to finance (no pos.manage)',
  $q$ select pos.close_day(current_date) $q$, 'pos.manage');
select pg_temp.assert_denied('staff: pos.post_day is internal — not callable by any role',
  $q$ select pos.post_day(current_date) $q$);
select pg_temp.assert_raises('staff: cannot read day posting status (needs pos.reports)',
  $q$ select pos.day_status(current_date) $q$, 'pos.reports');
select pg_temp.assert_denied('staff: pos.day_is_posted is internal — not callable',
  $q$ select pos.day_is_posted(current_date) $q$);
-- 55_finance_reconciliation: the drift report is definer-rights (it must read POS
-- tables a finance reader may not see), so its ONLY gate is the explicit
-- permission check inside it — assert it actually fires.
select pg_temp.assert_raises('staff: finance.reconciliation denied (no finance.view)',
  $q$ select finance.reconciliation() $q$, 'permission denied');
select pg_temp.assert_raises('staff: finance.reconciliation_counts denied (no finance.view)',
  $q$ select finance.reconciliation_counts() $q$, 'permission denied');
select pg_temp.assert_denied('staff: pos.day_expected_legs is internal — not callable',
  $q$ select * from pos.day_expected_legs(current_date) $q$);
-- 56_finance_override (PR C): the owner override is the ONE key that can move a
-- module-posted number, so every entry point to it is asserted shut here.
select pg_temp.assert_raises('staff: finance.post_correction denied (no finance.override)',
  $q$ select finance.post_correction(
        (select id from finance.entries limit 1), 1, 'x') $q$, 'permission denied');
select pg_temp.assert_raises('staff: finance.correction_preview denied (no finance.override)',
  $q$ select finance.correction_preview((select id from finance.entries limit 1)) $q$,
  'permission denied');
select pg_temp.assert_denied('staff: finance.correction_target is internal — not callable',
  $q$ select * from finance.correction_target((select id from finance.entries limit 1)) $q$);
select pg_temp.assert_denied('staff: pos.day_is_pinned is internal — not callable',
  $q$ select pos.day_is_pinned(current_date) $q$);
select pg_temp.assert_rows('staff: pos.day_pins hidden (no pos.reports, no finance.view)',
  $q$ select 1 from pos.day_pins $q$, 0);
select pg_temp.assert_denied('staff: cannot freeze a day',
  $q$ insert into pos.day_pins (business_date, reason) values ('2099-09-09','x') $q$);
select pg_temp.assert_rows('staff: finance.entries hidden',
  $q$ select 1 from finance.entries where note like 'rls-test%' $q$, 0);
select pg_temp.assert_rows('staff: finance.transfers hidden (no finance.view)',
  $q$ select 1 from finance.transfers $q$, 0);
select pg_temp.assert_denied('staff: cannot record a transfer',
  $q$ insert into finance.transfers (amount, from_method, to_method)
      values (10, 'cash', 'bank') $q$);
select pg_temp.assert_rows('staff: finance.expected hidden',
  $q$ select 1 from finance.expected where note like 'rls-test%' $q$, 0);
select pg_temp.assert_rows('staff: quotes hidden',
  $q$ select 1 from quotes.quotes where customer_name like 'rls-test%' $q$, 0);
select pg_temp.assert_rows('staff: owner_secrets returns zero rows',
  $q$ select 1 from quotes.owner_secrets $q$, 0);
select pg_temp.assert_rows('staff: sees both events (events.view)',
  $q$ select 1 from events.events where title like 'rls-test%' $q$, 2);
select pg_temp.assert_denied('staff: cannot read v_sales_daily (grant revoked)',
  $q$ select 1 from pos.v_sales_daily limit 1 $q$);
select pg_temp.assert_denied('staff: cannot write core catalog (roles)',
  $q$ insert into core.roles (key, label_he) values ('rls-test-role', 'nope') $q$);
select pg_temp.assert_raises('staff: cannot draw a quote number (quotes.manage check)',
  $q$ select quotes.next_quote_number() $q$, 'quotes.manage');
select pg_temp.assert_rows('staff: quotes-docs storage objects unreachable (no quotes.contracts)',
  $q$ select 1 from storage.objects where bucket_id = 'quotes-docs' $q$, 0);

-- =====================================================================
--  MANAGER — money yes, identity governance no
-- =====================================================================
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_rows('manager: sees finance.entries',
  $q$ select 1 from finance.entries where note like 'rls-test%' $q$, 2);
-- 51_pos_menu: managers hold pos.menu — they may edit the menu
select pg_temp.assert_ok('manager: can add a menu category (pos.menu)',
  $q$ insert into pos.menu_categories (id, name_he, name_ar, sort) values ('rls-test-cat', 'בדיקה', 'اختبار', 999) $q$);
select pg_temp.assert_ok('manager: can edit a menu item price (pos.menu)',
  $q$ update pos.menu_items set price = 34 where id = 'hummus' $q$);
select pg_temp.assert_ok('manager: can add a menu option group (pos.menu)',
  $q$ insert into pos.menu_option_groups (id, item_id, name_he, name_ar, kind, min_sel, max_sel, included, sort)
      values ('rls-test-og','hummus','בדיקה','اختبار','add',0,1,0,999) $q$);
select pg_temp.assert_ok('manager: can add a menu option (pos.menu)',
  $q$ insert into pos.menu_options (id, group_id, name_he, name_ar, price_delta, sort)
      values ('rls-test-o','rls-test-og','בדיקה','اختبار',7,10) $q$);
select pg_temp.assert_ok('manager: can edit a menu option price (pos.menu)',
  $q$ update pos.menu_options set price_delta = 6 where id = 'o_hummus_egg' $q$);
select pg_temp.assert_ok('manager: can edit a MANUAL finance entry',
  $q$ update finance.entries set amount = 51
      where id = 'bbbbbbbb-0000-0000-0000-000000000002' $q$);
select pg_temp.assert_raises('manager: DERIVED finance entry rejects UPDATE (guard)',
  $q$ update finance.entries set amount = 999
      where id = 'bbbbbbbb-0000-0000-0000-000000000001' $q$, 'אינו ניתן לעריכה או מחיקה');
select pg_temp.assert_raises('manager: DERIVED finance entry rejects DELETE (guard)',
  $q$ delete from finance.entries
      where id = 'bbbbbbbb-0000-0000-0000-000000000001' $q$, 'אינו ניתן לעריכה או מחיקה');
-- 54_finance_categories: the taxonomy reads with finance.view but writes need
-- finance.categories (owner-only) — a manager has the first and not the second.
select pg_temp.assert_rows('manager: sees the category taxonomy (finance.view)',
  $q$ select 1 from finance.categories where kind = 'expense' and key = 'rent' $q$, 1);
select pg_temp.assert_denied('manager: cannot add a category (no finance.categories)',
  $q$ insert into finance.categories (kind, key, label_he, label_ar)
      values ('expense','rls_test_cat','בדיקה','اختبار') $q$);
select pg_temp.assert_noop('manager: cannot rename a category (RLS hides the row)',
  $q$ update finance.categories set label_he = 'שינוי' where kind = 'expense' and key = 'rent' $q$);
-- the one-writer rule is now DATA: the guard resolves owned_by_module per row
select pg_temp.assert_raises('manager: MODULE-OWNED category still rejects a manual entry',
  $q$ insert into finance.entries (kind, category, amount, entry_date, note)
      values ('income','pos', 5, current_date, 'rls-test cat') $q$, 'נרשמת אוטומטית');
select pg_temp.assert_fk_denied('manager: unknown category rejected by the taxonomy FK',
  $q$ insert into finance.entries (kind, category, amount, entry_date, note)
      values ('expense','no_such_category', 5, current_date, 'rls-test cat') $q$);
select pg_temp.assert_fk_denied('manager: category from the OTHER kind rejected (composite FK)',
  $q$ insert into finance.entries (kind, category, amount, entry_date, note)
      values ('income','rent', 5, current_date, 'rls-test cat') $q$);
select pg_temp.assert_fk_denied('manager: expected row with a direction/category mismatch rejected',
  $q$ insert into finance.expected (direction, category, amount, note)
      values ('in','rent', 5, 'rls-test cat') $q$);
-- archived is a DB rule too, not merely a hidden option in the picker
select pg_temp.assert_raises('manager: ARCHIVED category rejects a new entry',
  $q$ insert into finance.entries (kind, category, amount, entry_date, note)
      values ('expense','rls_archived', 5, current_date, 'rls-test cat') $q$, 'בארכיון');
-- ...and on the PLAN side, or the rule is only half a rule: an expectation
-- filed under an archived category posts an entry under it on fulfilment,
-- because record_payment() runs behind the posting GUC and the entries guard
-- above never sees it
select pg_temp.assert_raises('manager: ARCHIVED category rejects a new expectation',
  $q$ insert into finance.expected (direction, category, amount, note)
      values ('out','rls_archived', 5, 'rls-test cat') $q$, 'בארכיון');
select pg_temp.assert_raises('manager: MODULE-OWNED category rejects a hand-written expectation',
  $q$ insert into finance.expected (direction, category, amount, note)
      values ('in','events', 5, 'rls-test cat') $q$, 'מודול');
-- ...and CLAIMING to be the module does not help. `grant insert on
-- finance.expected` covers every column, so source_module is client-writable:
-- an earlier revision of expected_guard() keyed its carve-out on that column,
-- which let any finance.manage holder forge provenance, file money under a
-- derived-only category, charge another module's drift badge and forge its
-- "open the source" link. Only the posting GUC may open that door.
select pg_temp.assert_raises('manager: ...and cannot get in by FORGING source_module',
  $q$ insert into finance.expected (direction, category, amount, note, source_module, source_ref)
      values ('in','events', 5, 'rls-test cat', 'quotes', 'rls-test-quote:forged') $q$, 'מודול');
select pg_temp.assert_rows('manager: the forged expectation really was not written',
  $q$ select 1 from finance.expected where source_ref = 'rls-test-quote:forged' $q$, 0);
-- Provenance on the PLAN side is module-written only, or record_payment() will
-- launder a forged tag into the ledger: it copies the expectation's own
-- source_module into the entry it posts, behind the GUC. 'override' is the
-- sharpest case — PR C mints it for OWNER-only corrections, so a manager
-- reaching it would put a row badged "תיקון בעלים" in the books with their own
-- note, and correction_target() then throws on that row (it casts
-- split_part('expected:<uuid>', ':', 2) to date), so even the owner cannot
-- repair it. `grant insert on finance.expected` covers every column, so this
-- has to be a guard, not a grant.
select pg_temp.assert_raises('manager: cannot create an expectation carrying PROVENANCE',
  $q$ insert into finance.expected (direction, category, amount, note, source_module, source_ref)
      values ('in','bookings', 5000, 'rls-test forge', 'override', 'x') $q$, 'מודול');
select pg_temp.assert_rows('manager: ...so no override-badged row can be laundered in',
  $q$ select 1 from finance.expected where note = 'rls-test forge' $q$, 0);
-- own fixtures, so these do not depend on a row created further down the file
insert into finance.expected (id, direction, category, amount, note)
values ('bbbbbbbb-0000-0000-0000-0000000000fe', 'in', 'bookings', 300, 'rls-test provenance');
insert into finance.expected (direction, category, amount, note)
values ('in', 'bookings', 50, 'rls-test provenance-free');
select pg_temp.assert_raises('manager: cannot re-tag an existing expectation either',
  $q$ update finance.expected set source_module = 'override'
      where id = 'bbbbbbbb-0000-0000-0000-0000000000fe' $q$, 'מקור');
-- and the amount amplifier: record_payment posts with non-null provenance, where
-- finance_entries_amount_check permits negatives (module reversals need that) —
-- so an unvalidated p_amount was the one client path to a negative entry
select pg_temp.assert_raises('manager: record_payment refuses a NEGATIVE amount',
  $q$ select finance.record_payment('bbbbbbbb-0000-0000-0000-0000000000fe'::uuid,
        -5000, 'cash', current_date, 'rls-test negative') $q$, 'חיובי');
select pg_temp.assert_raises('manager: ...and refuses zero',
  $q$ select finance.record_payment('bbbbbbbb-0000-0000-0000-0000000000fe'::uuid,
        0, 'cash', current_date, 'rls-test zero') $q$, 'חיובי');
delete from finance.expected where id = 'bbbbbbbb-0000-0000-0000-0000000000fe';
-- DELETE erases provenance as effectively as re-tagging it, and it is what
-- entries_guard() blocks on the ledger side. Deleting a quotes-planned deposit
-- would destroy the module's record of money owed AND silently clear that
-- expectation's overdue drift item, so the books would stop reporting a real
-- problem. Cancelling is the supported retirement (status='cancelled').
select pg_temp.assert_raises('manager: cannot DELETE a module-planned expectation',
  $q$ delete from finance.expected
      where id = 'bbbbbbbb-0000-0000-0000-000000000003' $q$, 'למחיקה');
select pg_temp.assert_rows('manager: ...and the module expectation is still there',
  $q$ select 1 from finance.expected
      where id = 'bbbbbbbb-0000-0000-0000-000000000003' $q$, 1);
select pg_temp.assert_ok('manager: but CAN cancel it, which is the supported path',
  $q$ update finance.expected set status = 'cancelled'
      where id = 'bbbbbbbb-0000-0000-0000-000000000003' $q$);
update finance.expected set status = 'open'
 where id = 'bbbbbbbb-0000-0000-0000-000000000003';

-- ── H6: a module-sourced expectation is MODULE-owned (2026-08-12) ──────
-- Before this, any finance.manage holder could rewrite amount / due_date /
-- reason / note / event_id / fulfilled_by on a QUOTES-planned expectation as
-- long as they left the category alone — breaking the pairing with the signed
-- quote, and (via fulfilled_by) pointing it at an arbitrary entry.
select pg_temp.assert_raises('manager: cannot change a module expectation''s AMOUNT',
  $q$ update finance.expected set amount = 999
      where id = 'bbbbbbbb-0000-0000-0000-000000000003' $q$, 'רק את הסטטוס');
select pg_temp.assert_raises('manager: ...nor its DUE DATE',
  $q$ update finance.expected set due_date = current_date + 90
      where id = 'bbbbbbbb-0000-0000-0000-000000000003' $q$, 'רק את הסטטוס');
select pg_temp.assert_raises('manager: ...nor its REASON/NOTE',
  $q$ update finance.expected set reason = 'hijacked', note = 'x'
      where id = 'bbbbbbbb-0000-0000-0000-000000000003' $q$, 'רק את הסטטוס');
select pg_temp.assert_raises('manager: ...nor point fulfilled_by at an arbitrary entry',
  $q$ update finance.expected set fulfilled_by = 'bbbbbbbb-0000-0000-0000-00000000000e'
      where id = 'bbbbbbbb-0000-0000-0000-000000000003' $q$, 'רק את הסטטוס');
select pg_temp.assert_raises('manager: ...nor hand-set paid_amount to fake a payment',
  $q$ update finance.expected set paid_amount = 500
      where id = 'bbbbbbbb-0000-0000-0000-000000000003' $q$, 'רק את הסטטוס');
-- source_ref is the quotes↔expectation PAIRING KEY, and the first version of
-- this guard (a deny-list of ten named columns) left it editable. Repointing it
-- detaches the expectation from its signed quote, redirects every UI source
-- link, and makes plan_money_for_quote silently decline to plan the real one.
-- The guard is now an allow-list, so this and every future column are covered.
select pg_temp.assert_raises('manager: ...nor REPOINT source_ref at another quote',
  $q$ update finance.expected set source_ref = 'rls-test-other-quote:deposit'
      where id = 'bbbbbbbb-0000-0000-0000-000000000003' $q$, 'רק את הסטטוס');
select pg_temp.assert_raises('manager: ...nor backdate created_at',
  $q$ update finance.expected set created_at = now() - interval '5 years'
      where id = 'bbbbbbbb-0000-0000-0000-000000000003' $q$, 'רק את הסטטוס');
select pg_temp.assert_rows('manager: the module expectation is untouched after all of that',
  $q$ select 1 from finance.expected
      where id = 'bbbbbbbb-0000-0000-0000-000000000003'
        and amount = 500 and paid_amount = 0 and reason <> 'hijacked' $q$, 1);
-- a hand-created expectation carries no provenance and stays freely deletable
select pg_temp.assert_ok('manager: a hand-created expectation is still deletable',
  $q$ delete from finance.expected where note = 'rls-test provenance-free' $q$);
-- expected_guard() cannot read new.kind (GENERATED STORED columns are computed
-- AFTER before-row triggers), so it re-derives direction→kind. If that copy ever
-- diverges from the column's own expression, the guard looks up a (kind, key)
-- pair that matches no category, takes the "not found" path and fails OPEN —
-- silently, while the composite FK still passes on the real kind. Pin them.
insert into finance.expected (direction, category, amount, note)
values ('in','bookings', 1, 'rls-test kindmap'), ('out','suppliers', 1, 'rls-test kindmap');
select pg_temp.assert_rows('the generated kind matches the mapping expected_guard() derives',
  $q$ select 1 from finance.expected
      where note = 'rls-test kindmap'
        and kind = case direction when 'in' then 'income' else 'expense' end $q$, 2);
delete from finance.expected where note = 'rls-test kindmap';
-- the UPDATE carve-out: an edit that leaves the category where it is skips the
-- check entirely, so a row under a category archived later stays editable
-- (archiving must not freeze history); MOVING one into an archived category is
-- still refused
insert into finance.expected (direction, category, amount, note)
values ('out','maintenance', 7, 'rls-test archive-edit');
select pg_temp.assert_ok('manager: editing an expectation without moving its category is fine',
  $q$ update finance.expected set amount = 8 where note = 'rls-test archive-edit' $q$);
select pg_temp.assert_raises('manager: ...but it cannot be MOVED into an archived category',
  $q$ update finance.expected set category = 'rls_archived'
      where note = 'rls-test archive-edit' $q$, 'בארכיון');
delete from finance.expected where note = 'rls-test archive-edit';
-- record_payment() UPDATEs finance.expected AFTER it has reset the posting GUC,
-- so the new guard DOES see that write. It falls through the carve-out above
-- (status changes, category does not) — asserted rather than reasoned about,
-- because a guard that quietly broke fulfilment would break the money path.
insert into finance.expected (id, direction, category, amount, note)
values ('bbbbbbbb-0000-0000-0000-00000000000f', 'out', 'suppliers', 120, 'rls-test fulfil');
select pg_temp.assert_ok('manager: record_payment can still fulfil an expectation',
  $q$ select finance.record_payment('bbbbbbbb-0000-0000-0000-00000000000f'::uuid,
        null, 'cash', current_date, 'rls-test fulfilled') $q$);
select pg_temp.assert_rows('manager: ...and the expectation is closed against its entry',
  $q$ select 1 from finance.expected e join finance.entries n on n.id = e.fulfilled_by
      where e.id = 'bbbbbbbb-0000-0000-0000-00000000000f'
        and e.status = 'fulfilled' and n.category = 'suppliers' and n.amount = 120 $q$, 1);
-- manager holds finance.view → the report runs and is well-formed
select pg_temp.assert_rows('manager: finance.reconciliation returns a report',
  $q$ select 1 where (finance.reconciliation() ? 'items')
                 and (finance.reconciliation() ? 'count') $q$, 1);
-- count is the ACTIONABLE count, not items length: pinned days (severity 'low')
-- are listed but must never light a badge. Assert the contract that actually
-- holds, or a pin would make this pass only by luck.
select pg_temp.assert_rows('manager: counts.finance = the non-low item count',
  $q$ select 1 where (finance.reconciliation_counts()->>'finance')::int
                     = (select count(*)
                        from jsonb_array_elements(finance.reconciliation()->'items') x
                        where x->>'severity' <> 'low') $q$, 1);
select pg_temp.assert_rows('manager: reconciliation.count agrees with counts.finance',
  $q$ select 1 where (finance.reconciliation()->>'count')::int
                     = (finance.reconciliation_counts()->>'finance')::int $q$, 1);
-- manager has pos.reports (so a pin is visible to them) but NOT finance.override
select pg_temp.assert_ok('manager: CAN read pos.day_pins (pos.reports)',
  $q$ select 1 from pos.day_pins $q$);
select pg_temp.assert_denied('manager: cannot freeze a day (no finance.override)',
  $q$ insert into pos.day_pins (business_date, reason) values ('2099-09-09','x') $q$);
select pg_temp.assert_raises('manager: cannot post an owner correction',
  $q$ select finance.post_correction(
        (select id from finance.entries where source_module = 'pos' limit 1), 1, 'x') $q$,
  'permission denied');
-- 57_finance_transfers (PR D): a transfer is ordinary money handling, gated by
-- the same finance.view/manage pair as entries — no new permission.
select pg_temp.assert_ok('manager: can record a cash -> bank transfer',
  $q$ insert into finance.transfers (amount, from_method, to_method, note)
      values (2000, 'cash', 'bank', 'rls-test transfer') $q$);
select pg_temp.assert_rows('manager: and can read it back',
  $q$ select 1 from finance.transfers where note = 'rls-test transfer' $q$, 1);
select pg_temp.assert_check_denied('manager: a transfer to the SAME pocket is rejected',
  $q$ insert into finance.transfers (amount, from_method, to_method)
      values (50, 'cash', 'cash') $q$);
select pg_temp.assert_check_denied('manager: an unknown payment method is rejected',
  $q$ insert into finance.transfers (amount, from_method, to_method)
      values (50, 'cash', 'crypto') $q$);
select pg_temp.assert_check_denied('manager: a non-positive transfer is rejected',
  $q$ insert into finance.transfers (amount, from_method, to_method)
      values (0, 'cash', 'bank') $q$);
select pg_temp.assert_denied('manager: cannot forge a transfer''s author (column grant)',
  $q$ update finance.transfers set created_by = '00000000-0000-0000-0000-000000000009'
      where note = 'rls-test transfer' $q$);
-- THE invariant this table exists for: a transfer is neither income nor
-- expense, so nothing that sums either may see it. If a later change ever
-- routes transfers into finance.entries, this fails loudly.
select pg_temp.assert_rows('manager: a transfer creates NO finance.entries row',
  $q$ select 1 from finance.entries where note = 'rls-test transfer' $q$, 0);
select pg_temp.assert_num('manager: and it does not move the P&L',
  (select (finance.report(current_date - 1, current_date + 1)->>'income_total')::numeric
   + (finance.report(current_date - 1, current_date + 1)->>'expense_total')::numeric
   - (select coalesce(sum(amount), 0) from finance.entries
      where entry_date between current_date - 1 and current_date + 1)), 0);
select pg_temp.assert_denied('manager: pos.day_expected_legs is internal — not callable',
  $q$ select * from pos.day_expected_legs(current_date) $q$);
select pg_temp.assert_rows('manager: sees raw pos_expenses (pos.reports)',
  $q$ select 1 from pos.pos_expenses where note = 'rls-test' $q$, 2);
-- receipt/paid RPCs: manage may flag either kind and mark/clear paid
select pg_temp.assert_ok('manager: can flag receipt on a LABOR expense (pos.manage)',
  $q$ select pos.set_expense_receipt(900002, true) $q$);
select pg_temp.assert_ok('manager: can mark an expense paid (pos.manage)',
  $q$ select pos.set_expense_paid(900001, current_date) $q$);
select pg_temp.assert_ok('manager: can clear the paid date (pos.manage)',
  $q$ select pos.set_expense_paid(900001, null) $q$);
-- note kept as 'rls-test' so the later owner row-count assertion still sees 2
select pg_temp.assert_ok('manager: can edit an expense name + amount (pos.manage)',
  $q$ select pos.set_expense(900001, 'rls-test', 12) $q$);
select pg_temp.assert_raises('manager: expense edit rejects a non-positive amount',
  $q$ select pos.set_expense(900001, 'x', 0) $q$, 'סכום לא תקין');
select pg_temp.assert_denied('manager: direct pos_expenses UPDATE denied (no UPDATE grant — RPC-only path)',
  $q$ update pos.pos_expenses set has_receipt = true where id = 900002 $q$);

-- payments (47_pos_payments): a manager may correct recorded money, but only
-- while the bill is open — a closed bill must be re-opened first, so booked
-- money never changes without a visible re-open.
select pg_temp.assert_ok('manager: can edit a payment on an OPEN bill (pos.manage)',
  $q$ select pos.edit_payment(990001, 'card', 60, 'rls-test') $q$);
select pg_temp.assert_raises('manager: cannot edit a payment on a CLOSED bill (must reopen)',
  $q$ select pos.edit_payment(990002, 'cash', 10, null) $q$, 'לפתוח אותו מחדש');
select pg_temp.assert_raises('manager: cannot void a payment on a CLOSED bill (must reopen)',
  $q$ select pos.void_payment(990002) $q$, 'לפתוח אותו מחדש');
select pg_temp.assert_raises('manager: payment edit rejects a non-positive amount',
  $q$ select pos.edit_payment(990001, 'cash', 0, null) $q$, 'סכום לא תקין');
select pg_temp.assert_raises('manager: payment edit rejects an unknown method',
  $q$ select pos.edit_payment(990001, 'bitcoin', 10, null) $q$, 'אמצעי תשלום');
select pg_temp.assert_ok('manager: can void an already-fired item (pos.manage)',
  $q$ select pos.void_item('rls-test-tbl', 'rls-test item', 1, 10, true, 'burnt') $q$);
select pg_temp.assert_ok('manager: can void a payment on an OPEN bill (pos.manage)',
  $q$ select pos.void_payment(990001) $q$);
select pg_temp.assert_ok('manager: can read day posting status (pos.reports)',
  $q$ select pos.day_status(current_date) $q$);
-- backward compat: a legacy 2-arg close (no recorded payments) must still work,
-- falling back to the payload's cash_paid/card_paid — the deployed client path
select pg_temp.assert_ok('legacy 2-arg close (no payments → payload cash/card) still works',
  $q$ select pos.pos_close_table(
        jsonb_build_object('id','rls-legacy-tbl','table_num',995,'pricing_mode','a_la_carte',
          'oh_charge',0,'extras_total',50,'menu_value',50,'discount',0,'grand_total',50,'tip',0,
          'cash_paid',50,'card_paid',0),
        '[{"item_name":"x","is_custom":true,"unit_price":50,"qty":1,"is_open_house":false}]'::jsonb) $q$);

-- every discount must be attributed — enforced in the DB, not just the UI
select pg_temp.assert_raises('manager: cannot close a discounted bill with no discount reason',
  $q$ select pos.pos_close_table(
        jsonb_build_object('id','rls-test-tbl','table_num',991,'pricing_mode','a_la_carte',
          'oh_charge',0,'extras_total',0,'discount',20,'grand_total',-20,'tip',0),
        '[]'::jsonb) $q$, 'סיבת ההנחה');
select pg_temp.assert_raises('manager: discount kind "other" still requires a written reason',
  $q$ select pos.pos_close_table(
        jsonb_build_object('id','rls-test-tbl','table_num',991,'pricing_mode','a_la_carte',
          'oh_charge',0,'extras_total',0,'discount',20,'grand_total',-20,'tip',0,
          'discount_kind','other'),
        '[]'::jsonb) $q$, 'לפרט את סיבת ההנחה');
-- the lockdown (73) refuses the write itself; the immutability stands behind it, for every writer
select pg_temp.assert_denied('manager: a contract is not updated by hand',
  $q$ update quotes.contracts set signed_name = 'tampered'
      where id = 'cccccccc-0000-0000-0000-000000000002' $q$);
select pg_temp.assert_denied('manager: ...nor deleted',
  $q$ delete from quotes.contracts where id = 'cccccccc-0000-0000-0000-000000000002' $q$);
reset role;
select pg_temp.assert_raises('SIGNED contract rejects UPDATE (immutable), even for the table''s owner',
  $q$ update quotes.contracts set signed_name = 'tampered'
      where id = 'cccccccc-0000-0000-0000-000000000002' $q$, 'כבר נחתם');
select pg_temp.assert_raises('SIGNED contract rejects DELETE (immutable), even for the table''s owner',
  $q$ delete from quotes.contracts
      where id = 'cccccccc-0000-0000-0000-000000000002' $q$, 'לא ניתן למחוק');
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_denied('manager: cannot write core catalog (roles)',
  $q$ insert into core.roles (key, label_he) values ('rls-test-role', 'nope') $q$);
select pg_temp.assert_noop('manager: role_permissions delete is a silent noop',
  $q$ delete from core.role_permissions where true $q$);
select pg_temp.assert_noop('manager: role rename is a silent noop (no users.manage)',
  $q$ update core.roles set label_he = 'nope' where key = 'staff' $q$);
-- removes-only payload on purpose: this is the path RLS would turn into a
-- silent noop — core.require() must make it raise loudly instead
select pg_temp.assert_raises('manager: atomic matrix-apply RPC raises (no users.manage, removes-only)',
  $q$ select core.apply_role_permissions('[]'::jsonb,
        (select jsonb_build_array(jsonb_build_object('role_id', r.id, 'permission_id', p.id))
         from core.roles r, core.permissions p where r.key = 'staff' and p.key = 'pos.view')) $q$,
  'users.manage');
select pg_temp.assert_rows('manager: admin_list_users() works via users.view',
  $q$ select 1 from core.admin_list_users()
      where email = 'rls-test-owner@levyam.test' $q$, 1);
-- email_confirmed_at (added 2026-07-30) must come through faithfully — the users
-- module decides "invited but never accepted" from it and gates the confirm_email
-- action on that verdict, so a stale/wrong value would either hide a locked-out
-- account or offer a pointless action. Both states are asserted against the
-- literals the fixtures were seeded with (below): joining auth.users here would
-- fail — `authenticated` has no grant on it — and comparing the function to
-- itself via a join would pass even if the column were a constant.
select pg_temp.assert_rows('manager: admin_list_users() reports the confirmed fixture''s timestamp',
  $q$ select 1 from core.admin_list_users()
      where email = 'rls-test-manager@levyam.test'
        and email_confirmed_at = '2020-01-02 03:04:05+00'::timestamptz $q$, 1);
select pg_temp.assert_rows('manager: admin_list_users() reports null for the unconfirmed fixtures',
  $q$ select 1 from core.admin_list_users()
      where email <> 'rls-test-manager@levyam.test' and email_confirmed_at is null $q$, 4);

-- =====================================================================
--  OWNER — full control, but the DB guards still hold the line
-- =====================================================================
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000001');

-- ── PARTIAL PAYMENTS + the owner override (2026-08-12) ────────────────
-- Before this, record_payment() closed an expectation at ANY amount: ₪1
-- against ₪500 marked it fulfilled and the rest vanished from the plan.
select pg_temp.assert_ok('owner: a PARTIAL payment posts and leaves the expectation open',
  $q$ select finance.record_payment('bbbbbbbb-0000-0000-0000-000000000003', 200) $q$);
select pg_temp.assert_rows('owner: ...paid_amount accumulated, status still open',
  $q$ select 1 from finance.expected
      where id = 'bbbbbbbb-0000-0000-0000-000000000003'
        and paid_amount = 200 and amount = 500 and status = 'open' $q$, 1);
-- Overpay is allowed but only with a stated reason (owner decision 2026-08-26):
-- without one it still raises; the with-reason path is asserted further down.
select pg_temp.assert_raises('owner: overpaying WITHOUT a reason is refused',
  $q$ select finance.record_payment('bbbbbbbb-0000-0000-0000-000000000003', 301) $q$,
  'מחייב נימוק');
select pg_temp.assert_raises('owner: ...a blank reason does not count',
  $q$ select finance.record_payment('bbbbbbbb-0000-0000-0000-000000000003', 301,
        null, current_date, null, '   ') $q$,
  'מחייב נימוק');
select pg_temp.assert_ok('owner: paying the remainder closes it',
  $q$ select finance.record_payment('bbbbbbbb-0000-0000-0000-000000000003', 300) $q$);
select pg_temp.assert_rows('owner: ...now fulfilled, fully paid, with fulfilled_by set',
  $q$ select 1 from finance.expected
      where id = 'bbbbbbbb-0000-0000-0000-000000000003'
        and paid_amount = 500 and status = 'fulfilled' and fulfilled_by is not null $q$, 1);
-- Each payment needs its own source_ref or the posting unique index collides.
select pg_temp.assert_rows('owner: the two payments posted as separate :pN entries',
  $q$ select 1 from finance.entries
      where source_ref like 'expected:bbbbbbbb-0000-0000-0000-000000000003:p%' $q$, 2);
select pg_temp.assert_rows('owner: ...and they sum to the expectation, not double it',
  $q$ select 1 from finance.entries
      where source_ref like 'expected:bbbbbbbb-0000-0000-0000-000000000003:p%'
      having sum(amount) = 500 $q$, 1);

-- The owner bypass on module-sourced rows, and its receipt.
update finance.expected set status = 'open', paid_amount = 0
 where id = 'bbbbbbbb-0000-0000-0000-000000000003';
select pg_temp.assert_ok('owner: CAN rewrite a module-planned expectation (manager cannot)',
  $q$ update finance.expected set amount = 750
      where id = 'bbbbbbbb-0000-0000-0000-000000000003' $q$);
select pg_temp.assert_rows('owner: ...and finance.audit_log recorded it with the actor',
  $q$ select 1 from finance.audit_log
      where table_name = 'finance.expected' and action = 'UPDATE'
        and row_id = 'bbbbbbbb-0000-0000-0000-000000000003'
        and actor = 'aaaaaaaa-0000-0000-0000-000000000001'
        and (row_after->>'amount')::numeric = 750 $q$, 1);
-- The audit log is append-only from the app's side: only `select` is granted
-- and there is no write policy, so these are 42501 denials (assert_denied),
-- not guard exceptions (assert_raises pins P0001).
select pg_temp.assert_denied('owner: cannot forge a finance.audit_log row',
  $q$ insert into finance.audit_log (action, table_name)
      values ('UPDATE', 'finance.expected') $q$);
select pg_temp.assert_denied('owner: cannot erase a finance.audit_log row',
  $q$ delete from finance.audit_log
      where row_id = 'bbbbbbbb-0000-0000-0000-000000000003' $q$);

-- ── OVERPAY WITH A REASON (2026-08-26) ────────────────────────────────
-- The bypass above re-opened the row at amount=750, paid=0. Paying 800 over
-- it must be accepted once a reason is given, close the expectation, and
-- stamp the reason into the posted entry's note so the books say why.
select pg_temp.assert_ok('owner: overpaying WITH a reason is accepted',
  $q$ select finance.record_payment('bbbbbbbb-0000-0000-0000-000000000003', 800,
        null, current_date, null, 'הלקוח עיגל למעלה') $q$);
select pg_temp.assert_rows('owner: ...the expectation closed with the overpaid total',
  $q$ select 1 from finance.expected
      where id = 'bbbbbbbb-0000-0000-0000-000000000003'
        and paid_amount = 800 and amount = 750
        and status = 'fulfilled' and fulfilled_by is not null $q$, 1);
select pg_temp.assert_rows('owner: ...and the entry''s note carries the stated reason',
  $q$ select 1 from finance.entries
      where source_ref = 'expected:bbbbbbbb-0000-0000-0000-000000000003:p3'
        and amount = 800 and note like '%מעבר לצפי: הלקוח עיגל למעלה%' $q$, 1);

-- ── OPEN + OVERPAID IS UNREPRESENTABLE (2026-08-26) ──────────────────
-- The consistency check runs BEFORE the owner exemption: not even the owner
-- may leave an open row paid beyond its amount (negative outstanding).
select pg_temp.assert_raises('owner: cannot re-open an overpaid row without settling the arithmetic',
  $q$ update finance.expected set status = 'open'
      where id = 'bbbbbbbb-0000-0000-0000-000000000003' $q$,
  'הגבוה מסכומו');
select pg_temp.assert_ok('owner: re-opening it WITH a consistent reset is allowed',
  $q$ update finance.expected set status = 'open', paid_amount = 0
      where id = 'bbbbbbbb-0000-0000-0000-000000000003' $q$);
select pg_temp.assert_raises('owner: cannot shrink an open row''s amount below what was already paid',
  $q$ update finance.expected set paid_amount = 200, amount = 100
      where id = 'bbbbbbbb-0000-0000-0000-000000000003' $q$,
  'הגבוה מסכומו');

select pg_temp.assert_ok('owner: can create a custom role',
  $q$ insert into core.roles (key, label_he, sort)
      values ('rls-test-role', 'rls test', 900) $q$);
select pg_temp.assert_ok('owner: can grant a permission to it',
  $q$ insert into core.role_permissions (role_id, permission_id)
      select r.id, p.id from core.roles r, core.permissions p
      where r.key = 'rls-test-role' and p.key = 'pos.view' $q$);
select pg_temp.assert_rows('owner: audit_log recorded the role create (with actor)',
  $q$ select 1 from core.audit_log
      where table_name = 'roles' and action = 'insert'
        and actor = 'aaaaaaaa-0000-0000-0000-000000000001'
        and row_data->>'key' = 'rls-test-role' $q$, 1);
select pg_temp.assert_ok('owner: can delete the custom role (cascade)',
  $q$ delete from core.roles where key = 'rls-test-role' $q$);
-- role RENAME (bilingual labels): a label-only UPDATE fires the roles guard
-- trigger but leaves every users.manage grant intact, so it must PASS.
select pg_temp.assert_ok('owner: can rename a role — bilingual label UPDATE passes the guard',
  $q$ update core.roles set label_he = 'שם בדיקה', label_ar = 'اسم اختبار'
      where key = 'manager' $q$);
select pg_temp.assert_rows('owner: the rename persisted in both languages',
  $q$ select 1 from core.roles where key = 'manager'
        and label_he = 'שם בדיקה' and label_ar = 'اسم اختبار' $q$, 1);
select pg_temp.assert_raises('owner: LAST-ADMIN guard blocks deleting every users.manage grant',
  $q$ delete from core.role_permissions rp using core.permissions p
      where rp.permission_id = p.id and p.key = 'users.manage' $q$, 'users.manage');
-- a role assigned to users can't be deleted out from under them: the BEFORE
-- DELETE in-use guard fires first (the owner role is held by the test owner),
-- ahead of any cascade or the cascade-aware last-admin guard behind it
select pg_temp.assert_raises('owner: cannot delete a role assigned to users (in-use guard)',
  $q$ delete from core.roles where key = 'owner' $q$, 'role_in_use');
select pg_temp.assert_ok('owner: atomic matrix apply — grant via RPC',
  $q$ select core.apply_role_permissions(
        (select jsonb_build_array(jsonb_build_object('role_id', r.id, 'permission_id', p.id))
         from core.roles r, core.permissions p where r.key = 'staff' and p.key = 'users.view'),
        '[]'::jsonb) $q$);
select pg_temp.assert_rows('owner: the RPC grant landed',
  $q$ select 1 from core.role_permissions rp
      join core.roles r on r.id = rp.role_id
      join core.permissions p on p.id = rp.permission_id
      where r.key = 'staff' and p.key = 'users.view' $q$, 1);
select pg_temp.assert_ok('owner: atomic matrix apply — revoke via RPC',
  $q$ select core.apply_role_permissions('[]'::jsonb,
        (select jsonb_build_array(jsonb_build_object('role_id', r.id, 'permission_id', p.id))
         from core.roles r, core.permissions p where r.key = 'staff' and p.key = 'users.view')) $q$);
select pg_temp.assert_rows('owner: sees both events',
  $q$ select 1 from events.events where title like 'rls-test%' $q$, 2);
select pg_temp.assert_rows('owner: sees the raw pos_expenses (pos.reports)',
  $q$ select 1 from pos.pos_expenses where note = 'rls-test' $q$, 2);

-- 54_finance_categories: owner is the only role holding finance.categories.
select pg_temp.assert_ok('owner: can add a category (finance.categories)',
  $q$ insert into finance.categories (kind, key, label_he, label_ar, sort)
      values ('expense','rls_test_cat','בדיקה','اختبار',990) $q$);
select pg_temp.assert_ok('owner: can rename a category in both languages',
  $q$ update finance.categories set label_he = 'בדיקה 2', label_ar = 'اختبار ٢'
      where kind = 'expense' and key = 'rls_test_cat' $q$);
select pg_temp.assert_ok('owner: can archive a category',
  $q$ update finance.categories set active = false
      where kind = 'expense' and key = 'rls_test_cat' $q$);
-- module ownership is declared by the module in SQL, never from the admin UI —
-- enforced by a COLUMN grant, so even the owner is refused
select pg_temp.assert_denied('owner: cannot claim module ownership (column grant)',
  $q$ update finance.categories set owned_by_module = 'pos'
      where kind = 'expense' and key = 'rls_test_cat' $q$);
select pg_temp.assert_denied('owner: cannot re-key a category (column grant)',
  $q$ update finance.categories set key = 'rls_test_renamed'
      where kind = 'expense' and key = 'rls_test_cat' $q$);
select pg_temp.assert_ok('owner: can delete an UNUSED category',
  $q$ delete from finance.categories where kind = 'expense' and key = 'rls_test_cat' $q$);
-- archive-not-delete is enforced by the FK, not merely by the UI
-- 56_finance_override (PR C) — the owner really does get the last word, and it
-- lands as an ADDITIVE row: the module posting it corrects stays untouched.
select pg_temp.assert_ok('owner: can freeze a day',
  $q$ insert into pos.day_pins (business_date, reason)
      values ('2099-09-09', 'rls-test freeze') $q$);
-- reason is editable; pinned_by is NOT — a client that could write it could
-- forge who froze a day, which is the whole audit value of the row
select pg_temp.assert_ok('owner: can restate the freeze reason',
  $q$ update pos.day_pins set reason = 'rls-test freeze 2' where business_date = '2099-09-09' $q$);
select pg_temp.assert_denied('owner: cannot forge who froze a day (column grant)',
  $q$ update pos.day_pins set pinned_by = null where business_date = '2099-09-09' $q$);
select pg_temp.assert_ok('owner: can unfreeze a day',
  $q$ delete from pos.day_pins where business_date = '2099-09-09' $q$);
select pg_temp.assert_fk_denied('owner: cannot delete a category history references',
  $q$ delete from finance.categories where kind = 'income' and key = 'other' $q$);
-- §7.4 holds for the owner too: no role bypasses the one-writer rule
select pg_temp.assert_raises('owner: MODULE-OWNED category rejects a manual entry (no owner bypass)',
  $q$ insert into finance.entries (kind, category, amount, entry_date, note)
      values ('income','pos', 5, current_date, 'rls-test cat') $q$, 'נרשמת אוטומטית');
select pg_temp.assert_rows('finance.categories is granted to owner ONLY',
  $q$ select 1 from core.role_permissions rp
      join core.roles r on r.id = rp.role_id
      join core.permissions p on p.id = rp.permission_id
      where p.key = 'finance.categories' and r.key <> 'owner' $q$, 0);

-- =====================================================================
--  QUOTES — saved lists, lead sources, totals in the database (62)
-- =====================================================================
reset role;
-- The money math, held to the same vectors as the owner screens' mirror:
-- app-src/src/modules/quotes/totals.test.ts reads the dollar-quoted block
-- tagged `vectors` below (the tag appears nowhere else in this file). Change
-- the rules, the mirror and these together.
create function pg_temp.assert_totals(vectors jsonb) returns void language plpgsql as $$
declare v jsonb; got jsonb;
begin
  for v in select * from jsonb_array_elements(vectors) loop
    got := coalesce(quotes.compute_totals(v -> 'content'), 'null'::jsonb);
    if got is distinct from v -> 'expect' then
      raise exception 'FAIL: totals — % — expected %, got %', v ->> 'name', v -> 'expect', got;
    end if;
  end loop;
  raise notice 'ok: quotes.compute_totals matches % vectors', jsonb_array_length(vectors);
end $$;

select pg_temp.assert_totals($vectors$
[
{"name": "flat: VAT on, no discount", "content": {"items": [{"qty": "1", "price": "1000"}], "tweaks": {"showVat": true, "showDiscount": false}, "vatRate": 0.18, "depositPct": "30", "discountPct": "10"}, "expect": {"net": 1000, "vat": 180, "total": 1180, "layout": "flat", "balance": 826, "deposit": 354, "vatRate": 0.18, "discount": 0, "subtotal": 1000, "byVertical": null, "depositPct": 30, "discountPct": 0}},
{"name": "flat: the total is exact before the shekel rounding (1475 + 18% = 1740.5 → 1741)", "content": {"items": [{"qty": "1", "price": "1475"}], "tweaks": {"showVat": true, "showDiscount": false}, "vatRate": 0.18, "depositPct": "30", "discountPct": "0"}, "expect": {"net": 1475, "vat": 265.5, "total": 1741, "layout": "flat", "balance": 1218.7, "deposit": 522.3, "vatRate": 0.18, "discount": 0, "subtotal": 1475, "byVertical": null, "depositPct": 30, "discountPct": 0}},
{"name": "flat: discount on, several lines, VAT off", "content": {"items": [{"qty": "25", "price": "120"}, {"qty": "1", "price": "2,500"}, {"qty": "2.5", "price": "33.33"}], "tweaks": {"showVat": false, "showDiscount": true}, "vatRate": 0.18, "depositPct": "40", "discountPct": "7.5"}, "expect": {"net": 5164.58, "vat": 0, "total": 5165, "layout": "flat", "balance": 3099, "deposit": 2066, "vatRate": 0.18, "discount": 418.75, "subtotal": 5583.33, "byVertical": null, "depositPct": 40, "discountPct": 7.5}},
{"name": "flat: missing keys take the old page's defaults", "content": {"items": [{"qty": "2", "price": "500"}], "tweaks": {"showDiscount": true}}, "expect": {"net": 900, "vat": 162, "total": 1062, "layout": "flat", "balance": 743.4, "deposit": 318.6, "vatRate": 0.18, "discount": 100, "subtotal": 1000, "byVertical": null, "depositPct": 30, "discountPct": 10}},
{"name": "flat: unreadable numbers are 0, readable prefixes count", "content": {"items": [{"qty": "x", "price": "100"}, {"qty": "1.5.2", "price": "₪ 200 לאדם"}, {"qty": null, "price": "50"}, {"desc": "no numbers"}], "tweaks": {"showVat": true, "showDiscount": true}, "vatRate": 0.18, "depositPct": "abc", "discountPct": ""}, "expect": {"net": 300, "vat": 54, "total": 354, "layout": "flat", "balance": 354, "deposit": 0, "vatRate": 0.18, "discount": 0, "subtotal": 300, "byVertical": null, "depositPct": 0, "discountPct": 0}},
{"name": "flat: an empty item list totals 0", "content": {"items": [], "tweaks": {}}, "expect": {"net": 0, "vat": 0, "total": 0, "layout": "flat", "balance": 0, "deposit": 0, "vatRate": 0.18, "discount": 0, "subtotal": 0, "byVertical": null, "depositPct": 30, "discountPct": 0}},
{"name": "no items array: no totals yet", "content": {"greeting": "שלום"}, "expect": null},
{"name": "verticals: the demo quote", "content": {"items": [{"qty": "1", "price": "1000", "vertical": "venue"}, {"qty": "1", "price": "1000", "vertical": "venue"}, {"qty": "40", "price": "10", "vertical": "food"}, {"qty": "40", "price": "40", "vertical": "food"}, {"qty": "1", "price": "1000", "vertical": "content"}], "layout": "verticals", "tweaks": {"showVat": true}, "vatRate": 0.18, "depositPct": "30", "discountPct": "10"}, "expect": {"net": 4500.0, "vat": 810.0, "total": 5310.0, "layout": "verticals", "balance": 3717.0, "deposit": 1593.0, "vatRate": 0.18, "discount": 500.0, "subtotal": 5000.0, "byVertical": {"food": 2000.0, "venue": 2000.0, "content": 1000.0}, "depositPct": 30, "discountPct": 10}},
{"name": "verticals: every amount rounded to the agora and still adds up", "content": {"items": [{"qty": "3", "price": "33.33", "vertical": "food"}], "layout": "verticals", "tweaks": {"showVat": true}, "vatRate": 0.18, "depositPct": "30", "discountPct": "7"}, "expect": {"net": 92.99, "vat": 16.74, "total": 109.73, "layout": "verticals", "balance": 76.81, "deposit": 32.92, "vatRate": 0.18, "discount": 7.0, "subtotal": 99.99, "byVertical": {"food": 99.99}, "depositPct": 30, "discountPct": 7}},
{"name": "verticals: VAT rounds a true half up", "content": {"items": [{"qty": "1", "price": "854.25", "vertical": "venue"}], "layout": "verticals", "tweaks": {"showVat": true}, "vatRate": 0.18, "depositPct": "0", "discountPct": "0"}, "expect": {"net": 854.25, "vat": 153.77, "total": 1008.02, "layout": "verticals", "balance": 1008.02, "deposit": 0.0, "vatRate": 0.18, "discount": 0.0, "subtotal": 854.25, "byVertical": {"venue": 854.25}, "depositPct": 0, "discountPct": 0}},
{"name": "verticals: the deposit to the agora (1005 × 30%)", "content": {"items": [{"qty": "1", "price": "1005", "vertical": "venue"}], "layout": "verticals", "tweaks": {"showVat": false}, "vatRate": 0.18, "depositPct": "30", "discountPct": "0"}, "expect": {"net": 1005.0, "vat": 0.0, "total": 1005.0, "layout": "verticals", "balance": 703.5, "deposit": 301.5, "vatRate": 0.18, "discount": 0.0, "subtotal": 1005.0, "byVertical": {"venue": 1005.0}, "depositPct": 30, "discountPct": 0}},
{"name": "verticals: no float noise (0.1 + 0.2)", "content": {"items": [{"qty": "1", "price": "0.1", "vertical": "food"}, {"qty": "1", "price": "0.2", "vertical": "food"}], "layout": "verticals", "tweaks": {"showVat": false}, "vatRate": 0.18, "depositPct": "0", "discountPct": "0"}, "expect": {"net": 0.3, "vat": 0.0, "total": 0.3, "layout": "verticals", "balance": 0.3, "deposit": 0.0, "vatRate": 0.18, "discount": 0.0, "subtotal": 0.3, "byVertical": {"food": 0.3}, "depositPct": 0, "discountPct": 0}},
{"name": "verticals: a fractional quantity, a line that lands on half an agora (2.5 × 100.01)", "content": {"items": [{"qty": "2.5", "price": "100.01", "vertical": "content"}, {"qty": "1", "price": "0.13", "vertical": "venue"}], "layout": "verticals", "tweaks": {"showVat": true}, "vatRate": 0.17, "depositPct": "33.33", "discountPct": "12.5"}, "expect": {"net": 218.89, "vat": 37.21, "total": 256.1, "layout": "verticals", "balance": 170.74, "deposit": 85.36, "vatRate": 0.17, "discount": 31.27, "subtotal": 250.16, "byVertical": {"venue": 0.13, "content": 250.03}, "depositPct": 33.33, "discountPct": 12.5}},
{"name": "flat: rates are taken at their stored precision (33.335% → 33.34%, 0.1234 → 0.123)", "content": {"items": [{"qty": "1", "price": "100000"}], "tweaks": {"showVat": true, "showDiscount": false}, "vatRate": 0.1234, "depositPct": "33.335", "discountPct": "0"}, "expect": {"net": 100000, "vat": 12300, "total": 112300, "layout": "flat", "balance": 74859.18, "deposit": 37440.82, "vatRate": 0.123, "discount": 0, "subtotal": 100000, "byVertical": null, "depositPct": 33.34, "discountPct": 0}},
{"name": "verticals: odd vertical keys are summed like any other; a non-string one counts under ''", "content": {"items": [{"qty": "1", "price": "10", "vertical": "constructor"}, {"qty": "1", "price": "20", "vertical": "__proto__"}, {"qty": "1", "price": "30", "vertical": 5}, {"qty": "1", "price": "40"}], "layout": "verticals", "tweaks": {"showVat": false}, "vatRate": 0.18, "depositPct": "0", "discountPct": "0"}, "expect": {"net": 100.0, "vat": 0.0, "total": 100.0, "layout": "verticals", "balance": 100.0, "deposit": 0.0, "vatRate": 0.18, "discount": 0.0, "subtotal": 100.0, "byVertical": {"": 70.0, "__proto__": 20.0, "constructor": 10.0}, "depositPct": 0, "discountPct": 0}},
{"name": "verticals: a JSON number in exponent form is read as the number it is", "content": {"items": [{"qty": 1.5e1, "price": 1e2, "vertical": "venue"}, {"qty": 2, "price": 1500, "vertical": "venue"}], "layout": "verticals", "tweaks": {"showVat": true}, "vatRate": 0.18, "depositPct": "30", "discountPct": "0"}, "expect": {"net": 4500.0, "vat": 810.0, "total": 5310.0, "layout": "verticals", "balance": 3717.0, "deposit": 1593.0, "vatRate": 0.18, "discount": 0.0, "subtotal": 4500.0, "byVertical": {"venue": 4500.0}, "depositPct": 30, "discountPct": 0}},
{"name": "verticals: the discount is discountPct itself; the old page's showDiscount switch is not read", "content": {"items": [{"qty": 1, "price": 1000, "vertical": "venue"}], "layout": "verticals", "tweaks": {"showVat": false, "showDiscount": false}, "vatRate": 0.18, "depositPct": 30, "discountPct": 10}, "expect": {"net": 900.0, "vat": 0.0, "total": 900.0, "layout": "verticals", "balance": 630.0, "deposit": 270.0, "vatRate": 0.18, "discount": 100.0, "subtotal": 1000.0, "byVertical": {"venue": 1000.0}, "depositPct": 30, "discountPct": 10}},
{"name": "verticals: no discountPct is no discount (an old flat quote's default of 10 is not taken)", "content": {"items": [{"qty": 1, "price": 1000, "vertical": "venue"}], "layout": "verticals", "tweaks": {"showVat": false, "showDiscount": true}, "vatRate": 0.18, "depositPct": 30}, "expect": {"net": 1000.0, "vat": 0.0, "total": 1000.0, "layout": "verticals", "balance": 700.0, "deposit": 300.0, "vatRate": 0.18, "discount": 0.0, "subtotal": 1000.0, "byVertical": {"venue": 1000.0}, "depositPct": 30, "discountPct": 0}},
{"name": "line discounts: a percent and an amount, then the quote's own", "content": {"layout": "verticals", "items": [{"id": "a", "vertical": "venue", "qty": 1, "price": 1000, "disc": {"kind": "amount", "value": 200}}, {"id": "b", "vertical": "food", "qty": 25, "price": 33.33, "disc": {"kind": "pct", "value": 10}}], "tweaks": {"showVat": true}, "vatRate": 0.18, "depositPct": 30, "discountPct": 10}, "expect": {"layout": "verticals", "vatRate": 0.18, "depositPct": 30, "discountPct": 10, "subtotal": 1549.92, "byVertical": {"venue": 800, "food": 749.92}, "discount": 154.99, "net": 1394.93, "vat": 251.09, "total": 1646.02, "deposit": 493.81, "balance": 1152.21}},
{"name": "line discounts: all of a line, and an empty one", "content": {"layout": "verticals", "items": [{"id": "a", "vertical": "venue", "qty": 2, "price": 50, "disc": {"kind": "pct", "value": 100}}, {"id": "b", "vertical": "venue", "qty": 1, "price": 100, "disc": null}], "tweaks": {"showVat": true}, "vatRate": 0.18, "depositPct": 30, "discountPct": 0}, "expect": {"layout": "verticals", "vatRate": 0.18, "depositPct": 30, "discountPct": 0, "subtotal": 100, "byVertical": {"venue": 100}, "discount": 0, "net": 100, "vat": 18, "total": 118, "deposit": 35.4, "balance": 82.6}},
{"name": "line discounts: an old quote's, exact until its total", "content": {"items": [{"qty": "3", "price": "33.33", "disc": {"kind": "pct", "value": 10}}, {"qty": "1", "price": "1,000", "disc": {"kind": "amount", "value": 50.5}}], "tweaks": {"showVat": true, "showDiscount": false}, "vatRate": 0.18, "depositPct": 30, "discountPct": 0}, "expect": {"layout": "flat", "vatRate": 0.18, "depositPct": 30, "discountPct": 0, "subtotal": 1039.49, "byVertical": null, "discount": 0, "net": 1039.49, "vat": 187.11, "total": 1227, "deposit": 368.1, "balance": 858.9}}
]
$vectors$::jsonb);

-- A quote seeded the old way: its stored total is not what its lines add up
-- to (as an imported quote's may not be). The trigger is switched off for the
-- one insert only; the ALTER's lock lasts until this transaction rolls back.
alter table quotes.quotes disable trigger quotes_quotes_totals;
insert into quotes.quotes (id, quote_number, customer_name, created_by, content, final_price, subtotal)
values ('cccccccc-0000-0000-0000-0000000000b1', 'RLS-TEST-LEGACY', 'rls-test legacy',
        'aaaaaaaa-0000-0000-0000-000000000001',
        '{"items":[{"qty":"1","price":"1000"}],"tweaks":{"showVat":true}}', 999, 999);
alter table quotes.quotes enable trigger quotes_quotes_totals;
insert into quotes.lead_sources (id, label, sort)
values ('cccccccc-0000-0000-0000-0000000000c1', 'rls-test lead', 990);
insert into quotes.catalog_items (id, vertical, name, sort)
values ('cccccccc-0000-0000-0000-0000000000d1', 'food', 'rls-test item', 990);

-- No client role may run any of the money-math functions: the trigger alone does.
do $$
declare bad text;
begin
  select string_agg(r || ' → ' || f, ', ') into bad
  from unnest(array['anon', 'authenticated']) r,
       unnest(array['quotes.num(jsonb)', 'quotes.strict_num(jsonb)', 'quotes.strict_amount(jsonb,integer)', 'quotes.truthy(jsonb,boolean)',
                    'quotes.round_half_up(numeric,integer)', 'quotes.compute_totals(jsonb)', 'quotes.line_off(jsonb,numeric)',
                    'quotes.apply_totals()']) f
  where has_function_privilege(r, f, 'execute');
  if bad is not null then
    raise exception 'FAIL: the money math is executable by a client role: %', bad;
  end if;
  -- ...and the eight are all there is under those names: an overload left behind by an older
  -- version of the file would be a function this list does not look at
  select string_agg(p.oid::regprocedure::text, ', ') into bad
  from pg_proc p
  where p.pronamespace = 'quotes'::regnamespace
    and p.proname in ('num', 'strict_num', 'strict_amount', 'truthy', 'round_half_up', 'compute_totals', 'line_off', 'apply_totals')
    and p.oid::regprocedure::text not in (
      'quotes.num(jsonb)', 'quotes.strict_num(jsonb)', 'quotes.strict_amount(jsonb,integer)', 'quotes.truthy(jsonb,boolean)',
      'quotes.round_half_up(numeric,integer)', 'quotes.compute_totals(jsonb)', 'quotes.line_off(jsonb,numeric)', 'quotes.apply_totals()');
  if bad is not null then
    raise exception 'FAIL: a money-math function has an overload the matrix does not check: %', bad;
  end if;
  raise notice 'ok: no client role can execute the eight money-math functions';
end $$;

-- quotes.strict_amount with no precision refuses: it must never pass a number through unchecked
do $$
begin
  begin
    perform quotes.strict_amount('1.005'::jsonb, null);
  exception when raise_exception then
    raise notice 'ok: strict_amount refuses when it is given no precision';
    return;
  end;
  raise exception 'FAIL: strict_amount with a null precision let a number through';
end $$;

select pg_temp.become_anon();
select pg_temp.assert_denied('anon cannot read quotes.catalog_items',
  $q$ select 1 from quotes.catalog_items limit 1 $q$);
select pg_temp.assert_denied('anon cannot read quotes.lead_sources',
  $q$ select 1 from quotes.lead_sources limit 1 $q$);
select pg_temp.assert_denied('anon cannot run quotes.compute_totals',
  $q$ select quotes.compute_totals('{}'::jsonb) $q$);

select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000003');
select pg_temp.assert_rows('staff: saved lists hidden (no quotes.view)',
  $q$ select 1 from quotes.catalog_items where name like 'rls-test%' $q$, 0);
select pg_temp.assert_rows('staff: lead sources hidden (no quotes.view)',
  $q$ select 1 from quotes.lead_sources where label like 'rls-test%' $q$, 0);
select pg_temp.assert_denied('staff: cannot add to a saved list',
  $q$ insert into quotes.catalog_items (vertical, name) values ('venue', 'rls-test nope') $q$);
select pg_temp.assert_denied('staff: cannot run the money math directly (only the trigger does)',
  $q$ select quotes.compute_totals('{}'::jsonb) $q$);

select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_rows('manager: reads the saved lists',
  $q$ select 1 from quotes.catalog_items where name = 'rls-test item' $q$, 1);
select pg_temp.assert_ok('manager: adds to a saved list (quotes.settings)',
  $q$ insert into quotes.catalog_items (vertical, name, description, price)
      values ('content', 'rls-test item 2', 'detail', 100) $q$);
select pg_temp.assert_ok('manager: archives a saved item',
  $q$ update quotes.catalog_items set active = false where id = 'cccccccc-0000-0000-0000-0000000000d1' $q$);
select pg_temp.assert_denied('manager: cannot delete a saved item (removing is archiving)',
  $q$ delete from quotes.catalog_items where id = 'cccccccc-0000-0000-0000-0000000000d1' $q$);
select pg_temp.assert_ok('manager: adds a lead source',
  $q$ insert into quotes.lead_sources (label) values ('rls-test lead 2') $q$);
select pg_temp.assert_denied('manager: cannot delete a lead source',
  $q$ delete from quotes.lead_sources where id = 'cccccccc-0000-0000-0000-0000000000c1' $q$);
insert into quotes.quotes (customer_name) values ('rls-test lead quote');
select pg_temp.assert_ok('manager: picks a lead source on a quote',
  $q$ update quotes.quotes set lead_source_id = 'cccccccc-0000-0000-0000-0000000000c1'
      where customer_name = 'rls-test lead quote' $q$);
select pg_temp.assert_fk_denied('manager: a quote cannot name a lead source that does not exist',
  $q$ update quotes.quotes set lead_source_id = gen_random_uuid()
      where customer_name = 'rls-test lead quote' $q$);

-- the trigger: a status flip or a note never recomputes a stored total …
select pg_temp.assert_ok('manager: a status change on the old-style quote',
  $q$ update quotes.quotes set status = 'sent', notes = 'rls-test'
      where id = 'cccccccc-0000-0000-0000-0000000000b1' $q$);
select pg_temp.assert_num('totals: a status change keeps the stored total',
  (select final_price from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000000b1'), 999);
-- … but writing a total, or the content, derives it from the lines. As the table's owner from here:
-- the rules below hold for every writer, and what a client may write at all is the lockdown's (73)
reset role;
select pg_temp.assert_ok('totals: writes a total by hand',
  $q$ update quotes.quotes set final_price = 1 where id = 'cccccccc-0000-0000-0000-0000000000b1' $q$);
select pg_temp.assert_num('totals: a hand-written total is replaced by the lines'' total',
  (select final_price from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000000b1'), 1180);
select pg_temp.assert_num('totals: the subtotal is derived too',
  (select subtotal from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000000b1'), 1000);
select pg_temp.assert_ok('totals: creates a quote with lines and a made-up total',
  $q$ insert into quotes.quotes (id, quote_number, customer_name, content, final_price, deposit_pct)
      values ('cccccccc-0000-0000-0000-0000000000b2', 'RLS-TEST-NEW', 'rls-test new',
              '{"layout":"verticals","items":[{"vertical":"venue","qty":"1","price":"1005"}],
                "depositPct":"30","tweaks":{"showVat":false}}', 5, 99) $q$);
select pg_temp.assert_num('totals: a new quote stores its lines'' total',
  (select final_price from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000000b2'), 1005);
select pg_temp.assert_num('totals: and its content''s deposit percent',
  (select deposit_pct from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000000b2'), 30);
select pg_temp.assert_ok('totals: creates a quote with no body yet',
  $q$ insert into quotes.quotes (id, quote_number, customer_name, final_price)
      values ('cccccccc-0000-0000-0000-0000000000b3', 'RLS-TEST-EMPTY', 'rls-test empty', 5) $q$);
select pg_temp.assert_rows('totals: a quote with no lines has no total',
  $q$ select 1 from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000000b3' and final_price is null $q$, 1);
-- one quote takes both shapes of body below; the rule that a layout stays (71) has its own check
alter table quotes.quotes disable trigger quotes_quotes_layout_stays;
select pg_temp.assert_ok('totals: replaces a body with one that has no lines',
  $q$ update quotes.quotes set content = '{"greeting":"x"}' where id = 'cccccccc-0000-0000-0000-0000000000b2' $q$);
select pg_temp.assert_rows('totals: content without lines clears the stored total',
  $q$ select 1 from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000000b2' and final_price is null and deposit_pct is null $q$, 1);
select pg_temp.assert_raises('totals: a body of more than 500 lines is refused',
  $q$ update quotes.quotes set content = jsonb_build_object('items',
        (select jsonb_agg(jsonb_build_object('qty', '1', 'price', '1')) from generate_series(1, 501)))
      where id = 'cccccccc-0000-0000-0000-0000000000b2' $q$, '500');
select pg_temp.assert_raises('totals: a price of more than 200 characters is refused',
  $q$ update quotes.quotes set content = jsonb_build_object('items',
        jsonb_build_array(jsonb_build_object('qty', '1', 'price', repeat('x', 201))))
      where id = 'cccccccc-0000-0000-0000-0000000000b2' $q$, 'ארוך');
select pg_temp.assert_raises('totals: a huge JSON number is refused',
  $q$ update quotes.quotes set content = '{"items":[{"qty":1e300,"price":1}]}'
      where id = 'cccccccc-0000-0000-0000-0000000000b2' $q$, 'ארוך');
select pg_temp.assert_raises('totals: a JSON number of more than twenty decimals is refused',
  $q$ update quotes.quotes set content = '{"items":[{"qty":1e-300,"price":1}]}'
      where id = 'cccccccc-0000-0000-0000-0000000000b2' $q$, 'ארוך');
-- a vertical quote's quantities, prices and rates are numbers and nothing else (quotes.strict_num):
-- a value that silently counted as 0 would be a wrong total. Quantities and prices have at most
-- two decimals, as have the discount and the deposit, and the VAT rate three
-- (quotes.strict_amount): a finer one is read differently by a browser
select pg_temp.assert_raises('totals: a vertical quote refuses a price finer than the agora',
  $q$ update quotes.quotes set content = '{"layout":"verticals","items":[{"vertical":"food","qty":200000,"price":0.00499999999999999999}]}'
      where id = 'cccccccc-0000-0000-0000-0000000000b2' $q$, 'ספרות');
select pg_temp.assert_raises('totals: ...and a quantity with three decimals',
  $q$ update quotes.quotes set content = '{"layout":"verticals","items":[{"vertical":"food","qty":"1.005","price":10}]}'
      where id = 'cccccccc-0000-0000-0000-0000000000b2' $q$, 'ספרות');
select pg_temp.assert_raises('totals: ...and a discount finer than its column, never rounded',
  $q$ update quotes.quotes set content = '{"layout":"verticals","items":[{"vertical":"food","qty":1,"price":1000000}],"discountPct":12.3449999999999999999}'
      where id = 'cccccccc-0000-0000-0000-0000000000b2' $q$, 'ספרות');
select pg_temp.assert_raises('totals: ...and a deposit with three decimals',
  $q$ update quotes.quotes set content = '{"layout":"verticals","items":[{"vertical":"food","qty":1,"price":10}],"depositPct":33.333}'
      where id = 'cccccccc-0000-0000-0000-0000000000b2' $q$, 'ספרות');
select pg_temp.assert_raises('totals: ...and a VAT rate with four decimals',
  $q$ update quotes.quotes set content = '{"layout":"verticals","items":[{"vertical":"food","qty":1,"price":10}],"vatRate":0.1785}'
      where id = 'cccccccc-0000-0000-0000-0000000000b2' $q$, 'ספרות');
select pg_temp.assert_ok('totals: a VAT rate of three decimals is a rate the column stores',
  $q$ update quotes.quotes set content = '{"layout":"verticals","items":[{"vertical":"food","qty":1,"price":1000}],"vatRate":0.175,"depositPct":"12.50"}'
      where id = 'cccccccc-0000-0000-0000-0000000000b2' $q$);
select pg_temp.assert_num('totals: ...and is the rate the total is computed with',
  (select final_price from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000000b2'), 1175);
select pg_temp.assert_raises('totals: ...and a VAT switch that is not true or false',
  $q$ update quotes.quotes set content = '{"layout":"verticals","items":[{"vertical":"food","qty":1,"price":1000}],"tweaks":{"showVat":1e-400}}'
      where id = 'cccccccc-0000-0000-0000-0000000000b2' $q$, 'כן או לא');
select pg_temp.assert_raises('totals: ...a JSON null included',
  $q$ update quotes.quotes set content = '{"layout":"verticals","items":[{"vertical":"food","qty":1,"price":1000}],"tweaks":{"showVat":null}}'
      where id = 'cccccccc-0000-0000-0000-0000000000b2' $q$, 'כן או לא');
select pg_temp.assert_ok('totals: a vertical quote whose tweaks hold no switch is saved',
  $q$ update quotes.quotes set content = '{"layout":"verticals","items":[{"vertical":"food","qty":1,"price":1000}],"tweaks":"none"}'
      where id = 'cccccccc-0000-0000-0000-0000000000b2' $q$);
select pg_temp.assert_num('totals: ...with VAT, the default',
  (select final_price from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000000b2'), 1180);
select pg_temp.assert_ok('totals: an old flat quote keeps any switch',
  $q$ update quotes.quotes set content = '{"items":[{"qty":1,"price":1000}],"tweaks":{"showVat":0}}'
      where id = 'cccccccc-0000-0000-0000-0000000000b2' $q$);
select pg_temp.assert_num('totals: ...read by its truthiness, as the old page read it',
  (select final_price from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000000b2'), 1000);
select pg_temp.assert_raises('totals: ...and a discount that is not a plain number',
  $q$ update quotes.quotes set content = '{"layout":"verticals","items":[{"vertical":"food","qty":1,"price":10}],"discountPct":"50 percent"}'
      where id = 'cccccccc-0000-0000-0000-0000000000b2' $q$, 'שאינם מספר');
select pg_temp.assert_raises('totals: ...and a deposit that is not a number at all',
  $q$ update quotes.quotes set content = '{"layout":"verticals","items":[{"vertical":"food","qty":1,"price":10}],"depositPct":"abc"}'
      where id = 'cccccccc-0000-0000-0000-0000000000b2' $q$, 'שאינם מספר');
select pg_temp.assert_raises('totals: a vertical quote refuses a price that is not a plain number',
  $q$ update quotes.quotes set content = '{"layout":"verticals","items":[{"vertical":"food","qty":2,"price":"1,250"}]}'
      where id = 'cccccccc-0000-0000-0000-0000000000b2' $q$, 'שאינם מספר');
select pg_temp.assert_raises('totals: ...a quantity that is missing',
  $q$ update quotes.quotes set content = '{"layout":"verticals","items":[{"vertical":"food","price":10}]}'
      where id = 'cccccccc-0000-0000-0000-0000000000b2' $q$, 'שאינם מספר');
select pg_temp.assert_raises('totals: ...and a quantity that is true',
  $q$ update quotes.quotes set content = '{"layout":"verticals","items":[{"vertical":"food","qty":true,"price":10}]}'
      where id = 'cccccccc-0000-0000-0000-0000000000b2' $q$, 'שאינם מספר');
select pg_temp.assert_ok('totals: saves a vertical quote the way the editor writes it',
  $q$ update quotes.quotes set content = '{"layout":"verticals","items":[
        {"id":"a","vertical":"venue","name":"x","desc":"","qty":1,"price":1000},
        {"id":"b","vertical":"food","name":"y","desc":"","qty":2.5,"price":99.9}],
        "vatRate":0.18,"discountPct":10,"depositPct":30,"tweaks":{"showVat":true},
        "terms":"","cancellation":""}'
      where id = 'cccccccc-0000-0000-0000-0000000000b2' $q$);
select pg_temp.assert_num('totals: the editor''s quote stores its total to the agora',
  (select final_price from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000000b2'), 1327.23);
select pg_temp.assert_ok('totals: an old flat quote still takes a price written as text',
  $q$ update quotes.quotes set content = '{"items":[{"qty":"1","price":"1,250 ₪"}],"tweaks":{"showVat":false}}'
      where id = 'cccccccc-0000-0000-0000-0000000000b2' $q$);
select pg_temp.assert_num('totals: ...read the way the old page read it',
  (select final_price from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000000b2'), 1250);

alter table quotes.quotes enable trigger quotes_quotes_layout_stays;
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');

-- what a new quote starts with is in the settings row (62 §6)
select pg_temp.assert_rows('settings: the quote defaults carry the deposit, the VAT rate and both texts',
  $q$ select 1 from quotes.settings
      where quote_defaults ?& array['depositPct', 'vatRate', 'terms', 'cancellation']
        and jsonb_typeof(quote_defaults -> 'depositPct') = 'number'
        and length(quote_defaults ->> 'terms') > 0 $q$, 1);

-- ---------------------------------------------------------------------
--  The contract is built in the database (64_quotes_contract_template.sql).
--  Savepoint: the template written here and the contracts built from it must
--  not reach the sections below.
-- ---------------------------------------------------------------------
reset role;
do $$
declare bad text;
  helpers text[] := array['quotes.is_text(jsonb,integer,integer)', 'quotes.contract_quote_keys()',
                          'quotes.fact_text_ok(jsonb)', 'quotes.assert_clauses(jsonb)',
                          'quotes.assert_template_facts(jsonb)', 'quotes.assert_contract_template(jsonb)',
                          'quotes.check_contract_template()', 'quotes.contract_quote_facts(quotes.quotes)',
                          'quotes.contract_appendix(quotes.quotes)', 'quotes.refreshed_content(jsonb,quotes.quotes)'];
  doors   text[] := array['quotes.generate_contract(uuid,text)', 'quotes.save_contract_text(uuid,jsonb,jsonb)'];
begin
  select string_agg(r || ' → ' || f, ', ') into bad
  from unnest(array['anon', 'authenticated']) r, unnest(helpers) f
  where has_function_privilege(r, f, 'execute');
  if bad is not null then
    raise exception 'FAIL: a contract helper is executable by a client role: %', bad;
  end if;
  select string_agg(f, ', ') into bad from unnest(doors) f
  where has_function_privilege('anon', f, 'execute') or not has_function_privilege('authenticated', f, 'execute');
  if bad is not null then
    raise exception 'FAIL: a contract function is open to anon, or closed to a signed-in user: %', bad;
  end if;
  -- an overload left behind by an older version of the file would be a function nobody checks
  select string_agg(p.oid::regprocedure::text, ', ') into bad
  from pg_proc p
  where p.pronamespace = 'quotes'::regnamespace
    and p.proname in ('is_text', 'contract_quote_keys', 'fact_text_ok',
                      'assert_clauses', 'assert_template_facts', 'assert_contract_template',
                      'check_contract_template', 'contract_quote_facts', 'contract_appendix',
                      'generate_contract', 'save_contract_text')
    and p.oid::regprocedure::text <> all (helpers || doors);
  if bad is not null then
    raise exception 'FAIL: a contract function has an overload the matrix does not check: %', bad;
  end if;
  -- reading a contract is the select policy's alone: no FOR ALL policy on the table
  select string_agg(policyname || ' (' || cmd || ')', ', ') into bad from pg_policies
  where schemaname = 'quotes' and tablename = 'contracts' and cmd in ('ALL', 'SELECT') and policyname <> 'quotes_contracts_select';
  if bad is not null then
    raise exception 'FAIL: a policy other than quotes_contracts_select lets a role read contracts: %', bad;
  end if;
  raise notice 'ok: the contract helpers are closed to clients; the two doors are open to a signed-in user only';
end $$;
select pg_temp.assert_rows('contract template: seeded with clauses, in the customer page''s words',
  $q$ select 1 from quotes.settings
      where jsonb_array_length(contract_template -> 'clauses') >= 1
        and contract_template ->> 'company' <> ''
        and contract_template::text !~ 'המשכיר|השוכר|טבלת הפרטים' $q$, 1);

-- The template's rules, held to the same vectors as the owner screens' mirror:
-- app-src/src/modules/quotes/contract.test.ts reads the dollar-quoted block
-- tagged `templates` below (the tag appears nowhere else in this file). Each
-- vector is the base template with edits: [path, value], where a value
-- {"$repeat": n} is n x's and {"$copies": n, "id": field} is n copies of the
-- list's first element, its id field suffixed 1..n. "reserved" is the list of
-- keys the quote fills; every one of them is refused as a template line's key.
create function pg_temp.expand_template(base jsonb, edits jsonb) returns jsonb language plpgsql as $$
declare t jsonb := base; e jsonb; path text[]; v jsonb; first jsonb;
begin
  for e in select * from jsonb_array_elements(coalesce(edits, '[]')) loop
    path := string_to_array(e ->> 0, '.');
    v := e -> 1;
    if jsonb_typeof(v) = 'object' and v ? '$repeat' then
      v := to_jsonb(repeat('x', (v ->> '$repeat')::int));
    elsif jsonb_typeof(v) = 'object' and v ? '$copies' then
      first := t #> path -> 0;
      v := (select jsonb_agg(jsonb_set(first, array[v ->> 'id'], to_jsonb((first ->> (v ->> 'id')) || i)) order by i)
            from generate_series(1, (v ->> '$copies')::int) i);
    end if;
    t := jsonb_set(t, path, v);
  end loop;
  return t;
end $$;
create function pg_temp.template_refused(t jsonb) returns boolean language plpgsql as $$
begin
  perform quotes.assert_contract_template(t);
  return false;
exception when raise_exception then
  return true;
end $$;
create function pg_temp.assert_templates(spec jsonb) returns void language plpgsql as $$
declare v jsonb; k text; n int := 0;
begin
  if quotes.contract_quote_keys() is distinct from
     (select array_agg(r.key order by r.o) from jsonb_array_elements_text(spec -> 'reserved') with ordinality r(key, o)) then
    raise exception 'FAIL: template vectors — "reserved" is not quotes.contract_quote_keys()';
  end if;
  for v in select * from jsonb_array_elements(spec -> 'vectors') loop
    if pg_temp.template_refused(pg_temp.expand_template(spec -> 'base', v -> 'edits')) = (v ->> 'ok')::boolean then
      raise exception 'FAIL: template vector — % — expected %', v ->> 'name',
        case when (v ->> 'ok')::boolean then 'stored' else 'refused' end;
    end if;
    n := n + 1;
  end loop;
  for k in select * from jsonb_array_elements_text(spec -> 'reserved') loop
    if not pg_temp.template_refused(jsonb_set(spec -> 'base', '{facts,0,key}', to_jsonb(k))) then
      raise exception 'FAIL: template vector — a line keyed % is stored', k;
    end if;
  end loop;
  raise notice 'ok: quotes.assert_contract_template agrees with % template vectors and % reserved keys',
    n, jsonb_array_length(spec -> 'reserved');
end $$;

select pg_temp.assert_templates($templates$
{"reserved": ["customer", "phone", "email", "eventDate", "hours", "eventType", "guests", "price", "paymentTerms"],
 "base": {"company": "c", "signer": "", "declaration": "d",
          "clauses": [{"id": "a", "title": "t", "text": "x"}],
          "facts": [{"key": "cap", "label": "l", "value": "", "note": ""}]},
 "vectors": [
  {"name": "the base", "ok": true},
  {"name": "company at its limit", "ok": true, "edits": [["company", {"$repeat": 200}]]},
  {"name": "company over it", "ok": false, "edits": [["company", {"$repeat": 201}]]},
  {"name": "company of spaces", "ok": false, "edits": [["company", "   "]]},
  {"name": "signer at its limit", "ok": true, "edits": [["signer", {"$repeat": 120}]]},
  {"name": "signer over it", "ok": false, "edits": [["signer", {"$repeat": 121}]]},
  {"name": "declaration at its limit", "ok": true, "edits": [["declaration", {"$repeat": 2000}]]},
  {"name": "declaration over it", "ok": false, "edits": [["declaration", {"$repeat": 2001}]]},
  {"name": "no declaration", "ok": false, "edits": [["declaration", ""]]},
  {"name": "no clauses", "ok": false, "edits": [["clauses", []]]},
  {"name": "clauses at their limit", "ok": true, "edits": [["clauses", {"$copies": 60, "id": "id"}]]},
  {"name": "clauses over it", "ok": false, "edits": [["clauses", {"$copies": 61, "id": "id"}]]},
  {"name": "clause title at its limit", "ok": true, "edits": [["clauses.0.title", {"$repeat": 200}]]},
  {"name": "clause title over it", "ok": false, "edits": [["clauses.0.title", {"$repeat": 201}]]},
  {"name": "clause title of spaces", "ok": false, "edits": [["clauses.0.title", "   "]]},
  {"name": "clause text at its limit", "ok": true, "edits": [["clauses.0.text", {"$repeat": 8000}]]},
  {"name": "clause text over it", "ok": false, "edits": [["clauses.0.text", {"$repeat": 8001}]]},
  {"name": "no clause text", "ok": false, "edits": [["clauses.0.text", ""]]},
  {"name": "clause id at its limit", "ok": true, "edits": [["clauses.0.id", {"$repeat": 40}]]},
  {"name": "clause id over it", "ok": false, "edits": [["clauses.0.id", {"$repeat": 41}]]},
  {"name": "clause id in capitals", "ok": false, "edits": [["clauses.0.id", "A"]]},
  {"name": "clause id with a space", "ok": false, "edits": [["clauses.0.id", "a b"]]},
  {"name": "clause id of the alphabet's marks", "ok": true, "edits": [["clauses.0.id", "a_b-9"]]},
  {"name": "two clauses under one id", "ok": false, "edits": [["clauses", {"$copies": 2, "id": "id"}], ["clauses.1.id", "a1"]]},
  {"name": "no lines", "ok": true, "edits": [["facts", []]]},
  {"name": "lines at their limit", "ok": true, "edits": [["facts", {"$copies": 30, "id": "key"}]]},
  {"name": "lines over it", "ok": false, "edits": [["facts", {"$copies": 31, "id": "key"}]]},
  {"name": "no line label", "ok": false, "edits": [["facts.0.label", ""]]},
  {"name": "line label at its limit", "ok": true, "edits": [["facts.0.label", {"$repeat": 120}]]},
  {"name": "line label over it", "ok": false, "edits": [["facts.0.label", {"$repeat": 121}]]},
  {"name": "line value at its limit", "ok": true, "edits": [["facts.0.value", {"$repeat": 300}]]},
  {"name": "line value over it", "ok": false, "edits": [["facts.0.value", {"$repeat": 301}]]},
  {"name": "line note at its limit", "ok": true, "edits": [["facts.0.note", {"$repeat": 300}]]},
  {"name": "line note over it", "ok": false, "edits": [["facts.0.note", {"$repeat": 301}]]},
  {"name": "line key at its limit", "ok": true, "edits": [["facts.0.key", {"$repeat": 40}]]},
  {"name": "line key over it", "ok": false, "edits": [["facts.0.key", {"$repeat": 41}]]},
  {"name": "line key starting with a digit", "ok": false, "edits": [["facts.0.key", "1x"]]},
  {"name": "line key with an underscore", "ok": true, "edits": [["facts.0.key", "x_1"]]},
  {"name": "line key like a reserved one, not one", "ok": true, "edits": [["facts.0.key", "customerName"]]},
  {"name": "two lines under one key", "ok": false, "edits": [["facts", {"$copies": 2, "id": "key"}], ["facts.1.key", "cap1"]]}
 ]}
$templates$::jsonb);

savepoint quotes_contract;
insert into quotes.quotes (id, quote_number, customer_name, phone, email, event_type, event_date, hours, guests,
                           created_by, content)
values ('cccccccc-0000-0000-0000-0000000000e1', 'RLS-TEST-CT', 'rls-test contract', '050-0000000',
        'rls-test@levyam.test', 'rls-test event', '2027-03-05', '10:00–14:00', '25',
        'aaaaaaaa-0000-0000-0000-000000000001',
        '{"layout":"verticals","items":[{"id":"a","vertical":"venue","name":"x","desc":"","qty":1,"price":1000}],
          "vatRate":0.18,"depositPct":30,"tweaks":{"showVat":true},"terms":"","cancellation":""}'),
       ('cccccccc-0000-0000-0000-0000000000e2', 'RLS-TEST-CT-OLD', 'rls-test old contract', '', '', '',
        null, '', '', 'aaaaaaaa-0000-0000-0000-000000000001', '{}'),
       ('cccccccc-0000-0000-0000-0000000000e3', 'RLS-TEST-CT-NONE', 'rls-test no contract', '', '', '',
        null, '', '', 'aaaaaaaa-0000-0000-0000-000000000001', '{}');
-- a contract the old client wrote: no "v", its own shape
insert into quotes.contracts (id, quote_id, content)
values ('cccccccc-0000-0000-0000-0000000000e4', 'cccccccc-0000-0000-0000-0000000000e2',
        '{"data":{"customer":"rls-test old contract"},"clauses":[{"id":"k1","title":"t","text":"x"}],"fields":[]}');
-- a quote that holds every detail fills a line for each reserved key, in the list's order
select pg_temp.assert_rows('contract: the quote''s lines are quotes.contract_quote_keys(), in order',
  $q$ select 1 from quotes.quotes q
      where q.id = 'cccccccc-0000-0000-0000-0000000000e1'
        and (select array_agg(f ->> 'key' order by ord)
             from jsonb_array_elements(quotes.contract_quote_facts(q)) with ordinality e(f, ord))
            = quotes.contract_quote_keys() $q$, 1);

select pg_temp.become_anon();
select pg_temp.assert_denied('anon cannot build a contract',
  $q$ select quotes.generate_contract('cccccccc-0000-0000-0000-0000000000e1') $q$);
select pg_temp.assert_denied('anon cannot edit a contract''s text',
  $q$ select quotes.save_contract_text('cccccccc-0000-0000-0000-0000000000e4', '[]', '[]') $q$);

select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000003');
select pg_temp.assert_raises('staff: cannot build a contract (no quotes.contracts)',
  $q$ select quotes.generate_contract('cccccccc-0000-0000-0000-0000000000e1') $q$, '(quotes.contracts)');
select pg_temp.assert_raises('staff: cannot edit a contract''s text',
  $q$ select quotes.save_contract_text('cccccccc-0000-0000-0000-0000000000e4', '[]', '[]') $q$, '(quotes.contracts)');
select pg_temp.assert_noop('staff: cannot change the contract template',
  $q$ update quotes.settings set contract_template = '{}' $q$);

select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
-- a template that is not the shape is refused, whoever writes it
select pg_temp.assert_raises('template: a key the template does not have is refused',
  $q$ update quotes.settings set contract_template = '{"company":"c","signer":"","declaration":"d","facts":[],
        "clauses":[{"id":"a","title":"t","text":"x"}],"ownerSignature":"data:image/png;base64,AAAA"}' $q$,
  'תבנית ההסכם צריכה');
select pg_temp.assert_raises('template: ...and a missing company name',
  $q$ update quotes.settings set contract_template = '{"company":"  ","signer":"","declaration":"d","facts":[],
        "clauses":[{"id":"a","title":"t","text":"x"}]}' $q$, 'תבנית ההסכם צריכה');
select pg_temp.assert_raises('template: ...and no clauses at all',
  $q$ update quotes.settings set contract_template =
        '{"company":"c","signer":"","declaration":"d","facts":[],"clauses":[]}' $q$, 'בין סעיף אחד ל-60');
select pg_temp.assert_raises('template: ...and a clause with a field of its own',
  $q$ update quotes.settings set contract_template = '{"company":"c","signer":"","declaration":"d","facts":[],
        "clauses":[{"id":"a","title":"t","text":"x","html":"<b>"}]}' $q$, 'סעיף בהסכם צריך כותרת');
select pg_temp.assert_raises('template: ...and a clause whose title is only spaces',
  $q$ update quotes.settings set contract_template = '{"company":"c","signer":"","declaration":"d","facts":[],
        "clauses":[{"id":"a","title":"   ","text":"x"}]}' $q$, 'סעיף בהסכם צריך כותרת');
select pg_temp.assert_raises('template: ...and two clauses under one id',
  $q$ update quotes.settings set contract_template = '{"company":"c","signer":"","declaration":"d","facts":[],
        "clauses":[{"id":"a","title":"t","text":"x"},{"id":"a","title":"t2","text":"y"}]}' $q$, 'שני סעיפים בהסכם');
select pg_temp.assert_raises('template: ...and a line posing as one the quote fills',
  $q$ update quotes.settings set contract_template = '{"company":"c","signer":"","declaration":"d",
        "clauses":[{"id":"a","title":"t","text":"x"}],
        "facts":[{"key":"price","label":"התמורה","value":"1","note":""}]}' $q$, 'שורה בעיקרי ההסכם צריכה');
select pg_temp.assert_raises('template: ...and two lines under one key',
  $q$ update quotes.settings set contract_template = '{"company":"c","signer":"","declaration":"d",
        "clauses":[{"id":"a","title":"t","text":"x"}],
        "facts":[{"key":"cap","label":"l","value":"1","note":""},{"key":"cap","label":"m","value":"2","note":""}]}' $q$,
  'שתי שורות בעיקרי ההסכם');
select pg_temp.assert_ok('manager: saves a template (quotes.settings)',
  $q$ update quotes.settings set contract_template = '{"company":"rls-test בע״מ","signer":"rls signer",
        "declaration":"rls declaration",
        "clauses":[{"id":"a","title":"T1","text":"X1"},{"id":"b","title":"T2","text":"X2"}],
        "facts":[{"key":"cap","label":"תקרה","value":"30","note":"n"}]}' $q$);

-- building
select pg_temp.assert_raises('contract: a quote that does not exist is refused',
  $q$ select quotes.generate_contract('cccccccc-0000-0000-0000-0000000000ef') $q$, 'ההצעה לא נמצאה');
select pg_temp.assert_ok('manager: builds a contract from the template and the quote',
  $q$ select quotes.generate_contract('cccccccc-0000-0000-0000-0000000000e1') $q$);
select pg_temp.assert_rows('contract: version 2, a draft, numbered after its quote, the template''s clauses',
  $q$ select 1 from quotes.contracts
      where quote_id = 'cccccccc-0000-0000-0000-0000000000e1' and contract_number = 'C-RLS-TEST-CT'
        and status = 'draft' and content -> 'v' = '2'
        and content ->> 'company' = 'rls-test בע״מ' and content ->> 'customer' = 'rls-test contract'
        and content ->> 'signer' = 'rls signer' and content ->> 'declaration' = 'rls declaration'
        and jsonb_array_length(content -> 'clauses') = 2 and content #>> '{clauses,1,text}' = 'X2' $q$, 1);
select pg_temp.assert_raises('contract: a second contract for the quote is refused, the first left alone',
  $q$ select quotes.generate_contract('cccccccc-0000-0000-0000-0000000000e1', 'create') $q$, 'כבר יש הסכם');
select pg_temp.assert_raises('contract: a way of building the function does not know is refused',
  $q$ select quotes.generate_contract('cccccccc-0000-0000-0000-0000000000e1', 'replace') $q$, 'אופן בנייה לא מוכר');
select pg_temp.assert_raises('contract: a quote with no contract has nothing to rebuild',
  $q$ select quotes.generate_contract('cccccccc-0000-0000-0000-0000000000e3', 'rebuild') $q$, 'אין הסכם עדיין');
select pg_temp.assert_rows('contract: Lev Yam''s signature is not copied into it',
  $q$ select 1 from quotes.contracts
      where quote_id = 'cccccccc-0000-0000-0000-0000000000e1' and content::text ~ 'ownerSignature|data:image' $q$, 0);
select pg_temp.assert_rows('contract: the quote''s lines come first, then the template''s, each marked',
  $q$ select 1 from quotes.contracts c
      where quote_id = 'cccccccc-0000-0000-0000-0000000000e1'
        and (select array_agg(f ->> 'key' order by ord)
             from jsonb_array_elements(c.content -> 'facts') with ordinality e(f, ord))
            = array['customer','phone','email','eventDate','hours','eventType','guests','price','paymentTerms','cap']
        and (select array_agg(f ->> 'src' order by ord)
             from jsonb_array_elements(c.content -> 'facts') with ordinality e(f, ord))
            = array['quote','quote','quote','quote','quote','quote','quote','quote','quote','template'] $q$, 1);
select pg_temp.assert_rows('contract: the date, the price and the payment terms read as the contract writes them',
  $q$ select 1 from quotes.contracts c join quotes.quotes q on q.id = c.quote_id
      where q.id = 'cccccccc-0000-0000-0000-0000000000e1'
        and exists (select 1 from jsonb_array_elements(c.content -> 'facts') f
                    where f ->> 'key' = 'eventDate' and f ->> 'value' = '05/03/2027')
        and exists (select 1 from jsonb_array_elements(c.content -> 'facts') f
                    where f ->> 'key' = 'price'
                      and f ->> 'value' = to_char(q.final_price, 'FM999,999,990') || ' ₪ (כולל מע״מ)')
        and exists (select 1 from jsonb_array_elements(c.content -> 'facts') f
                    where f ->> 'key' = 'paymentTerms'
                      and f ->> 'value' = 'מקדמה 30% בהזמנה, היתרה ביום האירוע') $q$, 1);
select pg_temp.assert_rows('contract: the appendix is the quote as it stood',
  $q$ select 1 from quotes.contracts c join quotes.quotes q on q.id = c.quote_id
      where q.id = 'cccccccc-0000-0000-0000-0000000000e1'
        and c.content #>> '{appendix,quote_number}' = 'RLS-TEST-CT'
        and c.content #> '{appendix,content}' = q.content
        and (c.content #>> '{appendix,final_price}')::numeric = q.final_price
        and (c.content #>> '{appendix,deposit_pct}')::numeric = 30 $q$, 1);

-- the owner's edit of one contract
select pg_temp.assert_raises('contract text: a contract that does not exist is refused',
  $q$ select quotes.save_contract_text('cccccccc-0000-0000-0000-0000000000ef', '[]', '[]') $q$, 'ההסכם לא נמצא');
select pg_temp.assert_raises('contract text: no clauses is refused',
  $q$ select quotes.save_contract_text(id, '[]', '[]') from quotes.contracts
      where quote_id = 'cccccccc-0000-0000-0000-0000000000e1' $q$, 'בין סעיף אחד ל-60');
select pg_temp.assert_raises('contract text: a line the quote fills cannot be edited',
  $q$ select quotes.save_contract_text(id, '[{"id":"a","title":"T1","text":"X1"}]',
        '[{"key":"customer","value":"someone else","note":""}]') from quotes.contracts
      where quote_id = 'cccccccc-0000-0000-0000-0000000000e1' $q$, 'אפשר לשנות רק');
select pg_temp.assert_raises('contract text: ...nor a line the contract does not hold',
  $q$ select quotes.save_contract_text(id, '[{"id":"a","title":"T1","text":"X1"}]',
        '[{"key":"nope","value":"1","note":""}]') from quotes.contracts
      where quote_id = 'cccccccc-0000-0000-0000-0000000000e1' $q$, 'אפשר לשנות רק');
select pg_temp.assert_raises('contract text: ...nor a line''s name or origin',
  $q$ select quotes.save_contract_text(id, '[{"id":"a","title":"T1","text":"X1"}]',
        '[{"key":"cap","value":"1","note":"","src":"quote"}]') from quotes.contracts
      where quote_id = 'cccccccc-0000-0000-0000-0000000000e1' $q$, 'אפשר לשנות רק');
select pg_temp.assert_ok('manager: marks the contract sent',
  $q$ select quotes.set_contract_status(id, 'sent') from quotes.contracts where quote_id = 'cccccccc-0000-0000-0000-0000000000e1' $q$);
select pg_temp.assert_ok('manager: edits the contract''s clauses and a template line',
  $q$ select quotes.save_contract_text(id,
        '[{"id":"a","title":"T1","text":"X1 edited"},{"id":"new","title":"T3","text":"X3"}]',
        '[{"key":"cap","value":"45","note":"agreed"}]') from quotes.contracts
      where quote_id = 'cccccccc-0000-0000-0000-0000000000e1' $q$);
select pg_temp.assert_rows('contract text: stored, the other lines untouched, and a sent contract is a draft again',
  $q$ select 1 from quotes.contracts c
      where quote_id = 'cccccccc-0000-0000-0000-0000000000e1' and status = 'draft' and sent_date is null
        and content #>> '{clauses,0,text}' = 'X1 edited' and content #>> '{clauses,1,id}' = 'new'
        and jsonb_array_length(content -> 'facts') = 10
        and content #> '{facts,9}' = '{"key":"cap","label":"תקרה","value":"45","note":"agreed","src":"template"}'
        and content #>> '{facts,0,value}' = 'rls-test contract' $q$, 1);

-- the quote changed: refresh what it fills, keep the text
select pg_temp.assert_ok('manager: the quote changes',
  $q$ update quotes.quotes set customer_name = 'rls-test contract renamed', guests = ''
      where id = 'cccccccc-0000-0000-0000-0000000000e1' $q$);
select pg_temp.assert_ok('manager: marks the contract sent again',
  $q$ select quotes.set_contract_status(id, 'sent') from quotes.contracts where quote_id = 'cccccccc-0000-0000-0000-0000000000e1' $q$);
select pg_temp.assert_ok('manager: refreshes the contract from the quote, keeping its text',
  $q$ select quotes.generate_contract('cccccccc-0000-0000-0000-0000000000e1', 'refresh') $q$);
select pg_temp.assert_rows('contract: the quote''s lines and the appendix follow the quote; the edited text stays; a draft again',
  $q$ select 1 from quotes.contracts c
      where quote_id = 'cccccccc-0000-0000-0000-0000000000e1' and status = 'draft' and sent_date is null
        and content ->> 'customer' = 'rls-test contract renamed'
        and content #>> '{facts,0,value}' = 'rls-test contract renamed'
        and content #>> '{appendix,customer_name}' = 'rls-test contract renamed'
        and not exists (select 1 from jsonb_array_elements(content -> 'facts') f where f ->> 'key' = 'guests')
        and content #>> '{clauses,0,text}' = 'X1 edited'
        and content #> '{facts,8}' = '{"key":"cap","label":"תקרה","value":"45","note":"agreed","src":"template"}' $q$, 1);
select pg_temp.assert_ok('manager: builds it again from the template',
  $q$ select quotes.generate_contract('cccccccc-0000-0000-0000-0000000000e1', 'rebuild') $q$);
select pg_temp.assert_rows('contract: built again, the template''s text is back, and there is still one contract',
  $q$ select 1 from quotes.contracts c
      where quote_id = 'cccccccc-0000-0000-0000-0000000000e1'
        and content #>> '{clauses,0,text}' = 'X1' and jsonb_array_length(content -> 'clauses') = 2
        and content #>> '{facts,8,value}' = '30' $q$, 1);

-- a contract the old client wrote
select pg_temp.assert_raises('old contract: its text cannot be edited here',
  $q$ select quotes.save_contract_text('cccccccc-0000-0000-0000-0000000000e4',
        '[{"id":"a","title":"T1","text":"X1"}]', '[]') $q$, 'בתבנית הקודמת');
select pg_temp.assert_raises('old contract: ...nor refreshed keeping its text',
  $q$ select quotes.generate_contract('cccccccc-0000-0000-0000-0000000000e2', 'refresh') $q$, 'בתבנית הקודמת');
select pg_temp.assert_ok('manager: builds the old contract again, from the template',
  $q$ select quotes.generate_contract('cccccccc-0000-0000-0000-0000000000e2', 'rebuild') $q$);
select pg_temp.assert_rows('old contract: now version 2, same row, same number',
  $q$ select 1 from quotes.contracts
      where id = 'cccccccc-0000-0000-0000-0000000000e4' and contract_number = 'C-RLS-TEST-CT-OLD'
        and content -> 'v' = '2' and not content ? 'data' and not content ? 'fields' $q$, 1);

-- a signed contract (the seed's) is closed to both doors
select pg_temp.assert_raises('signed contract: cannot be built again',
  $q$ select quotes.generate_contract('cccccccc-0000-0000-0000-000000000001', 'rebuild') $q$, 'هذه الاتفاقية موقّعة');
select pg_temp.assert_raises('signed contract: ...nor refreshed',
  $q$ select quotes.generate_contract('cccccccc-0000-0000-0000-000000000001', 'refresh') $q$, 'هذه الاتفاقية موقّعة');
select pg_temp.assert_raises('signed contract: ...nor its text edited',
  $q$ select quotes.save_contract_text('cccccccc-0000-0000-0000-000000000002',
        '[{"id":"a","title":"T1","text":"X1"}]', '[]') $q$, 'هذه الاتفاقية موقّعة');

-- an empty template is stored, and nothing is built from it
select pg_temp.assert_ok('manager: empties the template',
  $q$ update quotes.settings set contract_template = '{}' $q$);
select pg_temp.assert_raises('contract: nothing is built from an empty template',
  $q$ select quotes.generate_contract('cccccccc-0000-0000-0000-0000000000e3') $q$, 'תבנית ההסכם ריקה');
select pg_temp.assert_rows('contract: ...and no row was left behind',
  $q$ select 1 from quotes.contracts where quote_id = 'cccccccc-0000-0000-0000-0000000000e3' $q$, 0);
select pg_temp.assert_ok('contract: a refresh that keeps the text needs no template',
  $q$ select quotes.generate_contract('cccccccc-0000-0000-0000-0000000000e1', 'refresh') $q$);
reset role;
rollback to savepoint quotes_contract;

-- a custom role with quotes.view only: reads the lists, cannot change them.
-- Savepoint: the extra user/role must not change counts asserted later.
reset role;
savepoint quotes_reader;
insert into auth.users (instance_id, id, aud, role, email, encrypted_password, banned_until,
                        created_at, updated_at)
values ('00000000-0000-0000-0000-000000000000', 'aaaaaaaa-0000-0000-0000-000000000007',
        'authenticated', 'authenticated', 'rls-test-quotesreader@levyam.test',
        extensions.crypt(gen_random_uuid()::text, extensions.gen_salt('bf')), 'infinity', now(), now());
insert into core.roles (key, label_he, label_ar) values ('rls-quotes-reader', 'בדיקה', 'اختبار');
insert into core.role_permissions (role_id, permission_id)
select r.id, p.id from core.roles r join core.permissions p on p.key = 'quotes.view'
where r.key = 'rls-quotes-reader';
insert into core.user_roles (user_id, role_id)
select 'aaaaaaaa-0000-0000-0000-000000000007', id from core.roles where key = 'rls-quotes-reader';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000007');
select pg_temp.assert_rows('quotes reader: sees the lead sources',
  $q$ select 1 from quotes.lead_sources where id = 'cccccccc-0000-0000-0000-0000000000c1' $q$, 1);
select pg_temp.assert_denied('quotes reader: cannot add a lead source (needs quotes.settings)',
  $q$ insert into quotes.lead_sources (label) values ('rls-test nope') $q$);
select pg_temp.assert_noop('quotes reader: cannot rename a saved item',
  $q$ update quotes.catalog_items set name = 'x' where name = 'rls-test item 2' $q$);
select pg_temp.assert_rows('quotes reader: reads the contract template',
  $q$ select 1 from quotes.settings where contract_template <> '{}' $q$, 1);
select pg_temp.assert_noop('quotes reader: cannot change the contract template (needs quotes.settings)',
  $q$ update quotes.settings set contract_template = '{}' $q$);
select pg_temp.assert_raises('quotes reader: cannot build a contract (needs quotes.contracts)',
  $q$ select quotes.generate_contract('cccccccc-0000-0000-0000-0000000000b1') $q$, '(quotes.contracts)');
-- the other way round: contracts without quotes.view must not read a quote through its contract
reset role;
delete from core.role_permissions
where role_id = (select id from core.roles where key = 'rls-quotes-reader');
insert into core.role_permissions (role_id, permission_id)
select r.id, p.id from core.roles r join core.permissions p on p.key = 'quotes.contracts'
where r.key = 'rls-quotes-reader';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000007');
select pg_temp.assert_raises('contracts without quotes.view: cannot build a contract, which reads the whole quote',
  $q$ select quotes.generate_contract('cccccccc-0000-0000-0000-000000000003'::uuid) $q$, '(quotes.view)');
select pg_temp.assert_rows('contracts without quotes.view: reads no contract',
  $q$ select 1 from quotes.contracts $q$, 0);
select pg_temp.assert_denied('contracts without quotes.view: ...nor through an update that returns it',
  $q$ update quotes.contracts set status = status where id = 'cccccccc-0000-0000-0000-000000000002' returning content $q$);
select pg_temp.assert_raises('contracts without quotes.view: cannot mark a contract sent, which returns it whole',
  $q$ select quotes.set_contract_status('cccccccc-0000-0000-0000-000000000002'::uuid, 'sent') $q$, '(quotes.view)');
select pg_temp.assert_raises('contracts without quotes.view: cannot edit a contract''s text, which returns it whole',
  $q$ select quotes.save_contract_text('cccccccc-0000-0000-0000-000000000002'::uuid, '[]', '[]') $q$, '(quotes.view)');
reset role;
rollback to savepoint quotes_reader;

-- =====================================================================
--  SHARING — published versions and the private link (65_quotes_share.sql).
--  The link functions are the Edge Function's alone (service_role); the
--  owner's three doors need quotes.manage and quotes.view. Every link call
--  below passes a fresh address, so only the rate section meets a cap.
-- =====================================================================
reset role;
savepoint quotes_share;
-- the Israeli date, as quotes.local_today() reads it (a helper no client may call)
create function pg_temp.il_today() returns date language sql stable as $$
  select (now() at time zone 'Asia/Jerusalem')::date
$$;
do $$
declare
  helpers text[] := array['quotes.version_immutable()', 'quotes.local_today()', 'quotes.new_link_token()',
                          'quotes.version_doc(quotes.quotes)', 'quotes.link_take(text,integer)',
                          'quotes.jstr(jsonb)', 'quotes.share_closed(quotes.quotes)', 'quotes.version_doc_problem(jsonb)',
                          'quotes.link_open(text,text,integer)'];
  doors   text[] := array['quotes.publish_version(uuid,integer,text)', 'quotes.set_share_link(uuid,text)',
                          'quotes.extend_validity(uuid,date)', 'quotes.version_changes(uuid)'];
  links   text[] := array['quotes.link_view(text,text)', 'quotes.link_seen(text,text,integer)'];
  bad     text;
begin
  select string_agg(f, ', ') into bad from unnest(helpers || links) f
  where has_function_privilege('anon', f, 'execute') or has_function_privilege('authenticated', f, 'execute');
  if bad is not null then
    raise exception 'FAIL: a sharing helper or link function is executable by a client role: %', bad;
  end if;
  select string_agg(f, ', ') into bad from unnest(doors) f
  where has_function_privilege('anon', f, 'execute') or not has_function_privilege('authenticated', f, 'execute');
  if bad is not null then
    raise exception 'FAIL: an owner door is open to anon, or closed to a signed-in user: %', bad;
  end if;
  select string_agg(f, ', ') into bad from unnest(links) f
  where not has_function_privilege('service_role', f, 'execute');
  if bad is not null then
    raise exception 'FAIL: a link function is closed to the Edge Function: %', bad;
  end if;
  select string_agg(p.oid::regprocedure::text, ', ') into bad
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'quotes'
    and p.proname in ('publish_version', 'set_share_link', 'extend_validity', 'version_changes', 'link_view', 'link_seen', 'link_open')
    and p.oid::regprocedure::text <> all (doors || links || array['quotes.link_open(text,text,integer)']);
  if bad is not null then
    raise exception 'FAIL: a sharing function has an overload the matrix does not check: %', bad;
  end if;
  select string_agg(t || ':' || r || ':' || priv, ', ') into bad
  from unnest(array['quotes.quote_versions', 'quotes.share_links', 'quotes.link_rate']) t,
       unnest(array['anon', 'authenticated']) r,
       unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']) priv
  where has_table_privilege(r, t, priv)
    and not (r = 'authenticated' and priv = 'SELECT' and t in ('quotes.quote_versions', 'quotes.share_links'));
  if bad is not null then
    raise exception 'FAIL: a sharing table is writable, or link_rate readable, by a client role: %', bad;
  end if;
  select string_agg(c.relname, ', ') into bad from pg_class c
  where c.oid in ('quotes.quote_versions'::regclass, 'quotes.share_links'::regclass, 'quotes.link_rate'::regclass)
    and not c.relrowsecurity;
  if bad is not null then
    raise exception 'FAIL: RLS is off on %', bad;
  end if;
  if exists (select 1 from pg_policies where schemaname = 'quotes'
             and tablename in ('quote_versions', 'share_links', 'link_rate') and cmd <> 'SELECT') then
    raise exception 'FAIL: a sharing table has a client write policy';
  end if;
  if exists (select 1 from pg_policies where schemaname = 'quotes' and tablename = 'link_rate') then
    raise exception 'FAIL: link_rate has a policy';
  end if;
  -- the Edge Function's role reaches the two link functions and nothing else of the module
  -- has_*_privilege counts grants to PUBLIC and column grants too (the role bypasses RLS: any
  -- privilege on a table would be a read of all of it)
  select string_agg(c.oid::regclass::text, ', ') into bad
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'quotes' and (
    (c.relkind in ('r', 'p', 'v', 'm', 'f')
       and (has_table_privilege('service_role', c.oid, 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
            or has_any_column_privilege('service_role', c.oid, 'SELECT,INSERT,UPDATE,REFERENCES')))
    or (c.relkind = 'S' and has_sequence_privilege('service_role', c.oid, 'USAGE,SELECT,UPDATE')));
  if bad is not null then
    raise exception 'FAIL: service_role holds a privilege on a quotes table: %', bad;
  end if;
  if has_schema_privilege('service_role', 'quotes', 'CREATE') then
    raise exception 'FAIL: service_role can create objects in the quotes schema';
  end if;
  select string_agg(p.oid::regprocedure::text, ', ') into bad
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'quotes' and has_function_privilege('service_role', p.oid, 'execute')
    and p.oid not in ('quotes.link_view(text,text)'::regprocedure, 'quotes.link_seen(text,text,integer)'::regprocedure,
                      -- the conversation's two (66_quotes_comments.sql)
                      'quotes.link_comment(text,text,integer,text,text,text)'::regprocedure,
                      'quotes.link_request(text,text,integer,text,text,text)'::regprocedure,
                      -- the agreement's (67_quotes_agreement.sql)
                      'quotes.link_approve(text,text,integer,text)'::regprocedure,
                      -- the signing's (68_quotes_signing.sql)
                      'quotes.link_sign(text,text,integer,text,text,text,jsonb,text,text)'::regprocedure);
  if bad is not null then
    raise exception 'FAIL: service_role can run a quotes function besides the link functions: %', bad;
  end if;
  raise notice 'ok: the sharing helpers and the link functions are closed to clients; the doors are open to a signed-in user; the tables are read-only to clients';
end $$;

-- a vertical quote with a phone and an e-mail, an old flat one, an empty one
insert into quotes.quotes (id, quote_number, customer_name, contact_person, phone, email, event_type,
                           event_date, guests, hours, content)
values ('cccccccc-0000-0000-0000-0000000005a1', 'RLS-TEST-SH', 'rls-test share', 'rls contact',
        '050-1111111', 'rls@share.test', 'יום צוות', current_date + 20, '25', '09:00–16:00',
        '{"layout":"verticals","items":[
           {"id":"l1","vertical":"venue","name":"rls venue","desc":"d","qty":1,"price":100},
           {"id":"l2","vertical":"food","name":"rls food","desc":"","qty":"2","price":10}],
          "vatRate":0.18,"discountPct":0,"depositPct":30,"tweaks":{"showVat":true},"terms":"t","cancellation":"c"}'),
       ('cccccccc-0000-0000-0000-0000000005a2', 'RLS-TEST-SH-FLAT', 'rls-test flat', '', '', '', '', null, '', '',
        '{"items":[{"id":"a","desc":"x","qty":"1","price":"5"}]}'),
       ('cccccccc-0000-0000-0000-0000000005a3', 'RLS-TEST-SH-EMPTY', 'rls-test empty', '', '', '', '', null, '', '',
        '{"layout":"verticals","items":[]}');
update quotes.settings set sharing_enabled = false, validity_days = 14;

select pg_temp.become_anon();
select pg_temp.assert_denied('anon cannot read a published version',
  $q$ select 1 from quotes.quote_versions $q$);
select pg_temp.assert_denied('anon cannot call the link function',
  $q$ select quotes.link_view('AAAAAAAAAAAAAAAAAAAAAA', '') $q$);
select pg_temp.assert_denied('anon cannot publish',
  $q$ select quotes.publish_version('cccccccc-0000-0000-0000-0000000005a1', 0) $q$);

select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000003');
select pg_temp.assert_raises('staff: cannot publish (no quotes.manage)',
  $q$ select quotes.publish_version('cccccccc-0000-0000-0000-0000000005a1', 0) $q$, '(quotes.manage)');
select pg_temp.assert_raises('staff: cannot ask what a new version would change',
  $q$ select quotes.version_changes('cccccccc-0000-0000-0000-0000000005a1') $q$, '(quotes.manage)');
select pg_temp.assert_raises('staff: cannot make a link',
  $q$ select quotes.set_share_link('cccccccc-0000-0000-0000-0000000005a1', 'create') $q$, '(quotes.manage)');
select pg_temp.assert_raises('staff: cannot extend a quote''s validity',
  $q$ select quotes.extend_validity('cccccccc-0000-0000-0000-0000000005a1', current_date + 3) $q$, '(quotes.manage)');

select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000001');
select pg_temp.assert_denied('owner (a client JWT): cannot call the link function',
  $q$ select quotes.link_view('AAAAAAAAAAAAAAAAAAAAAA', '') $q$);
select pg_temp.assert_denied('owner: ...nor say a version was seen',
  $q$ select quotes.link_seen('AAAAAAAAAAAAAAAAAAAAAA', '', 1) $q$);
select pg_temp.assert_denied('owner: ...nor the helper behind both',
  $q$ select quotes.link_open('AAAAAAAAAAAAAAAAAAAAAA', '', null) $q$);
select pg_temp.assert_denied('owner: cannot write a version directly',
  $q$ insert into quotes.quote_versions (quote_id, version, doc)
      values ('cccccccc-0000-0000-0000-0000000005a1', 1, '{}') $q$);
select pg_temp.assert_denied('owner: ...nor a link',
  $q$ insert into quotes.share_links (quote_id, token)
      values ('cccccccc-0000-0000-0000-0000000005a1', 'AAAAAAAAAAAAAAAAAAAAAA') $q$);
select pg_temp.assert_denied('owner: ...nor read the rate counters',
  $q$ select 1 from quotes.link_rate $q$);

select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('publish: an old flat quote cannot be shared',
  $q$ select quotes.publish_version('cccccccc-0000-0000-0000-0000000005a2', 0) $q$, 'לפי תחומים');
select pg_temp.assert_raises('publish: ...nor a quote with no lines',
  $q$ select quotes.publish_version('cccccccc-0000-0000-0000-0000000005a3', 0) $q$, 'אין שורות');
select pg_temp.assert_raises('publish: a screen that expects a version that is not there is refused',
  $q$ select quotes.publish_version('cccccccc-0000-0000-0000-0000000005a1', 1) $q$, 'גרסה חדשה יותר');
select pg_temp.assert_raises('publish: a note longer than 300 characters is refused',
  $q$ select quotes.publish_version('cccccccc-0000-0000-0000-0000000005a1', 0, repeat('x', 301)) $q$, '300');
select pg_temp.assert_raises('link: none before a version is published',
  $q$ select quotes.set_share_link('cccccccc-0000-0000-0000-0000000005a1', 'create') $q$, 'פרסמו גרסה');
select pg_temp.assert_rows('changes: none before the first version',
  $q$ select 1 where quotes.version_changes('cccccccc-0000-0000-0000-0000000005a1') is null $q$, 1);
select pg_temp.assert_ok('manager: publishes the quote',
  $q$ select quotes.publish_version('cccccccc-0000-0000-0000-0000000005a1', 0, '  first  ') $q$);
select pg_temp.assert_rows('publish: version 1, the note trimmed, the quote sent and valid for 14 days',
  $q$ select 1 from quotes.quote_versions v join quotes.quotes q on q.id = v.quote_id
      where v.quote_id = 'cccccccc-0000-0000-0000-0000000005a1' and v.version = 1 and v.change_note = 'first'
        and q.status = 'sent' and q.valid_until = pg_temp.il_today() + 14 $q$, 1);
select pg_temp.assert_rows('publish: the version holds the details, the lines and the database''s totals — never the phone or the e-mail',
  $q$ select 1 from quotes.quote_versions v join quotes.quotes q on q.id = v.quote_id
      where v.quote_id = 'cccccccc-0000-0000-0000-0000000005a1'
        and v.doc ->> 'customer' = 'rls-test share' and v.doc ->> 'hours' = '09:00–16:00'
        and jsonb_array_length(v.doc -> 'lines') = 2 and v.doc #> '{lines,1,qty}' = '2'
        and (v.doc #>> '{totals,total}')::numeric = q.final_price and q.final_price = 141.6
        and not v.doc ? 'phone' and not v.doc ? 'email' and not v.doc ? 'notes'
        and position('050-1111111' in v.doc::text) = 0 and position('rls@share.test' in v.doc::text) = 0 $q$, 1);
select pg_temp.assert_rows('changes: none right after publishing',
  $q$ select 1 where quotes.version_changes('cccccccc-0000-0000-0000-0000000005a1') is null $q$, 1);
select pg_temp.assert_denied('manager: cannot change a published version',
  $q$ update quotes.quote_versions set doc = '{}' $q$);
select pg_temp.assert_raises('link: an action the function does not know is refused',
  $q$ select quotes.set_share_link('cccccccc-0000-0000-0000-0000000005a1', 'delete') $q$, 'פעולה לא מוכרת');
select pg_temp.assert_raises('link: there is nothing to switch off before one was made',
  $q$ select quotes.set_share_link('cccccccc-0000-0000-0000-0000000005a1', 'disable') $q$, 'אין קישור');
do $$
declare a text; b text;
begin
  select token into a from quotes.set_share_link('cccccccc-0000-0000-0000-0000000005a1', 'create');
  select token into b from quotes.set_share_link('cccccccc-0000-0000-0000-0000000005a1', 'create');
  if a !~ '^[A-Za-z0-9_-]{22}$' or a is distinct from b then
    raise exception 'FAIL: link: a second create replaced the token (% / %)', a, b;
  end if;
  raise notice 'ok: link: made once, 22 URL-safe characters; a second create returns the same link';
end $$;
select pg_temp.assert_rows('manager: reads the link (quotes.manage + quotes.view)',
  $q$ select 1 from quotes.share_links where quote_id = 'cccccccc-0000-0000-0000-0000000005a1' $q$, 1);
-- the working copy moves on; the customer keeps seeing version 1
select pg_temp.assert_ok('manager: edits the quote after publishing',
  $q$ update quotes.quotes set customer_name = 'rls-test share renamed'
      where id = 'cccccccc-0000-0000-0000-0000000005a1' $q$);
select pg_temp.assert_rows('changes: after an edit, version 1 against the quote now — never the phone or the e-mail',
  $q$ select 1 from quotes.version_changes('cccccccc-0000-0000-0000-0000000005a1') c
      where c #>> '{before,customer}' = 'rls-test share' and c #>> '{now,customer}' = 'rls-test share renamed'
        and position('050-1111111' in c::text) = 0 and position('rls@share.test' in c::text) = 0 $q$, 1);
select pg_temp.assert_raises('publish: a stale screen cannot publish over version 1',
  $q$ select quotes.publish_version('cccccccc-0000-0000-0000-0000000005a1', 0) $q$, 'גרסה חדשה יותר');

reset role;
select pg_temp.assert_raises('a published version is unchangeable even for the table''s owner',
  $q$ update quotes.quote_versions set change_note = 'x' $q$, 'אינה משתנה');

-- the link, as the Edge Function calls it. The counters start empty: a local stack keeps the
-- last ten minutes of real calls, and this block counts what its own calls write.
delete from quotes.link_rate;
create function pg_temp.lv(qid uuid) returns jsonb language sql as $$
  select quotes.link_view((select token from quotes.share_links where quote_id = qid), gen_random_uuid()::text)
$$;
select pg_temp.assert_rows('link: with sharing switched off, a real link answers like an unknown one',
  $q$ select 1 where pg_temp.lv('cccccccc-0000-0000-0000-0000000005a1') = '{"error":"not_found"}' $q$, 1);
select pg_temp.assert_rows('link: ...and switched off, nothing is written (no rate counter)',
  $q$ select 1 from quotes.link_rate $q$, 0);
update quotes.settings set sharing_enabled = true;
select pg_temp.assert_rows('link: opens version 1 — the published copy, not the working one',
  $q$ select 1 where pg_temp.lv('cccccccc-0000-0000-0000-0000000005a1') @>
        '{"state":"open","version":1,"note":"first","doc":{"customer":"rls-test share"}}'
      and pg_temp.lv('cccccccc-0000-0000-0000-0000000005a1') ->> 'validUntil' = (pg_temp.il_today() + 14)::text
      and position('050-1111111' in pg_temp.lv('cccccccc-0000-0000-0000-0000000005a1')::text) = 0 $q$, 1);
select pg_temp.assert_rows('link: an unknown token, a malformed one and none at all answer not_found',
  $q$ select 1 where quotes.link_view('AAAAAAAAAAAAAAAAAAAAAA', 'x1') = '{"error":"not_found"}'
      and quotes.link_view('short', 'x2') = '{"error":"not_found"}'
      and quotes.link_view(null, 'x3') = '{"error":"not_found"}'
      and quotes.link_view((select token from quotes.share_links where quote_id = 'cccccccc-0000-0000-0000-0000000005a1') || 'A', 'x4')
          = '{"error":"not_found"}' $q$, 1);
select pg_temp.assert_rows('link: "seen" of a version that is not the latest is stale; of the latest, recorded',
  $q$ select 1 where quotes.link_seen((select token from quotes.share_links where quote_id = 'cccccccc-0000-0000-0000-0000000005a1'), 'x5', 2)
          = '{"error":"stale"}'
      and quotes.link_seen((select token from quotes.share_links where quote_id = 'cccccccc-0000-0000-0000-0000000005a1'), 'x6', null)
          = '{"error":"not_found"}'
      and quotes.link_seen((select token from quotes.share_links where quote_id = 'cccccccc-0000-0000-0000-0000000005a1'), 'x7', 1)
          = '{"ok":true}' $q$, 1);
select pg_temp.assert_rows('link: the version seen is on the link',
  $q$ select 1 from quotes.share_links where quote_id = 'cccccccc-0000-0000-0000-0000000005a1'
      and seen_version = 1 and seen_at is not null $q$, 1);
set local role service_role;
select pg_temp.assert_ok('the Edge Function''s role calls the link function',
  $q$ select quotes.link_view('AAAAAAAAAAAAAAAAAAAAAA', 'x9') $q$);
select pg_temp.assert_denied('...and reads no table: the two functions are all it has',
  $q$ select 1 from quotes.share_links $q$);
select pg_temp.assert_denied('...nor calls the helper behind them',
  $q$ select quotes.link_open('AAAAAAAAAAAAAAAAAAAAAA', '', null) $q$);
reset role;

-- switching off, and replacing
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_ok('manager: switches the link off',
  $q$ select quotes.set_share_link('cccccccc-0000-0000-0000-0000000005a1', 'disable') $q$);
reset role;
select pg_temp.assert_rows('link: a switched-off link answers like an unknown one',
  $q$ select 1 where pg_temp.lv('cccccccc-0000-0000-0000-0000000005a1') = '{"error":"not_found"}' $q$, 1);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_ok('manager: switches it on again',
  $q$ select quotes.set_share_link('cccccccc-0000-0000-0000-0000000005a1', 'enable') $q$);
reset role;
create temp table rls_old_token as
  select token from quotes.share_links where quote_id = 'cccccccc-0000-0000-0000-0000000005a1';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_ok('manager: replaces the link',
  $q$ select quotes.set_share_link('cccccccc-0000-0000-0000-0000000005a1', 'replace') $q$);
select pg_temp.assert_ok('manager: publishes version 2',
  $q$ select quotes.publish_version('cccccccc-0000-0000-0000-0000000005a1', 1, '') $q$);
reset role;
select pg_temp.assert_rows('link: the old address is dead, the new one opens version 2 with the new name, nothing marked seen',
  $q$ select 1 from quotes.share_links l
      where l.quote_id = 'cccccccc-0000-0000-0000-0000000005a1' and l.enabled and l.seen_version is null
        and l.token <> (select token from rls_old_token)
        and quotes.link_view((select token from rls_old_token), 'x8') = '{"error":"not_found"}'
        and pg_temp.lv('cccccccc-0000-0000-0000-0000000005a1') @>
            '{"state":"open","version":2,"doc":{"customer":"rls-test share renamed"}}' $q$, 1);

-- what changed is counted from the version the customer opened, not from one they skipped
savepoint changes;
update quotes.quotes set guests = '26' where id = 'cccccccc-0000-0000-0000-0000000005a1';
update quotes.share_links set seen_version = 1 where quote_id = 'cccccccc-0000-0000-0000-0000000005a1';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_rows('changes: version 2 not opened — counted from version 1, which was',
  $q$ select 1 from quotes.version_changes('cccccccc-0000-0000-0000-0000000005a1') c
      where c #>> '{before,customer}' = 'rls-test share' and c #>> '{now,guests}' = '26' $q$, 1);
reset role;
update quotes.share_links set seen_version = null where quote_id = 'cccccccc-0000-0000-0000-0000000005a1';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_rows('changes: nothing opened — counted from the latest',
  $q$ select 1 from quotes.version_changes('cccccccc-0000-0000-0000-0000000005a1') c
      where c #>> '{before,customer}' = 'rls-test share renamed' $q$, 1);
reset role;
rollback to savepoint changes;

-- validity
update quotes.quotes set valid_until = pg_temp.il_today() - 1 where id = 'cccccccc-0000-0000-0000-0000000005a1';
select pg_temp.assert_rows('link: past its valid-until date the quote still opens, read-only (expired)',
  $q$ select 1 where pg_temp.lv('cccccccc-0000-0000-0000-0000000005a1') @> '{"state":"expired","version":2}' $q$, 1);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('publish: an expired quote is extended first',
  $q$ select quotes.publish_version('cccccccc-0000-0000-0000-0000000005a1', 2) $q$, 'תוקף ההצעה עבר');
select pg_temp.assert_ok('manager: the lazy sweep runs',
  $q$ select quotes.auto_expire() $q$);
select pg_temp.assert_rows('validity: the sweep expires a published quote past its date',
  $q$ select 1 from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000005a1' and status = 'expired' $q$, 1);
select pg_temp.assert_raises('validity: not to a day that has passed',
  $q$ select quotes.extend_validity('cccccccc-0000-0000-0000-0000000005a1', pg_temp.il_today() - 1) $q$, 'בין היום לשנה');
select pg_temp.assert_raises('validity: ...nor more than a year ahead',
  $q$ select quotes.extend_validity('cccccccc-0000-0000-0000-0000000005a1', pg_temp.il_today() + 366) $q$, 'בין היום לשנה');
select pg_temp.assert_ok('manager: extends the validity of the expired quote',
  $q$ select quotes.extend_validity('cccccccc-0000-0000-0000-0000000005a1', pg_temp.il_today() + 7) $q$);
select pg_temp.assert_rows('validity: extending reopens it — sent again, valid for a week',
  $q$ select 1 from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000005a1'
      and status = 'sent' and valid_until = pg_temp.il_today() + 7 $q$, 1);
select pg_temp.assert_ok('manager: extends a quote never published',
  $q$ select quotes.extend_validity('cccccccc-0000-0000-0000-0000000005a3', pg_temp.il_today() + 7) $q$);
reset role;
select pg_temp.assert_rows('link: an extended quote is open again',
  $q$ select 1 where pg_temp.lv('cccccccc-0000-0000-0000-0000000005a1') @> '{"state":"open"}' $q$, 1);
update quotes.quotes set sent_date = current_date - 30 where id = 'cccccccc-0000-0000-0000-0000000005a1';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select quotes.auto_expire();
reset role;
select pg_temp.assert_rows('validity: a published quote follows its date, not the seven-day rule',
  $q$ select 1 from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000005a1' and status = 'sent' $q$, 1);

-- what closes a link
update quotes.quotes set archived = true where id = 'cccccccc-0000-0000-0000-0000000005a1';
select pg_temp.assert_rows('link: an archived quote answers not_found',
  $q$ select 1 where pg_temp.lv('cccccccc-0000-0000-0000-0000000005a1') = '{"error":"not_found"}' $q$, 1);
update quotes.quotes set archived = false, event_date = current_date - 31 where id = 'cccccccc-0000-0000-0000-0000000005a1';
select pg_temp.assert_rows('link: ...and so does one whose event was more than 30 days ago',
  $q$ select 1 where pg_temp.lv('cccccccc-0000-0000-0000-0000000005a1') = '{"error":"not_found"}' $q$, 1);
update quotes.quotes set event_date = pg_temp.il_today() - 30 where id = 'cccccccc-0000-0000-0000-0000000005a1';
select pg_temp.assert_rows('link: ...while 30 days after the event it still opens',
  $q$ select 1 where pg_temp.lv('cccccccc-0000-0000-0000-0000000005a1') @> '{"state":"open"}' $q$, 1);
update quotes.quotes set status = 'declined' where id = 'cccccccc-0000-0000-0000-0000000005a1';
select pg_temp.assert_rows('link: a declined quote answers not_found',
  $q$ select 1 where pg_temp.lv('cccccccc-0000-0000-0000-0000000005a1') = '{"error":"not_found"}' $q$, 1);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('publish: a declined quote is not published',
  $q$ select quotes.publish_version('cccccccc-0000-0000-0000-0000000005a1', 2) $q$, 'שנדחתה');
select pg_temp.assert_raises('validity: ...nor extended',
  $q$ select quotes.extend_validity('cccccccc-0000-0000-0000-0000000005a1', pg_temp.il_today() + 3) $q$, 'שנדחתה');
reset role;
update quotes.quotes set status = 'sent' where id = 'cccccccc-0000-0000-0000-0000000005a1';

-- rate limits: per caller 30 a minute, per link 60, nothing for everyone
delete from quotes.link_rate;
create function pg_temp.lv_from(qid uuid, ip text) returns jsonb language sql as $$
  select quotes.link_view((select token from quotes.share_links where quote_id = qid), ip)
$$;
do $$
declare
  i integer;
  r jsonb;
  s1 constant uuid := 'cccccccc-0000-0000-0000-0000000005a1';
begin
  for i in 1..30 loop
    r := pg_temp.lv_from(s1, 'rl-a');
    if not r ? 'state' then
      raise exception 'FAIL: rate: ask % from one address was refused: %', i, r;
    end if;
  end loop;
  if pg_temp.lv_from(s1, 'rl-a') <> '{"error":"rate_limited"}' then
    raise exception 'FAIL: rate: a 31st ask from one address in a minute was answered';
  end if;
  if not pg_temp.lv_from(s1, 'rl-b') ? 'state' then
    raise exception 'FAIL: rate: another address was refused with the first';
  end if;
  -- 31 asks of this link were answered so far; 29 more make 60, the cap
  for i in 1..29 loop
    r := pg_temp.lv_from(s1, 'rl-c' || i);
    if not r ? 'state' then
      raise exception 'FAIL: rate: ask % of the link (from a new address) was refused: %', i, r;
    end if;
  end loop;
  if pg_temp.lv_from(s1, 'rl-d') <> '{"error":"rate_limited"}' then
    raise exception 'FAIL: rate: a 61st ask of one link in a minute was answered';
  end if;
  -- an address nobody has is counted exactly like a real one: 60, then refused
  for i in 1..60 loop
    r := quotes.link_view('ZZZZZZZZZZZZZZZZZZZZZZ', 'rl-u' || i);
    if r <> '{"error":"not_found"}' then
      raise exception 'FAIL: rate: ask % of an unknown address answered %', i, r;
    end if;
  end loop;
  if quotes.link_view('ZZZZZZZZZZZZZZZZZZZZZZ', 'rl-u61') <> '{"error":"rate_limited"}' then
    raise exception 'FAIL: rate: an unknown address is not counted like a known one (tells them apart)';
  end if;
  -- nothing counts for everyone: a flood of guesses never shuts a real link
  if exists (select 1 from quotes.link_rate where bucket = 'all') then
    raise exception 'FAIL: rate: an ask was counted for everyone';
  end if;
  raise notice 'ok: rate: 30 asks a minute from one caller, 60 for one address asked for, known or not; nothing for everyone';
end $$;
select pg_temp.assert_rows('rate: the address is kept as a hash only',
  $q$ select 1 from quotes.link_rate where position('rl-' in bucket) > 0 $q$, 0);
-- a switched-off link is counted exactly as an unknown one: 60 a minute, then refused
delete from quotes.link_rate;
insert into quotes.share_links (quote_id, token, enabled)
values ('cccccccc-0000-0000-0000-0000000005a3', 'OFFOFFOFFOFFOFFOFFOFF0', false);
do $$
begin
  for i in 1..60 loop
    if quotes.link_view('OFFOFFOFFOFFOFFOFFOFF0', 'rl-o' || i) <> '{"error":"not_found"}' then
      raise exception 'FAIL: rate: ask % of a switched-off link did not answer like an unknown one', i;
    end if;
  end loop;
  if quotes.link_view('OFFOFFOFFOFFOFFOFFOFF0', 'rl-o61') <> '{"error":"rate_limited"}' then
    raise exception 'FAIL: rate: a switched-off link is not counted like an unknown one';
  end if;
  raise notice 'ok: rate: a switched-off link is counted and refused exactly as an unknown one';
end $$;
delete from quotes.share_links where quote_id = 'cccccccc-0000-0000-0000-0000000005a3';
-- a caller the function could not read (none sent) shares no count with the others like it:
-- only the address asked for is counted
delete from quotes.link_rate;
do $$
begin
  for i in 1..40 loop
    if not pg_temp.lv_from('cccccccc-0000-0000-0000-0000000005a1', null) ? 'state' then
      raise exception 'FAIL: rate: ask % without a caller was refused', i;
    end if;
  end loop;
  if exists (select 1 from quotes.link_rate where bucket like 'ip:%') then
    raise exception 'FAIL: rate: an ask without a caller was counted as a caller';
  end if;
  raise notice 'ok: rate: asks without a readable caller share no count';
end $$;
delete from quotes.link_rate;
-- 700 guesses this minute, each from its own caller: the real link still opens
do $$ begin perform quotes.link_view(rpad('G' || g, 22, 'x'), 'rl-g' || g) from generate_series(1, 700) g; end $$;
select pg_temp.assert_rows('rate: after a flood of guesses from many callers, a real link still opens',
  $q$ select 1 where pg_temp.lv_from('cccccccc-0000-0000-0000-0000000005a1', 'rl-f') ? 'state' $q$, 1);
delete from quotes.link_rate;

-- a version the customer's page could not read is never published (link/read.ts's limits);
-- a credit line within a total of zero or more (68 refuses a total below zero)
update quotes.quotes set content = '{"layout":"verticals","items":[
    {"id":"n1","vertical":"venue","name":"n","desc":"","qty":1,"price":-5},
    {"id":"n2","vertical":"venue","name":"m","desc":"","qty":1,"price":10}],"vatRate":0.18,"discountPct":0,"depositPct":30}'
where id = 'cccccccc-0000-0000-0000-0000000005a3';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('publish: a line with a negative price is refused',
  $q$ select quotes.publish_version('cccccccc-0000-0000-0000-0000000005a3', 0) $q$, 'שאי אפשר לפרסם');
reset role;
update quotes.quotes set content = '{"layout":"verticals","items":[
    {"id":"d1","vertical":"venue","name":"a","desc":"","qty":1,"price":5},
    {"id":"d1","vertical":"food","name":"b","desc":"","qty":1,"price":5}],"vatRate":0.18,"discountPct":0,"depositPct":30}'
where id = 'cccccccc-0000-0000-0000-0000000005a3';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('publish: two lines with one id are refused',
  $q$ select quotes.publish_version('cccccccc-0000-0000-0000-0000000005a3', 0) $q$, 'שאי אפשר לפרסם');
reset role;
update quotes.quotes set customer_name = repeat('x', 301), content = '{"layout":"verticals","items":[
    {"id":"c1","vertical":"venue","name":"a","desc":"","qty":1,"price":5}],"vatRate":0.18,"discountPct":0,"depositPct":30}'
where id = 'cccccccc-0000-0000-0000-0000000005a3';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('publish: a customer name past 300 characters is refused',
  $q$ select quotes.publish_version('cccccccc-0000-0000-0000-0000000005a3', 0) $q$, 'פרט ארוך מדי');
reset role;
update quotes.quotes set customer_name = 'rls-test empty', event_date = '12026-01-01'
where id = 'cccccccc-0000-0000-0000-0000000005a3';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('publish: an event date past the year 9999 is refused',
  $q$ select quotes.publish_version('cccccccc-0000-0000-0000-0000000005a3', 0) $q$, 'אינו תאריך תקין');
reset role;
update quotes.quotes set event_date = null where id = 'cccccccc-0000-0000-0000-0000000005a3';
update quotes.quotes set customer_name = 'rls-test empty' where id = 'cccccccc-0000-0000-0000-0000000005a3';
-- a discount above 100% (a negative total) never reaches publishing: 68 refuses to store it
select pg_temp.assert_raises('money: a discount above 100% (a negative total) is not stored',
  $q$ update quotes.quotes set content = '{"layout":"verticals","items":[
        {"id":"c1","vertical":"venue","name":"a","desc":"","qty":1,"price":5}],"vatRate":0.18,"discountPct":150,"depositPct":30}'
      where id = 'cccccccc-0000-0000-0000-0000000005a3' $q$, 'מתחת לאפס');
select pg_temp.assert_rows('publish: ...and nothing of the refused ones was kept',
  $q$ select 1 from quotes.quote_versions where quote_id = 'cccccccc-0000-0000-0000-0000000005a3' $q$, 0);

do $$
begin
  update quotes.quotes set valid_until = '12026-01-01' where id = 'cccccccc-0000-0000-0000-0000000005a1';
  raise exception 'FAIL: valid_until: a direct write of a day the page cannot read was stored';
exception when check_violation then
  raise notice 'ok: valid_until: a direct write of a day the page cannot read is refused';
end $$;

-- a quote answered before its validity ran out stays open on the link (as the sweep keeps it);
-- a published quote is approved by both sides' approvals (67), written here directly
insert into quotes.approvals (quote_id, version, side, method, name, note)
select 'cccccccc-0000-0000-0000-0000000005a1', max(version), s, m, n, x
from quotes.quote_versions, (values ('owner', 'owner', null, null), ('customer', 'owner_manual', null, 'rls')) a(s, m, n, x)
where quote_id = 'cccccccc-0000-0000-0000-0000000005a1' group by s, m, n, x;
update quotes.quotes set status = 'approved', valid_until = pg_temp.il_today() - 1
where id = 'cccccccc-0000-0000-0000-0000000005a1';
select pg_temp.assert_rows('link: an approved quote past its validity still opens, not as expired',
  $q$ select 1 where pg_temp.lv('cccccccc-0000-0000-0000-0000000005a1') ->> 'state' = 'open' $q$, 1);
delete from quotes.approvals where quote_id = 'cccccccc-0000-0000-0000-0000000005a1';
update quotes.quotes set status = 'sent', valid_until = pg_temp.il_today() + 3
where id = 'cccccccc-0000-0000-0000-0000000005a1';

-- signing closes the quote to publishing and to a new validity
insert into quotes.contracts (quote_id, status, signed_date, signed_name, signed_at)
values ('cccccccc-0000-0000-0000-0000000005a1', 'signed', current_date, 'rls-test signer', now());
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('publish: after signing a change is a new quote',
  $q$ select quotes.publish_version('cccccccc-0000-0000-0000-0000000005a1', 2) $q$, 'ההסכם נחתם');
select pg_temp.assert_raises('validity: ...and there is no validity to extend',
  $q$ select quotes.extend_validity('cccccccc-0000-0000-0000-0000000005a1', pg_temp.il_today() + 3) $q$, 'ההסכם נחתם');
reset role;

-- a role with quotes.manage but not quotes.view: the doors copy or return the whole quote
insert into auth.users (instance_id, id, aud, role, email, encrypted_password, banned_until, created_at, updated_at)
values ('00000000-0000-0000-0000-000000000000', 'aaaaaaaa-0000-0000-0000-000000000008',
        'authenticated', 'authenticated', 'rls-test-sharemanage@levyam.test',
        extensions.crypt(gen_random_uuid()::text, extensions.gen_salt('bf')), 'infinity', now(), now());
insert into core.roles (key, label_he, label_ar) values ('rls-share-manage', 'בדיקה', 'اختبار');
insert into core.role_permissions (role_id, permission_id)
select r.id, p.id from core.roles r join core.permissions p on p.key = 'quotes.manage' where r.key = 'rls-share-manage';
insert into core.user_roles (user_id, role_id)
select 'aaaaaaaa-0000-0000-0000-000000000008', id from core.roles where key = 'rls-share-manage';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000008');
select pg_temp.assert_raises('manage without view: cannot publish (it copies the whole quote)',
  $q$ select quotes.publish_version('cccccccc-0000-0000-0000-0000000005a3', 0) $q$, '(quotes.view)');
select pg_temp.assert_raises('no quotes.view: ...nor asks whether there is something to publish',
  $q$ select quotes.publish_due('cccccccc-0000-0000-0000-0000000005a3') $q$, '(quotes.view)');
select pg_temp.assert_raises('no quotes.view: ...nor whether a contract is behind its quote',
  $q$ select quotes.contract_stale(gen_random_uuid()) $q$, '(quotes.view)');
select pg_temp.assert_raises('manage without view: cannot touch the link',
  $q$ select quotes.set_share_link('cccccccc-0000-0000-0000-0000000005a1', 'create') $q$, '(quotes.view)');
select pg_temp.assert_raises('manage without view: cannot extend the validity',
  $q$ select quotes.extend_validity('cccccccc-0000-0000-0000-0000000005a3', pg_temp.il_today() + 3) $q$, '(quotes.view)');
select pg_temp.assert_rows('manage without view: reads no link and no version',
  $q$ select 1 from quotes.share_links union all select 1 from quotes.quote_versions $q$, 0);
reset role;
delete from core.role_permissions where role_id = (select id from core.roles where key = 'rls-share-manage');
insert into core.role_permissions (role_id, permission_id)
select r.id, p.id from core.roles r join core.permissions p on p.key = 'quotes.view' where r.key = 'rls-share-manage';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000008');
select pg_temp.assert_rows('view without manage: reads the versions',
  $q$ select 1 from quotes.quote_versions where quote_id = 'cccccccc-0000-0000-0000-0000000005a1' $q$, 2);
select pg_temp.assert_rows('view without manage: ...but not the link (its token opens the customer''s page)',
  $q$ select 1 from quotes.share_links $q$, 0);
reset role;
rollback to savepoint quotes_share;

-- =====================================================================
--  CONVERSATION — comments and change requests on a shared quote
--  (66_quotes_comments.sql)
-- =====================================================================
reset role;
savepoint quotes_talk;
-- (the SHARING block's helper went with its savepoint)
create function pg_temp.il_today() returns date language sql stable as $$
  select (now() at time zone 'Asia/Jerusalem')::date
$$;
do $$
declare
  helpers text[] := array['quotes.talk_trim(text)', 'quotes.link_turn(uuid,text,integer)', 'quotes.talk_text_problem(text,integer,boolean)', 'quotes.anchor_shown(uuid,jsonb,text)', 'quotes.link_name_problem(text)',
                          'quotes.request_problem(text,text,text)', 'quotes.link_talk(uuid,integer,boolean)',
                          'quotes.link_write_gate(text,text,integer)'];
  doors   text[] := array['quotes.post_reply(uuid,text,text)', 'quotes.set_thread_resolved(uuid,text,boolean)',
                          'quotes.decide_request(bigint,boolean)'];
  links   text[] := array['quotes.link_view(text,text)', 'quotes.link_comment(text,text,integer,text,text,text)',
                          'quotes.link_request(text,text,integer,text,text,text)'];
  bad     text;
begin
  select string_agg(f, ', ') into bad from unnest(helpers || links) f
  where has_function_privilege('anon', f, 'execute') or has_function_privilege('authenticated', f, 'execute');
  if bad is not null then
    raise exception 'FAIL: a conversation helper or link function is executable by a client role: %', bad;
  end if;
  select string_agg(f, ', ') into bad from unnest(helpers || doors) f
  where has_function_privilege('service_role', f, 'execute');
  if bad is not null then
    raise exception 'FAIL: the Edge Function''s role can run a conversation helper or owner door: %', bad;
  end if;
  select string_agg(f, ', ') into bad from unnest(doors) f
  where has_function_privilege('anon', f, 'execute') or not has_function_privilege('authenticated', f, 'execute');
  if bad is not null then
    raise exception 'FAIL: a conversation door is open to anon, or closed to a signed-in user: %', bad;
  end if;
  select string_agg(f, ', ') into bad from unnest(links) f
  where not has_function_privilege('service_role', f, 'execute');
  if bad is not null then
    raise exception 'FAIL: a link function is closed to the Edge Function: %', bad;
  end if;
  select string_agg(p.oid::regprocedure::text, ', ') into bad
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'quotes'
    -- every name the lists hold: a function added to them is checked for overloads too
    and p.proname in (select split_part(split_part(f, '(', 1), '.', 2) from unnest(doors || links || helpers) f)
    and p.oid::regprocedure::text <> all (doors || links || helpers);
  if bad is not null then
    raise exception 'FAIL: a conversation function has an overload the matrix does not check: %', bad;
  end if;
  select string_agg(t || ':' || r || ':' || priv, ', ') into bad
  from unnest(array['quotes.comments', 'quotes.comment_threads', 'quotes.change_requests']) t,
       unnest(array['anon', 'authenticated']) r,
       unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']) priv
  where (has_table_privilege(r, t, priv) or (priv in ('INSERT', 'UPDATE', 'REFERENCES')
                                              and has_any_column_privilege(r, t, priv)))
    and not (r = 'authenticated' and priv = 'SELECT');
  if bad is not null then
    raise exception 'FAIL: a conversation table is writable by a client role: %', bad;
  end if;
  if has_table_privilege('anon', 'quotes.comments', 'SELECT') then
    raise exception 'FAIL: anon can read the conversation';
  end if;
  select string_agg(c.relname, ', ') into bad from pg_class c
  where c.oid in ('quotes.comments'::regclass, 'quotes.comment_threads'::regclass, 'quotes.change_requests'::regclass)
    and not c.relrowsecurity;
  if bad is not null then
    raise exception 'FAIL: RLS is off on %', bad;
  end if;
  if exists (select 1 from pg_policies where schemaname = 'quotes'
             and tablename in ('comments', 'comment_threads', 'change_requests') and cmd <> 'SELECT') then
    raise exception 'FAIL: a conversation table has a client write policy';
  end if;
  raise notice 'ok: the conversation''s helpers and link functions are closed to clients; its doors are open to a signed-in user; its tables are read-only to clients';
end $$;

-- a published vertical quote with two lines, and one never published
insert into quotes.quotes (id, quote_number, customer_name, contact_person, phone, email, event_type,
                           event_date, guests, hours, content)
values ('cccccccc-0000-0000-0000-0000000005b1', 'RLS-TEST-TK', 'rls-test talk', 'rls contact',
        '050-2222222', 'rls@talk.test', 'יום צוות', current_date + 20, '25', '09:00–16:00',
        '{"layout":"verticals","items":[
           {"id":"t1","vertical":"venue","name":"rls venue","desc":"","qty":1,"price":100},
           {"id":"t2","vertical":"food","name":"rls food","desc":"","qty":2,"price":10}],
          "vatRate":0.18,"discountPct":0,"depositPct":30}'),
       ('cccccccc-0000-0000-0000-0000000005b2', 'RLS-TEST-TK-DRAFT', 'rls-test draft', '', '', '', '', null, '', '',
        '{"layout":"verticals","items":[{"id":"u1","vertical":"venue","name":"x","desc":"","qty":1,"price":5}]}');
update quotes.settings set sharing_enabled = true, validity_days = 14;
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select quotes.publish_version('cccccccc-0000-0000-0000-0000000005b1', 0, '');
select quotes.set_share_link('cccccccc-0000-0000-0000-0000000005b1', 'create');
reset role;

-- the Edge Function's calls, each in a fresh minute and from a fresh address
-- (the limits are tested on their own below)
create function pg_temp.tk() returns text language sql as $$
  select token from quotes.share_links where quote_id = 'cccccccc-0000-0000-0000-0000000005b1'
$$;
create function pg_temp.lc(ver integer, anchor text, body text, nm text) returns jsonb language sql as $$
  delete from quotes.link_rate;
  select quotes.link_comment(pg_temp.tk(), gen_random_uuid()::text, ver, anchor, body, nm)
$$;
create function pg_temp.lr(ver integer, field text, a text, b text default '') returns jsonb language sql as $$
  delete from quotes.link_rate;
  select quotes.link_request(pg_temp.tk(), gen_random_uuid()::text, ver, field, a, b)
$$;
create function pg_temp.talk() returns jsonb language sql as $$
  delete from quotes.link_rate;
  select quotes.link_view(pg_temp.tk(), gen_random_uuid()::text) -> 'talk'
$$;

-- who may do what
select pg_temp.become_anon();
select pg_temp.assert_denied('anon cannot read the messages',
  $q$ select 1 from quotes.comments $q$);
select pg_temp.assert_denied('anon cannot read the change requests',
  $q$ select 1 from quotes.change_requests $q$);
select pg_temp.assert_denied('anon cannot answer',
  $q$ select quotes.post_reply('cccccccc-0000-0000-0000-0000000005b1', 'general', 'x') $q$);
select pg_temp.assert_denied('anon cannot write as the customer',
  $q$ select quotes.link_comment('AAAAAAAAAAAAAAAAAAAAAA', '', 1, 'general', 'x', 'y') $q$);

select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000003');
select pg_temp.assert_rows('staff (no quotes.view): reads no message, thread or request',
  $q$ select 1 from quotes.comments union all select 1 from quotes.comment_threads
      union all select 1 from quotes.change_requests $q$, 0);
select pg_temp.assert_raises('staff: cannot answer (no quotes.manage)',
  $q$ select quotes.post_reply('cccccccc-0000-0000-0000-0000000005b1', 'general', 'x') $q$, '(quotes.manage)');
select pg_temp.assert_raises('staff: cannot mark a thread handled',
  $q$ select quotes.set_thread_resolved('cccccccc-0000-0000-0000-0000000005b1', 'general', true) $q$, '(quotes.manage)');
select pg_temp.assert_raises('staff: cannot decide a request',
  $q$ select quotes.decide_request(1, true) $q$, '(quotes.manage)');

select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000001');
select pg_temp.assert_denied('owner (a client JWT): cannot write as the customer',
  $q$ select quotes.link_comment('AAAAAAAAAAAAAAAAAAAAAA', '', 1, 'general', 'x', 'y') $q$);
select pg_temp.assert_denied('owner: ...nor ask for a change as the customer',
  $q$ select quotes.link_request('AAAAAAAAAAAAAAAAAAAAAA', '', 1, 'guests', '9', '') $q$);
select pg_temp.assert_denied('owner: ...nor call the gate behind both',
  $q$ select quotes.link_write_gate('AAAAAAAAAAAAAAAAAAAAAA', '', 1) $q$);
select pg_temp.assert_denied('owner: cannot write a message directly',
  $q$ insert into quotes.comments (quote_id, anchor, side, body, version)
      values ('cccccccc-0000-0000-0000-0000000005b1', 'general', 'owner', 'x', 1) $q$);
select pg_temp.assert_denied('owner: ...nor a request',
  $q$ insert into quotes.change_requests (quote_id, field, value_a, version)
      values ('cccccccc-0000-0000-0000-0000000005b1', 'guests', '9', 1) $q$);
select pg_temp.assert_denied('owner: ...nor mark a thread directly',
  $q$ insert into quotes.comment_threads (quote_id, anchor) values ('cccccccc-0000-0000-0000-0000000005b1', 'general') $q$);
reset role;

-- the customer writes
select pg_temp.assert_rows('link: before anything is written, the conversation is empty and a change may be asked for',
  $q$ select 1 where pg_temp.talk() = '{"threads":[],"requests":[],"changed":false,"canRequest":true}' $q$, 1);
select pg_temp.assert_rows('comment: the customer writes on the quote as a whole, trimmed, with a name',
  $q$ select 1 where pg_temp.lc(1, 'general', '  שאלה  ', ' דנה ') @>
        '{"talk":{"threads":[{"anchor":"general","msgs":[{"who":"you","name":"דנה","text":"שאלה","isNew":false}]}]}}' $q$, 1);
select pg_temp.assert_rows('comment: ...and on a line the version shows',
  $q$ select 1 where pg_temp.lc(1, 'line:t1', 'on the venue', 'דנה') -> 'talk' -> 'threads' @> '[{"anchor":"line:t1"}]' $q$, 1);
select pg_temp.assert_rows('comment: stored as the customer''s, with the version it was written on',
  $q$ select 1 from quotes.comments where quote_id = 'cccccccc-0000-0000-0000-0000000005b1'
      and side = 'customer' and author is null and version = 1 $q$, 2);
select pg_temp.assert_rows('comment: a line the version does not show is refused',
  $q$ select 1 where pg_temp.lc(1, 'line:nope', 'x', 'y') ->> 'error' = 'invalid' $q$, 1);
select pg_temp.assert_rows('comment: ...and so is a clause (the link shows no contract yet) and no anchor',
  $q$ select 1 where pg_temp.lc(1, 'clause:c1', 'x', 'y') ->> 'error' = 'invalid'
      and pg_temp.lc(1, null, 'x', 'y') ->> 'error' = 'invalid' $q$, 1);
select pg_temp.assert_rows('comment: a version that is not on the link is stale',
  $q$ select 1 where pg_temp.lc(2, 'general', 'x', 'y') = '{"error":"stale"}'
      and pg_temp.lc(null, 'general', 'x', 'y') = '{"error":"stale"}' $q$, 1);
select pg_temp.assert_rows('comment: empty, too long, or holding a control character is refused, with the reason',
  $q$ select 1 where pg_temp.lc(1, 'general', '   ', 'y') ->> 'why' like 'ההודעה ריקה%'
      and pg_temp.lc(1, 'general', repeat('x', 2001), 'y') ->> 'why' like 'ההודעה ארוכה%'
      and pg_temp.lc(1, 'general', 'a' || chr(7) || 'b', 'y') ->> 'why' like '%תווים%'
      and pg_temp.lc(1, 'general', 'line one' || chr(10) || chr(9) || 'line two', 'y') ? 'talk' $q$, 1);
select pg_temp.assert_rows('comment: a message of line breaks and tabs only is empty',
  $q$ select 1 where pg_temp.lc(1, 'general', E'\n\t\r\n', 'y') ->> 'why' like 'ההודעה ריקה%' $q$, 1);
select pg_temp.assert_rows('comment: a character that turns the text around, hides or is a C1 control is refused',
  $q$ select 1 where pg_temp.lc(1, 'general', 'abc' || chr(8238) || 'def', 'y') ->> 'why' like '%תווים%'
      and pg_temp.lc(1, 'general', 'a' || chr(8294) || 'b', 'y') ->> 'error' = 'invalid'
      and pg_temp.lc(1, 'general', 'a' || chr(65279) || 'b', 'y') ->> 'error' = 'invalid'
      and pg_temp.lc(1, 'general', 'a' || chr(8232) || 'b', 'y') ->> 'error' = 'invalid'
      and pg_temp.lc(1, 'general', 'a' || chr(133) || 'b', 'y') ->> 'error' = 'invalid'
      and pg_temp.lc(1, 'general', 'x', 'דנה' || chr(8238)) ->> 'error' = 'invalid'
      and pg_temp.lr(1, 'customer', 'abc' || chr(8238) || 'def') ->> 'error' = 'invalid' $q$, 1);
select pg_temp.assert_rows('comment: nothing visible is empty, and invisible characters that hide text are refused',
  $q$ select 1 where pg_temp.lc(1, 'general', chr(160) || chr(12288) || chr(8207), 'y') ->> 'why' like 'ההודעה ריקה%'
      and pg_temp.lc(1, 'general', 'x', chr(160)) ->> 'why' like 'השם חסר%'
      and pg_temp.lc(1, 'general', 'a' || chr(8203) || 'b', 'y') ->> 'error' = 'invalid'
      and pg_temp.lc(1, 'general', 'a' || chr(917601) || 'b', 'y') ->> 'error' = 'invalid'
      and pg_temp.lc(1, 'general', 'a' || chr(8288) || 'b', 'y') ->> 'error' = 'invalid'
      and pg_temp.lr(1, 'customer', chr(8203)) ->> 'error' = 'invalid'
      and pg_temp.lc(1, 'general', chr(12644) || chr(10240) || chr(8199) || chr(8239), 'y') ->> 'why' like 'ההודעה ריקה%'
      and pg_temp.lc(1, 'general', 'a' || chr(917760) || 'b', 'y') ->> 'error' = 'invalid'
      and pg_temp.lc(1, 'general', 'a' || chr(65024) || 'b', 'y') ->> 'error' = 'invalid'
      and pg_temp.lc(1, 'general', 'a' || chr(173) || 'b', 'y') ->> 'error' = 'invalid'
      and pg_temp.lc(1, 'general', chr(1564), 'y') ->> 'why' like 'ההודעה ריקה%' $q$, 1);
select pg_temp.assert_rows('comment: ...while the marks Hebrew and Arabic keyboards type are kept',
  $q$ select 1 where pg_temp.lc(1, 'general', 'שלום' || chr(8207) || ' 3 ' || chr(128104) || chr(8205) || chr(128105), 'דנה') ? 'talk' $q$, 1);
select pg_temp.assert_rows('comment: the name is one line of at most 80, and required',
  $q$ select 1 where pg_temp.lc(1, 'general', 'x', 'a' || chr(10) || 'b') ->> 'error' = 'invalid'
      and pg_temp.lc(1, 'general', 'x', repeat('n', 81)) ->> 'error' = 'invalid'
      and pg_temp.lc(1, 'general', 'x', null) ->> 'error' = 'invalid'
      and pg_temp.lc(1, 'general', 'x', ' ') ->> 'error' = 'invalid' $q$, 1);
select pg_temp.assert_rows('comment: a bad name is refused as the name, not as the message',
  $q$ select 1 where pg_temp.lc(1, 'general', 'x', ' ') ->> 'why' like 'השם חסר%' $q$, 1);
select pg_temp.assert_rows('comment: nothing of the refused ones was kept',
  $q$ select 1 from quotes.comments where quote_id = 'cccccccc-0000-0000-0000-0000000005b1' $q$, 4);
select pg_temp.assert_rows('link: messages are numbered within the quote, from 1, never by the table''s ids',
  $q$ select 1 where pg_temp.talk() #> '{threads,0,msgs,0,seq}' = '1'
      and (select array_agg((m ->> 'seq')::int order by (m ->> 'seq')::int)
           from jsonb_array_elements(pg_temp.talk() -> 'threads') t, jsonb_array_elements(t -> 'msgs') m)
          = array[1, 2, 3, 4] $q$, 1);
select pg_temp.assert_rows('comment: an unknown token answers not_found',
  $q$ select 1 where quotes.link_comment('AAAAAAAAAAAAAAAAAAAAAA', 'x1', 1, 'general', 'x', 'y') = '{"error":"not_found"}' $q$, 1);

-- the customer asks for changes; the quote does not change
select pg_temp.assert_rows('request: more participants waits, and the quote still says 25',
  $q$ select 1 where pg_temp.lr(1, 'guests', '40') -> 'talk' -> 'requests' = '[{"field":"guests","a":"40","b":""}]'
      and (select guests from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000005b1') = '25' $q$, 1);
select pg_temp.assert_rows('request: asking for what the version already shows withdraws the request',
  $q$ select 1 where pg_temp.lr(1, 'guests', '25') -> 'talk' -> 'requests' = '[]' $q$, 1);
-- (a step that writes runs as its own statement: one statement reads one snapshot,
-- and the terms of its WHERE may run in any order)
do $$
declare r jsonb;
begin
  perform pg_temp.lr(1, 'guests', '40');
  perform pg_temp.lr(1, 'guests', '40');
  r := pg_temp.lr(1, 'guests', '50') -> 'talk' -> 'requests';
  if r <> '[{"field":"guests","a":"50","b":""}]' then
    raise exception 'FAIL: request: another value did not replace the waiting one: %', r;
  end if;
  if (select string_agg(status, ',' order by id) from quotes.change_requests
      where quote_id = 'cccccccc-0000-0000-0000-0000000005b1') <> 'withdrawn,replaced,pending' then
    raise exception 'FAIL: request: asking twice for one value did not keep one request';
  end if;
  raise notice 'ok: request: asking twice for one value keeps one request; another value replaces it';
  r := pg_temp.lr(1, 'date', (pg_temp.il_today() + 5)::text);
  if not r -> 'talk' -> 'requests' @> '[{"field":"date"}]' then
    raise exception 'FAIL: request: a date from today on was refused: %', r;
  end if;
  r := pg_temp.lr(1, 'hours', '10:00', '18:00');
  if not r -> 'talk' -> 'requests' @> '[{"field":"hours","a":"10:00","b":"18:00"}]' then
    raise exception 'FAIL: request: real hours were refused: %', r;
  end if;
  r := pg_temp.lr(1, 'date', null) -> 'talk' -> 'requests';
  if r <> '[{"field":"guests","a":"50","b":""},{"field":"hours","a":"10:00","b":"18:00"}]' then
    raise exception 'FAIL: request: a request with no value did not withdraw: %', r;
  end if;
  raise notice 'ok: request: a date from today on and real hours wait; a request with no value withdraws';
  if pg_temp.lr(1, 'hours', '09:00', '16:00') -> 'talk' -> 'requests' @> '[{"field":"hours"}]' then
    raise exception 'FAIL: request: the hours the version shows, asked again, did not withdraw';
  end if;
  perform pg_temp.lr(1, 'hours', '10:00', '18:00');
  raise notice 'ok: request: the hours the version shows, asked again, withdraw';
end $$;
select pg_temp.assert_rows('request: a bad value is refused with the reason',
  $q$ select 1 where pg_temp.lr(1, 'hours', '16:00', '09:00') ->> 'why' like 'שעת הסיום%'
      and pg_temp.lr(1, 'hours', '25:00', '26:00') ->> 'error' = 'invalid'
      and pg_temp.lr(1, 'guests', '0') ->> 'error' = 'invalid'
      and pg_temp.lr(1, 'guests', '1000') ->> 'error' = 'invalid'
      and pg_temp.lr(1, 'date', (pg_temp.il_today() - 1)::text) ->> 'error' = 'invalid'
      and pg_temp.lr(1, 'date', '2027-02-30') ->> 'error' = 'invalid'
      and pg_temp.lr(1, 'date', (pg_temp.il_today() + 1101)::text) ->> 'error' = 'invalid'
      and pg_temp.lr(1, 'customer', repeat('c', 81)) ->> 'error' = 'invalid'
      and pg_temp.lr(1, 'type', 'a' || chr(10) || 'b') ->> 'error' = 'invalid'
      and pg_temp.lr(1, 'phone', '050') ->> 'why' like 'פרט שאי אפשר%'
      and pg_temp.lr(1, null, '1') ->> 'error' = 'invalid'
      and pg_temp.lr(2, 'guests', '60') = '{"error":"stale"}' $q$, 1);
select pg_temp.assert_rows('request: none of it touched the quote',
  $q$ select 1 from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000005b1'
      and guests = '25' and hours = '09:00–16:00' and event_date = current_date + 20 $q$, 1);

-- Lev Yam reads and answers
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_rows('manager: reads the four messages and the two waiting requests',
  $q$ select 1 from quotes.comments where quote_id = 'cccccccc-0000-0000-0000-0000000005b1'
      union all select 1 from quotes.change_requests
      where quote_id = 'cccccccc-0000-0000-0000-0000000005b1' and status = 'pending' $q$, 6);
select pg_temp.assert_denied('manager: cannot change a message',
  $q$ update quotes.comments set body = 'x' $q$);
select pg_temp.assert_denied('manager: ...nor a request (a decision goes through decide_request)',
  $q$ update quotes.change_requests set status = 'accepted' $q$);
select pg_temp.assert_ok('manager: answers on the quote as a whole',
  $q$ select quotes.post_reply('cccccccc-0000-0000-0000-0000000005b1', 'general', '  תשובה  ') $q$);
select pg_temp.assert_rows('reply: stored as Lev Yam''s, by the one who wrote it, and the thread is handled',
  $q$ select 1 from quotes.comments c join quotes.comment_threads t using (quote_id, anchor)
      where c.quote_id = 'cccccccc-0000-0000-0000-0000000005b1' and c.side = 'owner' and c.body = 'תשובה'
        and c.author_name is null and c.author = 'aaaaaaaa-0000-0000-0000-000000000002'
        and t.handled_at is not null and not t.resolved $q$, 1);
select pg_temp.assert_raises('reply: not on a line the customer cannot see',
  $q$ select quotes.post_reply('cccccccc-0000-0000-0000-0000000005b1', 'line:nope', 'x') $q$, 'אין שיחה כזאת');
select pg_temp.assert_raises('reply: not on a quote never published',
  $q$ select quotes.post_reply('cccccccc-0000-0000-0000-0000000005b2', 'general', 'x') $q$, 'עוד לא פורסמה');
select pg_temp.assert_raises('reply: not an empty one',
  $q$ select quotes.post_reply('cccccccc-0000-0000-0000-0000000005b1', 'general', ' ') $q$, 'ההודעה ריקה');
select pg_temp.assert_raises('reply: not one holding a control character',
  $q$ select quotes.post_reply('cccccccc-0000-0000-0000-0000000005b1', 'general', 'a' || chr(27)) $q$, 'תווים');
select pg_temp.assert_raises('handled: only a thread that exists',
  $q$ select quotes.set_thread_resolved('cccccccc-0000-0000-0000-0000000005b1', 'line:t2', true) $q$, 'אין שיחה כזאת');
reset role;

-- what is new to the customer: Lev Yam's messages after the page last reported a version shown
update quotes.share_links set seen_at = now() - interval '1 minute'
where quote_id = 'cccccccc-0000-0000-0000-0000000005b1';
select pg_temp.assert_rows('link: the reply is new to a customer who looked before it came',
  $q$ select 1 where pg_temp.talk() -> 'threads' @>
        '[{"anchor":"general","msgs":[{"who":"us","name":null,"text":"תשובה","isNew":true}]}]' $q$, 1);
-- (a reply is stamped by the clock, not the transaction's start: so is this visit)
update quotes.share_links set seen_at = clock_timestamp() where quote_id = 'cccccccc-0000-0000-0000-0000000005b1';
select pg_temp.assert_rows('link: ...and not after the page reported the version shown again; the customer''s own never are',
  $q$ select 1 where not pg_temp.talk() @> '{"threads":[{"msgs":[{"isNew":true}]}]}' $q$, 1);

-- handled, and reopened by the customer
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_ok('manager: marks the thread handled',
  $q$ select quotes.set_thread_resolved('cccccccc-0000-0000-0000-0000000005b1', 'general', true) $q$);
reset role;
select pg_temp.assert_rows('comment: the customer writes on the handled thread',
  $q$ select 1 where pg_temp.lc(1, 'general', 'עוד שאלה', 'דנה') ? 'talk' $q$, 1);
select pg_temp.assert_rows('comment: ...which reopens it',
  $q$ select 1 from quotes.comment_threads
      where quote_id = 'cccccccc-0000-0000-0000-0000000005b1' and anchor = 'general' and not resolved $q$, 1);

-- deciding
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_ok('manager: accepts the participants request',
  $q$ select quotes.decide_request((select id from quotes.change_requests
      where quote_id = 'cccccccc-0000-0000-0000-0000000005b1' and field = 'guests' and status = 'pending'), true) $q$);
select pg_temp.assert_ok('manager: accepts the hours request',
  $q$ select quotes.decide_request((select id from quotes.change_requests
      where quote_id = 'cccccccc-0000-0000-0000-0000000005b1' and field = 'hours' and status = 'pending'), true) $q$);
select pg_temp.assert_rows('decide: accepting writes the detail into the working copy, by the one who decided',
  $q$ select 1 from quotes.quotes q where q.id = 'cccccccc-0000-0000-0000-0000000005b1'
      and q.guests = '50' and q.hours = '10:00–18:00'
      and (select count(*) from quotes.change_requests r where r.quote_id = q.id and r.status = 'accepted'
             and r.decided_at is not null and r.decided_by = 'aaaaaaaa-0000-0000-0000-000000000002') = 2 $q$, 1);
select pg_temp.assert_raises('decide: a request already decided is not decided again',
  $q$ select quotes.decide_request((select id from quotes.change_requests
      where quote_id = 'cccccccc-0000-0000-0000-0000000005b1' and field = 'guests' and status = 'accepted'), false) $q$, 'כבר הוחלט');
select pg_temp.assert_raises('decide: ...nor one that was replaced',
  $q$ select quotes.decide_request((select id from quotes.change_requests
      where quote_id = 'cccccccc-0000-0000-0000-0000000005b1' and status = 'replaced'), true) $q$, 'כבר הוחלט');
select pg_temp.assert_raises('decide: an unknown request',
  $q$ select quotes.decide_request(-1, true) $q$, 'הבקשה לא נמצאה');
select pg_temp.assert_raises('decide: a decision is yes or no',
  $q$ select quotes.decide_request(-1, null) $q$, 'אישור או דחייה');
reset role;
select pg_temp.assert_rows('link: the customer still sees the version — told a change is coming, nothing waiting',
  $q$ select 1 where pg_temp.talk() @> '{"requests":[],"changed":true}'
      and (select doc ->> 'guests' from quotes.quote_versions
           where quote_id = 'cccccccc-0000-0000-0000-0000000005b1' and version = 1) = '25' $q$, 1);
savepoint back;
update quotes.quotes q set guests = v.doc ->> 'guests', hours = v.doc ->> 'hours', event_type = v.doc ->> 'type', event_date = (v.doc ->> 'date')::date
from quotes.quote_versions v where v.quote_id = q.id and v.version = 1 and q.id = 'cccccccc-0000-0000-0000-0000000005b1';
select pg_temp.assert_rows('link: ...but not when Lev Yam set the details back: no next version will show it',
  $q$ select 1 where pg_temp.talk() @> '{"changed":false}' $q$, 1);
rollback to savepoint back;
select pg_temp.assert_rows('request: a declined one changes nothing on the quote',
  $q$ select 1 where pg_temp.lr(1, 'type', 'ערב חברה') ? 'talk' $q$, 1);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select quotes.decide_request((select id from quotes.change_requests
  where quote_id = 'cccccccc-0000-0000-0000-0000000005b1' and field = 'type' and status = 'pending'), false);
select pg_temp.assert_rows('decide: ...declined, and the type is unchanged',
  $q$ select 1 from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000005b1' and event_type = 'יום צוות' $q$, 1);

-- a new version: the conversation follows the lines it shows
update quotes.quotes set content = '{"layout":"verticals","items":[
    {"id":"t1","vertical":"venue","name":"rls venue","desc":"","qty":1,"price":100}],
    "vatRate":0.18,"discountPct":0,"depositPct":30}'
where id = 'cccccccc-0000-0000-0000-0000000005b1';
select quotes.publish_version('cccccccc-0000-0000-0000-0000000005b1', 1, '');
reset role;
select pg_temp.assert_rows('comment: a screen still on version 1 is stale',
  $q$ select 1 where pg_temp.lc(1, 'general', 'x', 'y') = '{"error":"stale"}' $q$, 1);
-- (decisions and versions are stamped by the clock under the quote's lock: version 2 came after them)
select pg_temp.assert_rows('link: after the new version the change is in the copy, no longer announced',
  $q$ select 1 where pg_temp.talk() @> '{"changed":false}' $q$, 1);
select pg_temp.assert_rows('comment: on a line of version 2',
  $q$ select 1 where pg_temp.lc(2, 'line:t1', 'ok', 'דנה') ? 'talk' $q$, 1);
-- a line removed later: its thread stays with Lev Yam, gone from the customer's page
insert into quotes.comments (quote_id, anchor, side, author_name, body, version)
values ('cccccccc-0000-0000-0000-0000000005b1', 'line:t2', 'customer', 'דנה', 'old line', 1);
insert into quotes.comment_threads (quote_id, anchor) values ('cccccccc-0000-0000-0000-0000000005b1', 'line:t2');
select pg_temp.assert_rows('link: a thread on a line the version no longer shows is not on the page',
  $q$ select 1 where not pg_temp.talk() -> 'threads' @> '[{"anchor":"line:t2"}]'
      and pg_temp.talk() -> 'threads' @> '[{"anchor":"line:t1"}]' $q$, 1);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_ok('reply: Lev Yam can still answer a thread whose line has gone',
  $q$ select quotes.post_reply('cccccccc-0000-0000-0000-0000000005b1', 'line:t2', 'x') $q$);
reset role;

-- what closes the conversation (both approvals written directly: a published quote is approved by them, 67)
insert into quotes.approvals (quote_id, version, side, method, note)
values ('cccccccc-0000-0000-0000-0000000005b1', 2, 'owner', 'owner', null),
       ('cccccccc-0000-0000-0000-0000000005b1', 2, 'customer', 'owner_manual', 'rls');
update quotes.quotes set status = 'approved' where id = 'cccccccc-0000-0000-0000-0000000005b1';
select pg_temp.assert_rows('approved: the customer may still write, but asks for no change',
  $q$ select 1 where pg_temp.talk() @> '{"canRequest":false}'
      and pg_temp.lr(2, 'guests', '60') = '{"error":"closed"}'
      and pg_temp.lc(2, 'general', 'x', 'y') -> 'talk' @> '{"canRequest":false}' $q$, 1);
delete from quotes.approvals where quote_id = 'cccccccc-0000-0000-0000-0000000005b1';
update quotes.quotes set status = 'sent', valid_until = pg_temp.il_today() - 1
where id = 'cccccccc-0000-0000-0000-0000000005b1';
select pg_temp.assert_rows('expired: no message and no request',
  $q$ select 1 where pg_temp.lc(2, 'general', 'x', 'y') = '{"error":"closed"}'
      and pg_temp.lr(2, 'guests', '60') = '{"error":"closed"}'
      and pg_temp.talk() @> '{"canRequest":false}' $q$, 1);
update quotes.quotes set valid_until = pg_temp.il_today() + 3 where id = 'cccccccc-0000-0000-0000-0000000005b1';
update quotes.settings set sharing_enabled = false;
select pg_temp.assert_rows('sharing off: a write answers like an unknown link',
  $q$ select 1 where pg_temp.lc(2, 'general', 'x', 'y') = '{"error":"not_found"}'
      and pg_temp.lr(2, 'guests', '60') = '{"error":"not_found"}' $q$, 1);
update quotes.settings set sharing_enabled = true;
update quotes.share_links set enabled = false where quote_id = 'cccccccc-0000-0000-0000-0000000005b1';
select pg_temp.assert_rows('link off: ...and so does a write on a switched-off link',
  $q$ select 1 where pg_temp.lc(2, 'general', 'x', 'y') = '{"error":"not_found"}' $q$, 1);
update quotes.share_links set enabled = true where quote_id = 'cccccccc-0000-0000-0000-0000000005b1';
update quotes.quotes set archived = true where id = 'cccccccc-0000-0000-0000-0000000005b1';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('archived: Lev Yam does not answer on an archived quote',
  $q$ select quotes.post_reply('cccccccc-0000-0000-0000-0000000005b1', 'general', 'x') $q$, 'בארכיון');
reset role;
update quotes.quotes set archived = false where id = 'cccccccc-0000-0000-0000-0000000005b1';

-- the write limit: ten a minute per link, on top of 65's
delete from quotes.link_rate;
do $$
declare
  i integer;
  r jsonb;
begin
  for i in 1..10 loop
    r := quotes.link_comment(pg_temp.tk(), 'wr-' || i, 2, 'general', 'm' || i, 'דנה');
    if not r ? 'talk' then
      raise exception 'FAIL: write limit: write % was refused: %', i, r;
    end if;
  end loop;
  if quotes.link_request(pg_temp.tk(), 'wr-11', 2, 'guests', '70', '') <> '{"error":"rate_limited"}' then
    raise exception 'FAIL: write limit: an 11th write in a minute was answered';
  end if;
  if not quotes.link_view(pg_temp.tk(), 'wr-12') ? 'state' then
    raise exception 'FAIL: write limit: reading stopped with the writes';
  end if;
  if exists (select 1 from quotes.link_rate where position(pg_temp.tk() in bucket) > 0) then
    raise exception 'FAIL: write limit: the link is kept in the counter as it is, not as a hash';
  end if;
  raise notice 'ok: write limit: ten writes a minute per link, reading goes on; the link is counted as a hash';
end $$;

-- the caps: the customer stops at 400 of theirs or 450 in all, Lev Yam at 500; 200 requests
insert into quotes.comments (quote_id, anchor, side, body, version)
select 'cccccccc-0000-0000-0000-0000000005b1', 'general', 'owner', 'fill', 2
from generate_series(1, 450 - (select count(*) from quotes.comments
                               where quote_id = 'cccccccc-0000-0000-0000-0000000005b1'));
select pg_temp.assert_rows('cap: at 450 in all the customer stops, with fewer than 400 of theirs',
  $q$ select 1 where pg_temp.lc(2, 'general', 'x', 'y') ->> 'why' like '%מלאה%' $q$, 1);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_ok('cap: ...and Lev Yam can still answer',
  $q$ select quotes.post_reply('cccccccc-0000-0000-0000-0000000005b1', 'general', 'x') $q$);
reset role;
delete from quotes.comments where quote_id = 'cccccccc-0000-0000-0000-0000000005b1' and body = 'fill';
insert into quotes.comments (quote_id, anchor, side, author_name, body, version)
select 'cccccccc-0000-0000-0000-0000000005b1', 'general', 'customer', 'דנה', 'fill', 2
from generate_series(1, 400 - (select count(*) from quotes.comments
                               where quote_id = 'cccccccc-0000-0000-0000-0000000005b1' and side = 'customer'));
select pg_temp.assert_rows('cap: a quote holding 400 of the customer''s messages takes no more from them',
  $q$ select 1 where pg_temp.lc(2, 'general', 'x', 'y') ->> 'why' like '%מלאה%' $q$, 1);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_ok('cap: ...while Lev Yam can still answer',
  $q$ select quotes.post_reply('cccccccc-0000-0000-0000-0000000005b1', 'general', 'x') $q$);
reset role;
insert into quotes.comments (quote_id, anchor, side, body, version)
select 'cccccccc-0000-0000-0000-0000000005b1', 'general', 'owner', 'fill', 2
from generate_series(1, 500 - (select count(*) from quotes.comments
                               where quote_id = 'cccccccc-0000-0000-0000-0000000005b1'));
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('cap: at 500 in all, Lev Yam too is refused',
  $q$ select quotes.post_reply('cccccccc-0000-0000-0000-0000000005b1', 'general', 'x') $q$, 'מלאה');
reset role;
insert into quotes.change_requests (quote_id, field, value_a, version, status, decided_at)
select 'cccccccc-0000-0000-0000-0000000005b1', 'guests', '9', 2, 'withdrawn', now()
from generate_series(1, 200 - (select count(*) from quotes.change_requests
                               where quote_id = 'cccccccc-0000-0000-0000-0000000005b1'));
select pg_temp.assert_rows('cap: a quote with 200 requests takes no new one; withdrawing still works',
  $q$ select 1 where pg_temp.lr(2, 'guests', '70') ->> 'why' like 'יותר מדי%'
      and pg_temp.lr(2, 'guests', null) ? 'talk' $q$, 1);

-- signed: no change is accepted (declining still is)
insert into quotes.change_requests (quote_id, field, value_a, version)
values ('cccccccc-0000-0000-0000-0000000005b1', 'contact', 'someone else', 2);
insert into quotes.contracts (quote_id, status, signed_date, signed_name, signed_at)
values ('cccccccc-0000-0000-0000-0000000005b1', 'signed', current_date, 'rls-test signer', now());
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('decide: after signing a change is not accepted',
  $q$ select quotes.decide_request((select id from quotes.change_requests
      where quote_id = 'cccccccc-0000-0000-0000-0000000005b1' and field = 'contact' and status = 'pending'), true) $q$, 'ההסכם נחתם');
select pg_temp.assert_ok('decide: ...but it can be declined',
  $q$ select quotes.decide_request((select id from quotes.change_requests
      where quote_id = 'cccccccc-0000-0000-0000-0000000005b1' and field = 'contact' and status = 'pending'), false) $q$);
reset role;
select pg_temp.assert_rows('signed: the contact is unchanged',
  $q$ select 1 from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000005b1' and contact_person = 'rls contact' $q$, 1);

-- the Edge Function's role
set local role service_role;
select pg_temp.assert_ok('the Edge Function''s role writes as the customer',
  $q$ select quotes.link_comment('AAAAAAAAAAAAAAAAAAAAAA', 'x9', 1, 'general', 'x', 'y') $q$);
select pg_temp.assert_denied('...and reads none of the conversation''s tables',
  $q$ select 1 from quotes.comments $q$);
select pg_temp.assert_denied('...nor calls an owner door',
  $q$ select quotes.post_reply('cccccccc-0000-0000-0000-0000000005b1', 'general', 'x') $q$);
reset role;

-- quotes.manage without quotes.view, and the other way round
insert into auth.users (instance_id, id, aud, role, email, encrypted_password, banned_until, created_at, updated_at)
values ('00000000-0000-0000-0000-000000000000', 'aaaaaaaa-0000-0000-0000-000000000008',
        'authenticated', 'authenticated', 'rls-test-talkmanage@levyam.test',
        extensions.crypt(gen_random_uuid()::text, extensions.gen_salt('bf')), 'infinity', now(), now());
insert into core.roles (key, label_he, label_ar) values ('rls-talk-manage', 'בדיקה', 'اختبار');
insert into core.role_permissions (role_id, permission_id)
select r.id, p.id from core.roles r join core.permissions p on p.key = 'quotes.manage' where r.key = 'rls-talk-manage';
insert into core.user_roles (user_id, role_id)
select 'aaaaaaaa-0000-0000-0000-000000000008', id from core.roles where key = 'rls-talk-manage';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000008');
select pg_temp.assert_raises('manage without view: cannot answer',
  $q$ select quotes.post_reply('cccccccc-0000-0000-0000-0000000005b1', 'general', 'x') $q$, '(quotes.view)');
select pg_temp.assert_raises('manage without view: cannot mark a thread',
  $q$ select quotes.set_thread_resolved('cccccccc-0000-0000-0000-0000000005b1', 'general', true) $q$, '(quotes.view)');
select pg_temp.assert_raises('manage without view: cannot decide (it returns the whole quote)',
  $q$ select quotes.decide_request(-1, true) $q$, '(quotes.view)');
select pg_temp.assert_rows('manage without view: reads none of the conversation',
  $q$ select 1 from quotes.comments union all select 1 from quotes.comment_threads
      union all select 1 from quotes.change_requests $q$, 0);
reset role;
delete from core.role_permissions where role_id = (select id from core.roles where key = 'rls-talk-manage');
insert into core.role_permissions (role_id, permission_id)
select r.id, p.id from core.roles r join core.permissions p on p.key = 'quotes.view' where r.key = 'rls-talk-manage';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000008');
select pg_temp.assert_rows('view without manage: reads the threads',
  $q$ select 1 from quotes.comment_threads where quote_id = 'cccccccc-0000-0000-0000-0000000005b1' $q$, 3);
select pg_temp.assert_raises('view without manage: cannot answer',
  $q$ select quotes.post_reply('cccccccc-0000-0000-0000-0000000005b1', 'general', 'x') $q$, '(quotes.manage)');
reset role;
rollback to savepoint quotes_talk;

-- =====================================================================
--  AGREEMENT — both sides approve a published version, the contract is
--  built from it (67_quotes_agreement.sql)
-- =====================================================================
reset role;
savepoint quotes_agree;
create function pg_temp.il_today() returns date language sql stable as $$
  select (now() at time zone 'Asia/Jerusalem')::date
$$;
do $$
declare
  helpers text[] := array['quotes.approval_immutable()', 'quotes.is_published(quotes.quotes)', 'quotes.version_published()', 'quotes.is_agreed(uuid)',
                          'quotes.latest_version(uuid)', 'quotes.approve_refusal(quotes.quotes,integer)',
                          'quotes.contract_basis(quotes.quotes)', 'quotes.approve_problem(quotes.quotes,integer)',
                          'quotes.agree_if_both(uuid)', 'quotes.check_agreed_status()', 'quotes.link_contract(uuid)',
                          'quotes.anchor_shown(uuid,jsonb,text)', 'quotes.link_agreement(uuid,integer,boolean)',
                          'quotes.link_more(uuid,integer,boolean)', 'quotes.build_contract(uuid,text)'];
  doors   text[] := array['quotes.approve_version(uuid,integer,text)', 'quotes.approve_blocker(uuid)', 'quotes.publish_due(uuid)'];
  links   text[] := array['quotes.link_approve(text,text,integer,text)', 'quotes.link_view(text,text)'];
  bad     text;
begin
  select string_agg(f, ', ') into bad from unnest(helpers || links) f
  where has_function_privilege('anon', f, 'execute') or has_function_privilege('authenticated', f, 'execute');
  if bad is not null then
    raise exception 'FAIL: an agreement helper or link function is executable by a client role: %', bad;
  end if;
  select string_agg(f, ', ') into bad from unnest(helpers || doors) f
  where has_function_privilege('service_role', f, 'execute');
  if bad is not null then
    raise exception 'FAIL: the Edge Function''s role can run an agreement helper or owner door: %', bad;
  end if;
  select string_agg(f, ', ') into bad from unnest(doors) f
  where has_function_privilege('anon', f, 'execute') or not has_function_privilege('authenticated', f, 'execute');
  if bad is not null then
    raise exception 'FAIL: an agreement door is open to anon, or closed to a signed-in user: %', bad;
  end if;
  select string_agg(f, ', ') into bad from unnest(links) f
  where not has_function_privilege('service_role', f, 'execute');
  if bad is not null then
    raise exception 'FAIL: a link function is closed to the Edge Function: %', bad;
  end if;
  select string_agg(p.oid::regprocedure::text, ', ') into bad
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'quotes'
    -- every name the lists hold: a function added to them is checked for overloads too
    and p.proname in (select split_part(split_part(f, '(', 1), '.', 2) from unnest(doors || links || helpers) f)
    and p.oid::regprocedure::text <> all (doors || links || helpers);
  if bad is not null then
    raise exception 'FAIL: an agreement function has an overload the matrix does not check: %', bad;
  end if;
  select string_agg(r || ':' || priv, ', ') into bad
  from unnest(array['anon', 'authenticated']) r,
       unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']) priv
  where (has_table_privilege(r, 'quotes.approvals', priv) or (priv in ('INSERT', 'UPDATE', 'REFERENCES')
                                                              and has_any_column_privilege(r, 'quotes.approvals', priv)))
    and not (r = 'authenticated' and priv = 'SELECT');
  if bad is not null then
    raise exception 'FAIL: the approvals are writable by a client role: %', bad;
  end if;
  if not (select relrowsecurity from pg_class where oid = 'quotes.approvals'::regclass) then
    raise exception 'FAIL: RLS is off on quotes.approvals';
  end if;
  if exists (select 1 from pg_policies where schemaname = 'quotes' and tablename = 'approvals' and cmd <> 'SELECT') then
    raise exception 'FAIL: the approvals have a client write policy';
  end if;
  raise notice 'ok: the agreement''s helpers and link function are closed to clients; its doors are open to a signed-in user; the approvals are read-only to clients';
end $$;

-- a published vertical quote with a phone and an e-mail, and one never published
insert into quotes.quotes (id, quote_number, customer_name, contact_person, phone, email, event_type,
                           event_date, guests, hours, content)
values ('cccccccc-0000-0000-0000-0000000005c1', 'RLS-TEST-AG', 'rls-test agree', 'rls contact',
        '050-3333333', 'rls@agree.test', 'יום צוות', current_date + 20, '25', '09:00–16:00',
        '{"layout":"verticals","items":[
           {"id":"g1","vertical":"venue","name":"rls venue","desc":"","qty":1,"price":100}],
          "vatRate":0.18,"discountPct":0,"depositPct":30}'),
       ('cccccccc-0000-0000-0000-0000000005c2', 'RLS-TEST-AG-OLD', 'rls-test unpublished', '', '', '', '', null, '', '',
        '{"layout":"verticals","items":[{"id":"h1","vertical":"venue","name":"x","desc":"","qty":1,"price":5}]}');
update quotes.settings set sharing_enabled = true, validity_days = 14;
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select quotes.publish_version('cccccccc-0000-0000-0000-0000000005c1', 0, '');
select quotes.set_share_link('cccccccc-0000-0000-0000-0000000005c1', 'create');
reset role;

create function pg_temp.tk() returns text language sql as $$
  select token from quotes.share_links where quote_id = 'cccccccc-0000-0000-0000-0000000005c1'
$$;
create function pg_temp.lv() returns jsonb language sql as $$
  delete from quotes.link_rate;
  select quotes.link_view(pg_temp.tk(), gen_random_uuid()::text)
$$;
create function pg_temp.la(ver integer, nm text) returns jsonb language sql as $$
  delete from quotes.link_rate;
  select quotes.link_approve(pg_temp.tk(), gen_random_uuid()::text, ver, nm)
$$;
create function pg_temp.lc(ver integer, anchor text) returns jsonb language sql as $$
  delete from quotes.link_rate;
  select quotes.link_comment(pg_temp.tk(), gen_random_uuid()::text, ver, anchor, 'on a clause', 'דנה')
$$;
create function pg_temp.ok(side text) returns bigint language sql as $$
  select count(*) from quotes.approvals where quote_id = 'cccccccc-0000-0000-0000-0000000005c1' and side = $1
$$;

-- publishing keeps the copy a contract takes; the link never shows it
select pg_temp.assert_rows('publish: the version keeps the quote as it stood, phone and e-mail included, for its contract',
  $q$ select 1 from quotes.quote_versions where quote_id = 'cccccccc-0000-0000-0000-0000000005c1' and version = 1
      and appendix ->> 'phone' = '050-3333333' and appendix ->> 'email' = 'rls@agree.test'
      and appendix -> 'content' -> 'items' -> 0 ->> 'id' = 'g1' $q$, 1);
select pg_temp.assert_rows('link: before anyone approved, nobody did, the customer may, and there is no contract',
  $q$ select 1 where pg_temp.lv() -> 'agreement' = '{"us":false,"you":false,"canApprove":true}'
      and pg_temp.lv() -> 'contract' = 'null' $q$, 1);
select pg_temp.assert_rows('link: the version''s copy (phone, e-mail) is nowhere in the answer',
  $q$ select 1 where position('050-3333333' in pg_temp.lv()::text) = 0 and position('rls@agree.test' in pg_temp.lv()::text) = 0 $q$, 1);

-- who may do what
select pg_temp.become_anon();
select pg_temp.assert_denied('anon cannot read the approvals', $q$ select 1 from quotes.approvals $q$);
select pg_temp.assert_denied('anon cannot approve',
  $q$ select quotes.approve_version('cccccccc-0000-0000-0000-0000000005c1', 1) $q$);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000003');
select pg_temp.assert_raises('staff: cannot approve (no quotes.manage)',
  $q$ select quotes.approve_version('cccccccc-0000-0000-0000-0000000005c1', 1) $q$, '(quotes.manage)');
select pg_temp.assert_raises('staff: ...nor ask what stands in the way (no quotes.view)',
  $q$ select quotes.approve_blocker('cccccccc-0000-0000-0000-0000000005c1') $q$, '(quotes.view)');
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000001');
select pg_temp.assert_denied('owner (a client JWT): cannot approve as the customer',
  $q$ select quotes.link_approve('AAAAAAAAAAAAAAAAAAAAAA', '', 1, 'x') $q$);
select pg_temp.assert_denied('owner: cannot write an approval directly',
  $q$ insert into quotes.approvals (quote_id, version, side, method) values ('cccccccc-0000-0000-0000-0000000005c1', 1, 'owner', 'owner') $q$);
select pg_temp.assert_raises('owner: a published quote is not approved by the status select',
  $q$ update quotes.quotes set status = 'approved' where id = 'cccccccc-0000-0000-0000-0000000005c1' $q$, 'שני הצדדים אישרו');
select pg_temp.assert_ok('owner: ...while a quote never published still is',
  $q$ update quotes.quotes set status = 'approved' where id = 'cccccccc-0000-0000-0000-0000000005c2' $q$);
select pg_temp.assert_raises('owner: a published quote''s contract waits for both approvals',
  $q$ select quotes.generate_contract('cccccccc-0000-0000-0000-0000000005c1') $q$, 'כששני הצדדים אישרו');
reset role;

-- Lev Yam approves only the version the customer sees
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_rows('blocker: nothing stands in the way after publishing',
  $q$ select 1 where quotes.approve_blocker('cccccccc-0000-0000-0000-0000000005c1') is null $q$, 1);
select pg_temp.assert_rows('blocker: none before the first version either (nothing to approve)',
  $q$ select 1 where quotes.approve_blocker('cccccccc-0000-0000-0000-0000000005c2') is null $q$, 1);
update quotes.quotes set notes = 'internal', phone = '050-4444444' where id = 'cccccccc-0000-0000-0000-0000000005c1';
select pg_temp.assert_rows('blocker: ...nor after a change the customer does not see (notes, phone)',
  $q$ select 1 where quotes.approve_blocker('cccccccc-0000-0000-0000-0000000005c1') is null $q$, 1);
update quotes.quotes set content = jsonb_set(content, '{items}', content -> 'items' || '[{"id":"g2","vertical":"food","name":"rls food","desc":"","qty":2,"price":10}]')
where id = 'cccccccc-0000-0000-0000-0000000005c1';
select pg_temp.assert_rows('blocker: a new line is unpublished, and says so',
  $q$ select 1 where quotes.approve_blocker('cccccccc-0000-0000-0000-0000000005c1') like '%שינויים שהלקוח עוד לא רואה%' $q$, 1);
select pg_temp.assert_raises('approve: refused while the quote holds what the customer does not see',
  $q$ select quotes.approve_version('cccccccc-0000-0000-0000-0000000005c1', 1) $q$, 'שינויים שהלקוח עוד לא רואה');
select pg_temp.assert_raises('approve: ...and so is recording the customer''s',
  $q$ select quotes.approve_version('cccccccc-0000-0000-0000-0000000005c1', 1, 'by phone') $q$, 'שינויים שהלקוח עוד לא רואה');
select quotes.publish_version('cccccccc-0000-0000-0000-0000000005c1', 1, '');
select pg_temp.assert_raises('approve: a version that is no longer the latest is refused',
  $q$ select quotes.approve_version('cccccccc-0000-0000-0000-0000000005c1', 1) $q$, 'גרסה חדשה יותר');
select pg_temp.assert_ok('approve: Lev Yam approves version 2',
  $q$ select quotes.approve_version('cccccccc-0000-0000-0000-0000000005c1', 2) $q$);
select pg_temp.assert_ok('approve: ...twice is once',
  $q$ select quotes.approve_version('cccccccc-0000-0000-0000-0000000005c1', 2) $q$);
reset role;
select pg_temp.assert_rows('approve: one approval, Lev Yam''s, by the user who gave it; the quote still waits',
  $q$ select 1 from quotes.approvals a join quotes.quotes q on q.id = a.quote_id
      where a.quote_id = 'cccccccc-0000-0000-0000-0000000005c1' and a.version = 2 and a.side = 'owner' and a.method = 'owner'
        and a.by_user = 'aaaaaaaa-0000-0000-0000-000000000002' and q.status = 'sent'
        and (select count(*) from quotes.approvals where quote_id = q.id) = 1 $q$, 1);
select pg_temp.assert_rows('link: the customer sees that Lev Yam approved, and may approve too',
  $q$ select 1 where pg_temp.lv() -> 'agreement' = '{"us":true,"you":false,"canApprove":true}' $q$, 1);

-- the customer approves on the link
select pg_temp.assert_rows('link approve: a version that is not on the link is stale',
  $q$ select 1 where pg_temp.la(1, 'דנה') = '{"error":"stale"}' and pg_temp.la(null, 'דנה') = '{"error":"stale"}' $q$, 1);
select pg_temp.assert_rows('link approve: a name is required, on one line, with nothing hidden in it',
  $q$ select 1 where pg_temp.la(2, '  ') ->> 'why' like 'השם חסר%'
      and pg_temp.la(2, null) ->> 'error' = 'invalid'
      and pg_temp.la(2, 'a' || chr(10) || 'b') ->> 'error' = 'invalid'
      and pg_temp.la(2, 'דנה' || chr(8238)) ->> 'error' = 'invalid'
      and pg_temp.la(2, repeat('x', 81)) ->> 'error' = 'invalid' $q$, 1);
select pg_temp.assert_rows('link approve: nothing was stored for those',
  $q$ select 1 where pg_temp.ok('customer') = 0 $q$, 1);
select pg_temp.assert_rows('link approve: both sides approved — the answer carries the agreement and the contract',
  $q$ select 1 where pg_temp.la(2, ' דנה לוי ') @> '{"agreement":{"us":true,"you":true,"canApprove":false}}'
      and jsonb_array_length(pg_temp.lv() -> 'contract' -> 'clauses') = 18 $q$, 1);
select pg_temp.assert_rows('agreed: the customer''s approval holds the name, trimmed; the quote is approved',
  $q$ select 1 from quotes.approvals a join quotes.quotes q on q.id = a.quote_id
      where a.quote_id = 'cccccccc-0000-0000-0000-0000000005c1' and a.side = 'customer' and a.method = 'link'
        and a.name = 'דנה לוי' and a.by_user is null and q.status = 'approved' $q$, 1);
select pg_temp.assert_rows('agreed: the contract is built, its appendix the version (its phone, not the one changed since)',
  $q$ select 1 from quotes.contracts c
      where c.quote_id = 'cccccccc-0000-0000-0000-0000000005c1' and c.status = 'draft' and c.content ->> 'v' = '2'
        and c.content -> 'appendix' = (select appendix from quotes.quote_versions
                                       where quote_id = c.quote_id and version = 2)
        and c.content -> 'appendix' ->> 'phone' = '050-4444444'
        and c.content -> 'facts' @> '[{"key":"phone","value":"050-4444444"}]' $q$, 1);
select pg_temp.assert_rows('link: the contract shows its lines without the phone and the e-mail, and no empty line',
  $q$ select 1 where pg_temp.lv() -> 'contract' -> 'facts' @> '[{"label":"שם הלקוח","value":"rls-test agree"}]'
      and position('050-4444444' in pg_temp.lv()::text) = 0 and position('rls@agree.test' in pg_temp.lv()::text) = 0
      and not exists (select 1 from jsonb_array_elements(pg_temp.lv() -> 'contract' -> 'facts') f where f ->> 'value' = '')
      and pg_temp.lv() -> 'contract' -> 'clauses' -> 0 ?& array['id', 'title', 'text'] $q$, 1);
select pg_temp.assert_rows('link approve: again is the same answer, and no second approval',
  $q$ select 1 where pg_temp.la(2, 'someone') -> 'agreement' ->> 'you' = 'true' and pg_temp.ok('customer') = 1 $q$, 1);
select pg_temp.assert_rows('comment: a clause of the contract the link shows takes a message; one it does not is refused',
  $q$ select 1 where pg_temp.lc(2, 'clause:k1') -> 'talk' -> 'threads' @> '[{"anchor":"clause:k1"}]'
      and pg_temp.lc(2, 'clause:nope') ->> 'error' = 'invalid' $q$, 1);
do $$
begin
  update quotes.approvals set note = 'x' where quote_id = 'cccccccc-0000-0000-0000-0000000005c1';
  raise exception 'FAIL: an approval was changed';
exception when raise_exception then
  if sqlerrm not like 'אישור שניתן%' then raise; end if;
  raise notice 'ok: an approval given is never changed';
end $$;

-- the agreement holds the status
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('agreed: back to sent by the status select is refused',
  $q$ update quotes.quotes set status = 'sent' where id = 'cccccccc-0000-0000-0000-0000000005c1' $q$, 'שינוי הוא גרסה חדשה');
select pg_temp.assert_ok('agreed: ...declined is not',
  $q$ update quotes.quotes set status = 'declined' where id = 'cccccccc-0000-0000-0000-0000000005c1' $q$);
select pg_temp.assert_ok('agreed: ...and back to approved, the agreement standing',
  $q$ update quotes.quotes set status = 'approved' where id = 'cccccccc-0000-0000-0000-0000000005c1' $q$);
-- the contract keeps the agreed version, whatever the working copy says since
update quotes.quotes set customer_name = 'rls-test renamed' where id = 'cccccccc-0000-0000-0000-0000000005c1';
select pg_temp.assert_rows('contract: the working copy changed, the agreed version did not: nothing to refresh',
  $q$ select 1 from quotes.contracts c where c.quote_id = 'cccccccc-0000-0000-0000-0000000005c1' and quotes.contract_stale(c.id) = false $q$, 1);
select pg_temp.assert_ok('contract: refreshing it after the quote changed',
  $q$ select quotes.generate_contract('cccccccc-0000-0000-0000-0000000005c1', 'refresh') $q$);
reset role;
select pg_temp.assert_rows('contract: ...takes the agreed version again, not the working copy',
  $q$ select 1 from quotes.contracts where quote_id = 'cccccccc-0000-0000-0000-0000000005c1'
      and content ->> 'customer' = 'rls-test agree' and content -> 'appendix' ->> 'customer_name' = 'rls-test agree' $q$, 1);

-- a new version voids the approvals and the unsigned contract
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select quotes.publish_version('cccccccc-0000-0000-0000-0000000005c1', 2, 'renamed');
reset role;
select pg_temp.assert_rows('publish: the quote waits for an answer again, its unsigned contract gone',
  $q$ select 1 from quotes.quotes q where q.id = 'cccccccc-0000-0000-0000-0000000005c1' and q.status = 'sent'
      and not exists (select 1 from quotes.contracts c where c.quote_id = q.id)
      and not quotes.is_agreed(q.id) $q$, 1);
select pg_temp.assert_rows('publish: ...the approvals of version 2 stay as history, and the link shows none on 3',
  $q$ select 1 where pg_temp.ok('owner') = 1 and pg_temp.ok('customer') = 1
      and pg_temp.lv() -> 'agreement' = '{"us":false,"you":false,"canApprove":true}'
      and pg_temp.lv() -> 'contract' = 'null' $q$, 1);
select pg_temp.assert_rows('publish: a clause thread is off the page with the contract',
  $q$ select 1 where not pg_temp.lv() -> 'talk' -> 'threads' @> '[{"anchor":"clause:k1"}]'
      and pg_temp.lc(3, 'clause:k1') ->> 'error' = 'invalid' $q$, 1);

-- the customer approved by phone: Lev Yam records it, with a note; either order
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('manual: the note is one line',
  $q$ select quotes.approve_version('cccccccc-0000-0000-0000-0000000005c1', 3, 'a' || chr(10) || 'b') $q$, 'איך הלקוח אישר');
select pg_temp.assert_raises('manual: ...of at most 140',
  $q$ select quotes.approve_version('cccccccc-0000-0000-0000-0000000005c1', 3, repeat('x', 141)) $q$, 'איך הלקוח אישר');
select pg_temp.assert_raises('manual: ...and not empty',
  $q$ select quotes.approve_version('cccccccc-0000-0000-0000-0000000005c1', 3, '  ') $q$, 'איך הלקוח אישר');
select pg_temp.assert_ok('manual: the customer''s approval, recorded',
  $q$ select quotes.approve_version('cccccccc-0000-0000-0000-0000000005c1', 3, '  אישרה בשיחת טלפון ') $q$);
reset role;
select pg_temp.assert_rows('manual: stored as the customer''s, by Lev Yam, with the note trimmed; nothing agreed yet',
  $q$ select 1 from quotes.approvals a join quotes.quotes q on q.id = a.quote_id
      where a.quote_id = 'cccccccc-0000-0000-0000-0000000005c1' and a.version = 3 and a.side = 'customer'
        and a.method = 'owner_manual' and a.note = 'אישרה בשיחת טלפון' and a.name is null
        and a.by_user = 'aaaaaaaa-0000-0000-0000-000000000002' and q.status = 'sent' $q$, 1);
select pg_temp.assert_rows('link: an approval recorded for the customer counts as theirs; approving again changes nothing',
  $q$ select 1 where pg_temp.lv() -> 'agreement' = '{"us":false,"you":true,"canApprove":false}'
      and pg_temp.la(3, 'דנה') -> 'contract' = 'null'
      and (select count(*) from quotes.approvals where quote_id = 'cccccccc-0000-0000-0000-0000000005c1' and version = 3) = 1 $q$, 1);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_ok('manual: Lev Yam approves second',
  $q$ select quotes.approve_version('cccccccc-0000-0000-0000-0000000005c1', 3) $q$);
reset role;
select pg_temp.assert_rows('manual: ...the quote is agreed, its contract built from version 3',
  $q$ select 1 from quotes.quotes q join quotes.contracts c on c.quote_id = q.id
      where q.id = 'cccccccc-0000-0000-0000-0000000005c1' and q.status = 'approved'
        and c.content -> 'appendix' = (select appendix from quotes.quote_versions where quote_id = q.id and version = 3)
        and c.content ->> 'customer' = 'rls-test renamed' $q$, 1);

-- what an approval needs: a quote waiting for an answer, in its validity, a template, a kept copy
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_rows('publish: nothing changed since version 3, and the share tab is told',
  $q$ select 1 where quotes.publish_due('cccccccc-0000-0000-0000-0000000005c1') = false $q$, 1);
select pg_temp.assert_raises('publish: ...a version that says the same is refused, the approvals and the contract stay',
  $q$ select quotes.publish_version('cccccccc-0000-0000-0000-0000000005c1', 3, 'again') $q$, 'לא השתנה דבר');
reset role;
select pg_temp.assert_rows('publish: ...they did',
  $q$ select 1 from quotes.contracts where quote_id = 'cccccccc-0000-0000-0000-0000000005c1' and quotes.is_agreed('cccccccc-0000-0000-0000-0000000005c1') $q$, 1);
update quotes.quotes set phone = '050-3333334' where id = 'cccccccc-0000-0000-0000-0000000005c1';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_rows('publish: a new phone is a change: the contract holds it',
  $q$ select 1 where quotes.publish_due('cccccccc-0000-0000-0000-0000000005c1') $q$, 1);
select quotes.publish_version('cccccccc-0000-0000-0000-0000000005c1', 3, '');
reset role;
update quotes.quotes set valid_until = pg_temp.il_today() - 1 where id = 'cccccccc-0000-0000-0000-0000000005c1';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('approve: not past the validity',
  $q$ select quotes.approve_version('cccccccc-0000-0000-0000-0000000005c1', 4) $q$, 'ועוד בתוקף');
select pg_temp.assert_rows('blocker: ...which the share tab is told',
  $q$ select 1 where quotes.approve_blocker('cccccccc-0000-0000-0000-0000000005c1') like '%ועוד בתוקף%' $q$, 1);
reset role;
select pg_temp.assert_rows('link approve: an expired quote is closed, and offers no approval',
  $q$ select 1 where pg_temp.la(4, 'דנה') = '{"error":"closed"}' and pg_temp.lv() -> 'agreement' ->> 'canApprove' = 'false' $q$, 1);
update quotes.quotes set valid_until = pg_temp.il_today() + 3 where id = 'cccccccc-0000-0000-0000-0000000005c1';
create temp table agree_template as select contract_template from quotes.settings where id;
update quotes.settings set contract_template = '{}';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('approve: not while the contract template is empty',
  $q$ select quotes.approve_version('cccccccc-0000-0000-0000-0000000005c1', 4) $q$, 'תבנית ההסכם ריקה');
select pg_temp.assert_rows('blocker: ...and the share tab is told why',
  $q$ select 1 where quotes.approve_blocker('cccccccc-0000-0000-0000-0000000005c1') like 'תבנית ההסכם ריקה%' $q$, 1);
reset role;
select pg_temp.assert_rows('link: ...nor does the customer get to approve; asking says so in their words',
  $q$ select 1 where pg_temp.lv() -> 'agreement' ->> 'canApprove' = 'false'
      and pg_temp.la(4, 'דנה') ->> 'why' like 'אי אפשר לאשר%' and pg_temp.ok('customer') = 2 $q$, 1);
update quotes.settings set contract_template = (select contract_template from agree_template);
alter table quotes.quote_versions disable trigger quotes_versions_published;
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select quotes.publish_version('cccccccc-0000-0000-0000-0000000005c1', 4, '');
select pg_temp.assert_raises('approve: a version published before 67 kept no copy — publish again',
  $q$ select quotes.approve_version('cccccccc-0000-0000-0000-0000000005c1', 5) $q$, 'פרסמו גרסה חדשה');
reset role;
alter table quotes.quote_versions enable trigger quotes_versions_published;

-- the customer first on the link, then Lev Yam
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_rows('publish: a version with no kept copy can be published again as it is',
  $q$ select 1 where quotes.publish_due('cccccccc-0000-0000-0000-0000000005c1') $q$, 1);
select quotes.publish_version('cccccccc-0000-0000-0000-0000000005c1', 5, '');
reset role;
select pg_temp.assert_rows('link first: the customer approves, the quote still waits for Lev Yam',
  $q$ select 1 where pg_temp.la(6, 'דנה') @> '{"agreement":{"us":false,"you":true,"canApprove":false},"contract":null}'
      and (select status from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000005c1') = 'sent' $q$, 1);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_ok('link first: ...Lev Yam approves',
  $q$ select quotes.approve_version('cccccccc-0000-0000-0000-0000000005c1', 6) $q$);
reset role;
select pg_temp.assert_rows('link first: ...and the link shows the contract',
  $q$ select 1 where pg_temp.lv() @> '{"state":"open","agreement":{"us":true,"you":true}}'
      and pg_temp.lv() -> 'contract' ? 'clauses' $q$, 1);

-- an agreed quote does not go back to waiting by way of another status (the gate's reviews)
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_ok('agreed: may be declined',
  $q$ update quotes.quotes set status = 'declined' where id = 'cccccccc-0000-0000-0000-0000000005c1' $q$);
select pg_temp.assert_raises('agreed: ...but not sent again from there without a new version',
  $q$ update quotes.quotes set status = 'sent' where id = 'cccccccc-0000-0000-0000-0000000005c1' $q$, 'שני הצדדים אישרו');
select pg_temp.assert_raises('agreed: ...nor marked expired',
  $q$ update quotes.quotes set status = 'expired' where id = 'cccccccc-0000-0000-0000-0000000005c1' $q$, 'שני הצדדים אישרו');
select pg_temp.assert_ok('agreed: ...and approved again from declined',
  $q$ update quotes.quotes set status = 'approved' where id = 'cccccccc-0000-0000-0000-0000000005c1' $q$);
reset role;

-- signed: nothing more is approved
insert into quotes.quotes (id, quote_number, customer_name, event_date, content)
values ('cccccccc-0000-0000-0000-0000000005c3', 'RLS-TEST-AG-S', 'rls-test signed', current_date + 20,
        '{"layout":"verticals","items":[{"id":"s1","vertical":"venue","name":"x","desc":"","qty":1,"price":5}]}');
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select quotes.publish_version('cccccccc-0000-0000-0000-0000000005c3', 0, '');
reset role;
insert into quotes.contracts (quote_id, status, signed_date, signed_name, signed_at)
values ('cccccccc-0000-0000-0000-0000000005c3', 'signed', current_date, 'rls-test signer', now());
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('signed: no approval',
  $q$ select quotes.approve_version('cccccccc-0000-0000-0000-0000000005c3', 1) $q$, 'ההסכם כבר נחתם');
reset role;

-- the Edge Function's role
set local role service_role;
select pg_temp.assert_ok('the Edge Function''s role approves as the customer',
  $q$ select quotes.link_approve('AAAAAAAAAAAAAAAAAAAAAA', 'x9', 1, 'x') $q$);
select pg_temp.assert_denied('...and reads no approval', $q$ select 1 from quotes.approvals $q$);
select pg_temp.assert_denied('...nor approves as Lev Yam',
  $q$ select quotes.approve_version('cccccccc-0000-0000-0000-0000000005c1', 6) $q$);
reset role;

-- quotes.manage without quotes.view, and the other way round
insert into auth.users (instance_id, id, aud, role, email, encrypted_password, banned_until, created_at, updated_at)
values ('00000000-0000-0000-0000-000000000000', 'aaaaaaaa-0000-0000-0000-000000000008',
        'authenticated', 'authenticated', 'rls-test-agreemanage@levyam.test',
        extensions.crypt(gen_random_uuid()::text, extensions.gen_salt('bf')), 'infinity', now(), now());
insert into core.roles (key, label_he, label_ar) values ('rls-agree-manage', 'בדיקה', 'اختبار');
insert into core.role_permissions (role_id, permission_id)
select r.id, p.id from core.roles r join core.permissions p on p.key = 'quotes.manage' where r.key = 'rls-agree-manage';
insert into core.user_roles (user_id, role_id)
select 'aaaaaaaa-0000-0000-0000-000000000008', id from core.roles where key = 'rls-agree-manage';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000008');
select pg_temp.assert_raises('manage without view: cannot approve (it returns the whole quote)',
  $q$ select quotes.approve_version('cccccccc-0000-0000-0000-0000000005c1', 6) $q$, '(quotes.view)');
select pg_temp.assert_rows('manage without view: reads no approval',
  $q$ select 1 from quotes.approvals $q$, 0);
reset role;
delete from core.role_permissions where role_id = (select id from core.roles where key = 'rls-agree-manage');
insert into core.role_permissions (role_id, permission_id)
select r.id, p.id from core.roles r join core.permissions p on p.key = 'quotes.view' where r.key = 'rls-agree-manage';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000008');
select pg_temp.assert_rows('view without manage: reads the approvals',
  $q$ select 1 from quotes.approvals where quote_id = 'cccccccc-0000-0000-0000-0000000005c1' $q$, 6);
select pg_temp.assert_raises('view without manage: cannot approve',
  $q$ select quotes.approve_version('cccccccc-0000-0000-0000-0000000005c1', 6) $q$, '(quotes.manage)');
reset role;
-- manage and view without quotes.contracts: the agreement still builds the contract, and a new
-- version still deletes one not signed — the contract is the agreement's, not this user's edit
insert into core.role_permissions (role_id, permission_id)
select r.id, p.id from core.roles r join core.permissions p on p.key = 'quotes.manage' where r.key = 'rls-agree-manage';
update quotes.quotes set guests = '26' where id = 'cccccccc-0000-0000-0000-0000000005c1';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000008');
select pg_temp.assert_raises('manage + view, no contracts: builds no contract by hand',
  $q$ select quotes.generate_contract('cccccccc-0000-0000-0000-0000000005c1', 'rebuild') $q$, '(quotes.contracts)');
select pg_temp.assert_ok('manage + view, no contracts: publishes a new version',
  $q$ select quotes.publish_version('cccccccc-0000-0000-0000-0000000005c1', 6, '') $q$);
reset role;
select pg_temp.assert_rows('...which deleted the unsigned contract',
  $q$ select 1 from quotes.contracts where quote_id = 'cccccccc-0000-0000-0000-0000000005c1' $q$, 0);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000008');
select pg_temp.assert_ok('manage + view, no contracts: records the customer''s approval',
  $q$ select quotes.approve_version('cccccccc-0000-0000-0000-0000000005c1', 7, 'rls phone') $q$);
select pg_temp.assert_raises('manage + view, no contracts: ...and does not commit Lev Yam to a contract',
  $q$ select quotes.approve_version('cccccccc-0000-0000-0000-0000000005c1', 7) $q$, '(quotes.contracts)');
reset role;
insert into core.role_permissions (role_id, permission_id)
select r.id, p.id from core.roles r join core.permissions p on p.key = 'quotes.contracts' where r.key = 'rls-agree-manage';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000008');
select pg_temp.assert_ok('manage + view + contracts: approves for Lev Yam',
  $q$ select quotes.approve_version('cccccccc-0000-0000-0000-0000000005c1', 7) $q$);
reset role;
select pg_temp.assert_rows('...and the agreement built the contract',
  $q$ select 1 from quotes.contracts where quote_id = 'cccccccc-0000-0000-0000-0000000005c1' $q$, 1);
rollback to savepoint quotes_agree;

-- =====================================================================
--  SIGNING — on the link and on paper; the money of a signed quote
--  (68_quotes_signing.sql, the quotes-docs policies of 50_storage.sql)
-- =====================================================================
reset role;
savepoint quotes_sign;
do $$
declare
  helpers text[] := array['quotes.signature_immutable()', 'quotes.contract_hash(jsonb)', 'quotes.id_number(text)',
                          'quotes.contract_terms(quotes.contracts)', 'quotes.signed_hash(quotes.contracts)',
                          'quotes.unpublished_changes(uuid)', 'quotes.awaits_agreement(uuid)', 'quotes.sign_blocker(quotes.contracts)',
                          'quotes.sig_strokes(jsonb)', 'quotes.owner_signature_ok(text)', 'quotes.money_rules()',
                          'quotes.sign_contract(quotes.contracts,text,text,integer,text,jsonb,text,inet,text,text,uuid)',
                          'quotes.link_contract(uuid)', 'quotes.contract_to_sign(uuid,timestamp with time zone)'];
  doors   text[] := array['quotes.mark_signed_paper(uuid,timestamp with time zone,text,text)', 'quotes.sign_without_customer(uuid,timestamp with time zone)', 'quotes.contract_sign_blocker(uuid)', 'quotes.contract_stale(uuid)'];
  links   text[] := array['quotes.link_sign(text,text,integer,text,text,text,jsonb,text,text)'];
  bad     text;
begin
  select string_agg(f, ', ') into bad from unnest(helpers || links) f
  where has_function_privilege('anon', f, 'execute') or has_function_privilege('authenticated', f, 'execute');
  if bad is not null then
    raise exception 'FAIL: a signing helper or link function is executable by a client role: %', bad;
  end if;
  select string_agg(f, ', ') into bad from unnest(helpers || doors) f
  where has_function_privilege('service_role', f, 'execute');
  if bad is not null then
    raise exception 'FAIL: the Edge Function''s role can run a signing helper or owner door: %', bad;
  end if;
  select string_agg(f, ', ') into bad from unnest(doors) f
  where has_function_privilege('anon', f, 'execute') or not has_function_privilege('authenticated', f, 'execute');
  if bad is not null then
    raise exception 'FAIL: a signing door is open to anon, or closed to a signed-in user: %', bad;
  end if;
  select string_agg(f, ', ') into bad from unnest(links) f
  where not has_function_privilege('service_role', f, 'execute');
  if bad is not null then
    raise exception 'FAIL: link_sign is closed to the Edge Function: %', bad;
  end if;
  select string_agg(p.oid::regprocedure::text, ', ') into bad
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'quotes'
    and p.proname in (select split_part(split_part(f, '(', 1), '.', 2) from unnest(doors || links || helpers) f)
    and p.oid::regprocedure::text <> all (doors || links || helpers);
  if bad is not null then
    raise exception 'FAIL: a signing function has an overload the matrix does not check: %', bad;
  end if;
  select string_agg(r || ':' || priv, ', ') into bad
  from unnest(array['anon', 'authenticated']) r,
       unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']) priv
  where (has_table_privilege(r, 'quotes.contract_signatures', priv)
         or (priv in ('INSERT', 'UPDATE', 'REFERENCES') and has_any_column_privilege(r, 'quotes.contract_signatures', priv)))
    and not (r = 'authenticated' and priv = 'SELECT');
  if bad is not null then
    raise exception 'FAIL: the signing records are writable by a client role: %', bad;
  end if;
  if not (select relrowsecurity from pg_class where oid = 'quotes.contract_signatures'::regclass) then
    raise exception 'FAIL: RLS is off on quotes.contract_signatures';
  end if;
  if exists (select 1 from pg_policies where schemaname = 'quotes' and tablename = 'contract_signatures' and cmd <> 'SELECT') then
    raise exception 'FAIL: the signing records have a client write policy';
  end if;
  -- the signed file: read and a new file, never an update or a delete
  select string_agg(policyname || ':' || cmd, ', ' order by policyname) into bad
  from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname like 'quotes_docs%';
  if bad is distinct from 'quotes_docs_insert:INSERT, quotes_docs_select:SELECT' then
    raise exception 'FAIL: the quotes-docs policies are not exactly a read and a new file: %', bad;
  end if;
  if exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects'
             and policyname not like 'quotes_docs%' and coalesce(qual, '') || coalesce(with_check, '') like '%quotes-docs%') then
    raise exception 'FAIL: another storage policy reaches quotes-docs';
  end if;
  raise notice 'ok: the signing''s helpers and link function are closed to clients; its door is open to a signed-in user; the records are read-only; quotes-docs takes a read and a new file only';
end $$;

-- the ID and company number rule, and what a drawn signature may be
select pg_temp.assert_rows('id number: five to nine digits with the check digit right, padded to nine',
  $q$ select 1 where quotes.id_number('123456782') = '123456782' and quotes.id_number(' 12345678-2 ') = '123456782'
      and quotes.id_number('18') is null and quotes.id_number('00018') = '000000018'
      and quotes.id_number('123456789') is null and quotes.id_number('12a456782') is null
      and quotes.id_number('00000') is null and quotes.id_number('1234567820') is null
      and quotes.id_number(null) is null and quotes.id_number('١٢٣٤٥٦٧٨٢') = '123456782'
      and quotes.id_number('۱۲۳۴۵۶۷۸۲') = '123456782' $q$, 1);
select pg_temp.assert_rows('strokes: rebuilt from their numbers alone, rounded, any other key dropped',
  $q$ select 1 where quotes.sig_strokes('[{"aspect":2.5,"pts":[0.1,0.2,0.3,0.4,0.5,0.1234],"x":"<b>"}]')
      = '[{"aspect":2.5,"pts":[0.1,0.2,0.3,0.4,0.5,0.123]}]' $q$, 1);
select pg_temp.assert_rows('strokes: anything else is no signature',
  $q$ select 1 where quotes.sig_strokes('[]') is null and quotes.sig_strokes('{}') is null and quotes.sig_strokes(null) is null
      and quotes.sig_strokes('[{"aspect":2,"pts":[0.1,0.2]}]') is null
      and quotes.sig_strokes('[{"aspect":2,"pts":[0.1,0.2,0.3,0.4,0.5]}]') is null
      and quotes.sig_strokes('[{"aspect":2,"pts":[0.1,0.2,0.3,0.4,0.5,1.5]}]') is null
      and quotes.sig_strokes('[{"aspect":2,"pts":[0.1,0.2,0.3,0.4,0.5,"0.6"]}]') is null
      and quotes.sig_strokes('[{"aspect":"2","pts":[0.1,0.2,0.3,0.4,0.5,0.6]}]') is null
      and quotes.sig_strokes('[{"aspect":50,"pts":[0.1,0.2,0.3,0.4,0.5,0.6]}]') is null
      and quotes.sig_strokes('[[0.1,0.2,0.3,0.4,0.5,0.6]]') is null
      and quotes.sig_strokes(jsonb_build_array(jsonb_build_object('aspect', 2,
            'pts', (select jsonb_agg(0.5) from generate_series(1, 4002))))) is null $q$, 1);

-- two agreed quotes, each with its link and its contract
insert into quotes.quotes (id, quote_number, customer_name, event_date, content)
values ('cccccccc-0000-0000-0000-0000000006c1', 'RLS-TEST-SG', 'rls-test sign', current_date + 20,
        '{"layout":"verticals","items":[{"id":"s1","vertical":"venue","name":"rls venue","desc":"","qty":1,"price":100}],
          "vatRate":0.18,"discountPct":0,"depositPct":30}'),
       ('cccccccc-0000-0000-0000-0000000006c2', 'RLS-TEST-SG-P', 'rls-test paper', current_date + 25,
        '{"layout":"verticals","items":[{"id":"p1","vertical":"venue","name":"rls venue","desc":"","qty":1,"price":50}],
          "vatRate":0.18,"discountPct":0,"depositPct":30}'),
       ('cccccccc-0000-0000-0000-0000000006c3', 'RLS-TEST-SG-M', 'rls-test money', current_date + 25,
        -- a flat body: an old quote, which keeps its manual 'paid' step
        '{"items":[{"id":"m1","desc":"rls venue","qty":"1","price":"50"}],"vatRate":0.18,"depositPct":"30"}');
update quotes.settings set sharing_enabled = true, validity_days = 14;
update quotes.owner_secrets set owner_signature = 'data:image/png;base64,iVBORw0KGgo=';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select quotes.publish_version(id, 0, '') from quotes.quotes where id in ('cccccccc-0000-0000-0000-0000000006c1', 'cccccccc-0000-0000-0000-0000000006c2');
select quotes.set_share_link(id, 'create') from quotes.quotes where id in ('cccccccc-0000-0000-0000-0000000006c1', 'cccccccc-0000-0000-0000-0000000006c2');
select quotes.approve_version(id, 1) from quotes.quotes where id in ('cccccccc-0000-0000-0000-0000000006c1', 'cccccccc-0000-0000-0000-0000000006c2');
select quotes.approve_version('cccccccc-0000-0000-0000-0000000006c2', 1, 'rls phone');
reset role;

create function pg_temp.stk(qid uuid) returns text language sql as $$
  select token from quotes.share_links where quote_id = qid
$$;
create function pg_temp.slv(qid uuid) returns jsonb language sql as $$
  delete from quotes.link_rate;
  select quotes.link_view(pg_temp.stk(qid), gen_random_uuid()::text)
$$;
create function pg_temp.sh() returns text language sql as $$
  select pg_temp.slv('cccccccc-0000-0000-0000-0000000006c1') -> 'contract' ->> 'hash'
$$;
create function pg_temp.ls(ver integer, hash text, nm text, idn text, ink jsonb) returns jsonb language sql as $$
  delete from quotes.link_rate;
  select quotes.link_sign(pg_temp.stk('cccccccc-0000-0000-0000-0000000006c1'), gen_random_uuid()::text, ver, hash, nm, idn, ink,
                          '203.0.113.7', 'rls-agent' || chr(10) || 'x')
$$;
create function pg_temp.ink() returns jsonb language sql as $$
  select '[{"aspect":3,"pts":[0.1,0.2,0.3,0.4,0.5,0.6]},{"aspect":3,"pts":[0.7,0.7]}]'::jsonb
$$;
create function pg_temp.nsig() returns bigint language sql as $$
  select count(*) from quotes.contract_signatures
  where quote_id in ('cccccccc-0000-0000-0000-0000000006c1', 'cccccccc-0000-0000-0000-0000000006c2')
$$;

-- the first is agreed on the link (Lev Yam approved above), the second by phone
select quotes.link_approve(pg_temp.stk('cccccccc-0000-0000-0000-0000000006c1'), gen_random_uuid()::text, 1, 'דנה לוי');
select pg_temp.assert_rows('link: the agreed contract carries its terms — the parties, Lev Yam''s signer, the declaration — their hash, and no signature yet',
  $q$ select 1 from quotes.contracts c
      where c.quote_id = 'cccccccc-0000-0000-0000-0000000006c1' and c.status = 'draft'
        and pg_temp.sh() = quotes.contract_hash(quotes.contract_terms(c))
        and (pg_temp.slv(c.quote_id) -> 'contract') - 'hash' - 'signed' = quotes.contract_terms(c)
        and pg_temp.slv(c.quote_id) -> 'contract' ->> 'declaration' = c.content ->> 'declaration'
        and c.content ->> 'declaration' <> '' and pg_temp.slv(c.quote_id) -> 'contract' ->> 'company' = c.content ->> 'company'
        and pg_temp.slv(c.quote_id) -> 'contract' ? 'signer' and pg_temp.slv(c.quote_id) -> 'contract' ? 'customer'
        and pg_temp.slv(c.quote_id) -> 'contract' -> 'signed' = 'null' $q$, 1);

-- who may sign how
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000001');
select pg_temp.assert_denied('owner (a client JWT): cannot sign as the customer',
  $q$ select quotes.link_sign('AAAAAAAAAAAAAAAAAAAAAA', '', 1, '', '', '', '[]', null, null) $q$);
select pg_temp.assert_denied('owner: cannot write a signing record directly',
  $q$ insert into quotes.contract_signatures (contract_id, quote_id, method, signer_name, content_hash)
      select id, quote_id, 'paper', 'x', repeat('0', 64) from quotes.contracts where quote_id = 'cccccccc-0000-0000-0000-0000000006c1' $q$);
reset role;
select pg_temp.become_anon();
select pg_temp.assert_denied('anon cannot read the signing records', $q$ select 1 from quotes.contract_signatures $q$);
reset role;

-- what the customer sends is checked before anything is stored
select pg_temp.assert_rows('link sign: a contract other than the one there now is stale (a hash changed, none, a version)',
  $q$ select 1 where pg_temp.ls(1, repeat('0', 64), 'דנה', '123456782', pg_temp.ink()) = '{"error":"stale"}'
      and pg_temp.ls(1, null, 'דנה', '123456782', pg_temp.ink()) = '{"error":"stale"}'
      and pg_temp.ls(2, pg_temp.sh(), 'דנה', '123456782', pg_temp.ink()) = '{"error":"stale"}' $q$, 1);
-- the declaration is part of what is signed: changed after the page read it, the signing is stale
create temp table sign_seen as select pg_temp.sh() as h;
update quotes.contracts set content = jsonb_set(content, '{declaration}', to_jsonb('rls: another declaration'::text))
  where quote_id = 'cccccccc-0000-0000-0000-0000000006c1';
select pg_temp.assert_rows('link sign: a declaration changed since the page read it is stale, and nothing is stored',
  $q$ select 1 from sign_seen where pg_temp.ls(1, h, 'דנה', '123456782', pg_temp.ink()) = '{"error":"stale"}'
      and pg_temp.sh() <> h and pg_temp.nsig() = 0 $q$, 1);
-- the quote changed after it was agreed and not published: the money would not be what was agreed
create temp table sign_was as select content from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000006c1';
update quotes.quotes set content = jsonb_set(content, '{items,0,price}', '777') where id = 'cccccccc-0000-0000-0000-0000000006c1';
select pg_temp.assert_rows('link sign: a quote changed since it was agreed is not signed (the money would not be the agreed), and nothing is stored',
  $q$ select 1 where pg_temp.ls(1, pg_temp.sh(), 'דנה', '123456782', pg_temp.ink()) ->> 'why' like 'בהצעה או בהסכם יש שינויים%'
      and quotes.unpublished_changes('cccccccc-0000-0000-0000-0000000006c1') and pg_temp.nsig() = 0 $q$, 1);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_rows('contract screen: ...and Lev Yam is told why',
  $q$ select 1 from quotes.contracts c where c.quote_id = 'cccccccc-0000-0000-0000-0000000006c1'
      and quotes.contract_sign_blocker(c.id) like 'בהצעה יש שינויים שלא פורסמו%' $q$, 1);
reset role;
update quotes.quotes q set content = w.content from sign_was w where q.id = 'cccccccc-0000-0000-0000-0000000006c1';
select pg_temp.assert_rows('link sign: ...and a quote put back as it was agreed has none',
  $q$ select 1 from quotes.contracts c where c.quote_id = 'cccccccc-0000-0000-0000-0000000006c1'
      and not quotes.unpublished_changes(c.quote_id) and quotes.sign_blocker(c) is null $q$, 1);
-- the appendix (נספח א׳) the signed copy prints must be the version agreed to
create temp table appx_was as select content -> 'appendix' as a from quotes.contracts where quote_id = 'cccccccc-0000-0000-0000-0000000006c1';
update quotes.contracts set content = jsonb_set(content, '{appendix,final_price}', '1') where quote_id = 'cccccccc-0000-0000-0000-0000000006c1';
select pg_temp.assert_rows('link sign: a contract whose appendix is not the agreed version is not signed, and nothing is stored',
  $q$ select 1 from quotes.contracts c where c.quote_id = 'cccccccc-0000-0000-0000-0000000006c1'
      and pg_temp.ls(1, pg_temp.sh(), 'דנה', '123456782', pg_temp.ink()) ->> 'why' like 'בהצעה או בהסכם יש שינויים%'
      and quotes.sign_blocker(c) like 'נספח ההסכם אינו הגרסה שאושרה%' and pg_temp.nsig() = 0 $q$, 1);
update quotes.contracts k set content = jsonb_set(k.content, '{appendix}', w.a) from appx_was w where k.quote_id = 'cccccccc-0000-0000-0000-0000000006c1';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_rows('contract screen: an agreed contract as built has nothing in the way',
  $q$ select 1 from quotes.contracts c where c.quote_id = 'cccccccc-0000-0000-0000-0000000006c1' and quotes.contract_sign_blocker(c.id) is null $q$, 1);
reset role;
select pg_temp.assert_rows('link sign: a name, an ID number and a signature are required, as stored',
  $q$ select 1 where pg_temp.ls(1, pg_temp.sh(), '  ', '123456782', pg_temp.ink()) ->> 'why' like 'השם חסר%'
      and pg_temp.ls(1, pg_temp.sh(), 'דנה' || chr(8238), '123456782', pg_temp.ink()) ->> 'error' = 'invalid'
      and pg_temp.ls(1, pg_temp.sh(), 'דנה', '123456789', pg_temp.ink()) ->> 'why' like 'מספר הזהות%'
      and pg_temp.ls(1, pg_temp.sh(), 'דנה', '', pg_temp.ink()) ->> 'error' = 'invalid'
      and pg_temp.ls(1, pg_temp.sh(), 'דנה', '123456782', '[]') ->> 'why' like 'החתימה ריקה%'
      and pg_temp.ls(1, pg_temp.sh(), 'דנה', '123456782', '"data:image/png;base64,AAAA"') ->> 'error' = 'invalid' $q$, 1);
select pg_temp.assert_rows('link sign: nothing was stored for those, and the contract still waits',
  $q$ select 1 from quotes.contracts where quote_id = 'cccccccc-0000-0000-0000-0000000006c1' and status = 'draft'
      and pg_temp.nsig() = 0 $q$, 1);

-- the customer signs
create temp table sign_answer as
  select pg_temp.ls(1, pg_temp.sh(), ' דנה לוי ', ' 12345678-2 ', pg_temp.ink()) as a;
select pg_temp.assert_rows('link sign: the answer carries the signed contract — the name, how, the strokes, Lev Yam''s signature',
  $q$ select 1 from sign_answer
      where a -> 'contract' -> 'signed' @> '{"name":"דנה לוי","method":"link","us":"data:image/png;base64,iVBORw0KGgo="}'
        and a -> 'contract' -> 'signed' -> 'strokes' = pg_temp.ink()
        and a -> 'contract' -> 'signed' ->> 'd' ~ '^\d{2}\.\d{2}\.\d{4}$' and a -> 'contract' -> 'signed' ->> 't' ~ '^\d{2}:\d{2}$'
        and a ? 'talk' and a -> 'agreement' ->> 'you' = 'true' $q$, 1);
select pg_temp.assert_rows('link sign: ...and never the ID number, the address or the device',
  $q$ select 1 from sign_answer where position('123456782' in a::text) = 0 and position('203.0.113' in a::text) = 0
      and position('rls-agent' in a::text) = 0
      and position('123456782' in pg_temp.slv('cccccccc-0000-0000-0000-0000000006c1')::text) = 0 $q$, 1);
select pg_temp.assert_rows('signed: one record — the name trimmed, nine digits, the strokes, the address, one line of device, the hash, the version',
  $q$ select 1 from quotes.contract_signatures s join quotes.contracts c on c.id = s.contract_id
      where s.quote_id = 'cccccccc-0000-0000-0000-0000000006c1' and s.method = 'link' and s.version = 1
        and s.signer_name = 'דנה לוי' and s.id_number = '123456782' and s.strokes = pg_temp.ink()
        and s.ip = '203.0.113.7'::inet and s.user_agent = 'rls-agentx' and s.by_user is null and s.document_path is null
        and s.owner_signature = 'data:image/png;base64,iVBORw0KGgo='
        and s.content_hash = quotes.contract_hash(quotes.contract_terms(c)) and s.content_hash = pg_temp.sh() $q$, 1);
select pg_temp.assert_rows('signed: the contract with it — status, the name, the time; no address or device on the contract (quotes.view reads it)',
  $q$ select 1 from quotes.contracts c join quotes.contract_signatures s on s.contract_id = c.id
      where c.quote_id = 'cccccccc-0000-0000-0000-0000000006c1' and c.status = 'signed' and c.signed_name = 'דנה לוי'
        and c.signed_at = s.signed_at and c.signer_ip is null and c.signer_user_agent is null
        and c.signed_date = (s.signed_at at time zone 'Asia/Jerusalem')::date $q$, 1);
select pg_temp.assert_rows('signed: the event is confirmed (30''s trigger), the quote approved',
  $q$ select 1 from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000006c1' and status = 'approved' and event_confirmed $q$, 1);
select pg_temp.assert_rows('link sign: again — another name — answers the signing that stands, and stores nothing',
  $q$ select 1 where pg_temp.ls(1, pg_temp.sh(), 'someone else', '000000018', pg_temp.ink()) -> 'contract' -> 'signed' ->> 'name' = 'דנה לוי'
      and pg_temp.nsig() = 1 $q$, 1);
select pg_temp.assert_rows('signed: the link writes nothing more (a message is closed)',
  $q$ select 1 where quotes.link_comment(pg_temp.stk('cccccccc-0000-0000-0000-0000000006c1'), gen_random_uuid()::text, 1,
                                         'general', 'after', 'דנה') = '{"error":"closed"}' $q$, 1);
do $$
begin
  update quotes.contract_signatures set signer_name = 'x' where quote_id = 'cccccccc-0000-0000-0000-0000000006c1';
  raise exception 'FAIL: a signing record was changed';
exception when raise_exception then
  if sqlerrm not like 'רישום חתימה%' then raise; end if;
  raise notice 'ok: a signing record is never changed';
end $$;
do $$
begin
  delete from quotes.contract_signatures where quote_id = 'cccccccc-0000-0000-0000-0000000006c1';
  raise exception 'FAIL: a signing record was deleted';
exception when raise_exception then
  if sqlerrm not like 'רישום חתימה%' then raise; end if;
  raise notice 'ok: ...nor deleted';
end $$;

-- a signed quote's money stays as it was signed
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('signed: a new version is refused',
  $q$ select quotes.publish_version('cccccccc-0000-0000-0000-0000000006c1', 1, '') $q$, 'ההסכם נחתם');
select pg_temp.assert_raises('signed: the lines do not change',
  $q$ update quotes.quotes set content = jsonb_set(content, '{items,0,price}', '200') where id = 'cccccccc-0000-0000-0000-0000000006c1' $q$, 'הצעה שנחתמה או שולמה');
reset role;
select pg_temp.assert_ok('signed: a total written by hand is worked out again from the lines',
  $q$ update quotes.quotes set deposit_pct = 50, final_price = 1 where id = 'cccccccc-0000-0000-0000-0000000006c1' $q$);
select pg_temp.assert_rows('signed: ...so it stays as signed',
  $q$ select 1 from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000006c1' and deposit_pct <> 50 and final_price <> 1 $q$, 1);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_ok('signed: a note still does',
  $q$ update quotes.quotes set notes = 'rls after signing' where id = 'cccccccc-0000-0000-0000-0000000006c1' $q$);
select pg_temp.assert_ok('signed: ...and the same content written again changes nothing, so it passes',
  $q$ update quotes.quotes set content = content where id = 'cccccccc-0000-0000-0000-0000000006c1' $q$);
select pg_temp.assert_ok('paid: an unsigned quote marked paid by hand (an old quote''s step)',
  $q$ update quotes.quotes set status = 'paid' where id = 'cccccccc-0000-0000-0000-0000000006c3' $q$);
select pg_temp.assert_raises('paid: ...keeps its lines',
  $q$ update quotes.quotes set content = jsonb_set(content, '{items,0,price}', '60') where id = 'cccccccc-0000-0000-0000-0000000006c3' $q$, 'הצעה שנחתמה או שולמה');
reset role;   -- the money rules (68), for every writer; a client meets the lockdown's (73) first
select pg_temp.assert_raises('signed: the lines are frozen for the table''s owner too (68)',
  $q$ update quotes.quotes set content = jsonb_set(content, '{items,0,price}', '61') where id = 'cccccccc-0000-0000-0000-0000000006c1' $q$, 'הצעה שנחתמה או שולמה');
select pg_temp.assert_raises('paid: ...and those of a paid one',
  $q$ update quotes.quotes set content = jsonb_set(content, '{items,0,price}', '61') where id = 'cccccccc-0000-0000-0000-0000000006c3' $q$, 'הצעה שנחתמה או שולמה');
select pg_temp.assert_raises('money: a deposit past 100% is refused, in words',
  $q$ update quotes.quotes set content = jsonb_set(content, '{depositPct}', '150') where id = 'cccccccc-0000-0000-0000-0000000006c2' $q$, 'המקדמה היא בין 0');
select pg_temp.assert_raises('money: ...and so is a total below zero (a credit line may not outweigh the rest)',
  $q$ update quotes.quotes set content = jsonb_set(content, '{items,0,price}', '-50') where id = 'cccccccc-0000-0000-0000-0000000006c2' $q$, 'מתחת לאפס');
select pg_temp.assert_ok('money: a credit line within the total is fine',
  $q$ update quotes.quotes set content = jsonb_set(content, '{items}', content -> 'items' || '[{"id":"p2","vertical":"venue","name":"credit","desc":"","qty":1,"price":-10}]')
      where id = 'cccccccc-0000-0000-0000-0000000006c2' $q$);
-- the paper quote back as it was agreed (the paper signing below needs it so)
update quotes.quotes set content = jsonb_set(content, '{items}',
    (select jsonb_agg(e order by o) from jsonb_array_elements(content -> 'items') with ordinality x(e, o) where e ->> 'id' <> 'p2'))
  where id = 'cccccccc-0000-0000-0000-0000000006c2';
select pg_temp.assert_rows('money: ...and taken out again, the paper quote is as agreed',
  $q$ select 1 where not quotes.unpublished_changes('cccccccc-0000-0000-0000-0000000006c2') $q$, 1);
-- the checks stand behind the trigger: a writer past it is still refused
alter table quotes.quotes disable trigger quotes_quotes_totals_rules;
select pg_temp.assert_check_denied('money: past the trigger, the deposit check still holds',
  $q$ update quotes.quotes set content = jsonb_set(content, '{depositPct}', '150') where id = 'cccccccc-0000-0000-0000-0000000006c2' $q$);
select pg_temp.assert_check_denied('money: ...and so does the total''s',
  $q$ update quotes.quotes set content = jsonb_set(content, '{items,0,price}', '-500') where id = 'cccccccc-0000-0000-0000-0000000006c2' $q$);
alter table quotes.quotes enable trigger quotes_quotes_totals_rules;

-- who reads a signing record: quotes.contracts and quotes.view together
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000001');
select pg_temp.assert_rows('owner: reads the signing record', $q$ select 1 from quotes.contract_signatures where quote_id = 'cccccccc-0000-0000-0000-0000000006c1' $q$, 1);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000003');
select pg_temp.assert_rows('staff: reads none', $q$ select 1 from quotes.contract_signatures $q$, 0);
reset role;
insert into auth.users (instance_id, id, aud, role, email, encrypted_password, banned_until, created_at, updated_at)
values ('00000000-0000-0000-0000-000000000000', 'aaaaaaaa-0000-0000-0000-000000000008',
        'authenticated', 'authenticated', 'rls-test-signview@levyam.test',
        extensions.crypt(gen_random_uuid()::text, extensions.gen_salt('bf')), 'infinity', now(), now());
insert into core.roles (key, label_he, label_ar) values ('rls-sign', 'בדיקה', 'اختبار');
insert into core.user_roles (user_id, role_id) select 'aaaaaaaa-0000-0000-0000-000000000008', id from core.roles where key = 'rls-sign';
insert into core.role_permissions (role_id, permission_id)
select r.id, p.id from core.roles r join core.permissions p on p.key in ('quotes.view', 'quotes.manage') where r.key = 'rls-sign';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000008');
select pg_temp.assert_rows('view + manage, no contracts: reads no signing record (it holds an ID number)',
  $q$ select 1 from quotes.contract_signatures $q$, 0);
select pg_temp.assert_rows('view + manage, no contracts: ...nor a signed file',
  $q$ select 1 from storage.objects where bucket_id = 'quotes-docs' $q$, 0);
select pg_temp.assert_denied('view + manage, no contracts: uploads no signed file',
  $q$ insert into storage.objects (bucket_id, name) values ('quotes-docs', 'cccccccc-0000-0000-0000-0000000006c2/signed-1766400000000.pdf') $q$);
select pg_temp.assert_raises('view + manage, no contracts: records no paper signature',
  $q$ select quotes.mark_signed_paper(c.id, c.updated_at, 'x', 'x') from quotes.contracts c where c.quote_id = 'cccccccc-0000-0000-0000-0000000006c2' $q$, '(quotes.contracts)');
reset role;
delete from core.role_permissions where role_id = (select id from core.roles where key = 'rls-sign');
insert into core.role_permissions (role_id, permission_id)
select r.id, p.id from core.roles r join core.permissions p on p.key = 'quotes.contracts' where r.key = 'rls-sign';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000008');
select pg_temp.assert_rows('contracts, no view: reads no signing record either', $q$ select 1 from quotes.contract_signatures $q$, 0);
select pg_temp.assert_rows('contracts, no view: ...nor a signed file', $q$ select 1 from storage.objects where bucket_id = 'quotes-docs' $q$, 0);
reset role;

-- the owner's fallback: the signed file, then the record
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_denied('paper: a file outside the quote''s signed-file name is refused',
  $q$ insert into storage.objects (bucket_id, name) values ('quotes-docs', 'cccccccc-0000-0000-0000-0000000006c2/contract.pdf') $q$);
select pg_temp.assert_denied('paper: ...as is one for a quote whose contract is signed already',
  $q$ insert into storage.objects (bucket_id, name) values ('quotes-docs', 'cccccccc-0000-0000-0000-0000000006c1/signed-1766400000000.pdf') $q$);
select pg_temp.assert_denied('paper: ...or a quote with no contract',
  $q$ insert into storage.objects (bucket_id, name) values ('quotes-docs', 'cccccccc-0000-0000-0000-0000000006c3/signed-1766400000000.pdf') $q$);
select pg_temp.assert_denied('paper: ...or a folder that only begins like one',
  $q$ insert into storage.objects (bucket_id, name) values ('quotes-docs', 'cccccccc-0000-0000-0000-0000000006c2x/signed-1766400000000.pdf') $q$);
select pg_temp.assert_ok('paper: the signed file is uploaded under the quote',
  $q$ insert into storage.objects (bucket_id, name) values ('quotes-docs', 'cccccccc-0000-0000-0000-0000000006c2/signed-1766400000000.pdf') $q$);
select pg_temp.assert_noop('paper: ...and never overwritten (no update policy)',
  $q$ update storage.objects set name = 'cccccccc-0000-0000-0000-0000000006c2/signed-1766400000001.pdf' where bucket_id = 'quotes-docs' $q$);
-- as the Storage API deletes: with its switch on, so only the policies stand in the way
select set_config('storage.allow_delete_query', 'true', true);
select pg_temp.assert_noop('paper: ...nor deleted (no delete policy)',
  $q$ delete from storage.objects where bucket_id = 'quotes-docs' $q$);
select set_config('storage.allow_delete_query', 'false', true);
select pg_temp.assert_raises('paper: a contract changed since the screen read it is refused',
  $q$ select quotes.mark_signed_paper(c.id, c.updated_at - interval '1 second', 'cccccccc-0000-0000-0000-0000000006c2/signed-1766400000000.pdf', 'רון')
      from quotes.contracts c where c.quote_id = 'cccccccc-0000-0000-0000-0000000006c2' $q$, 'ההסכם השתנה');
select pg_temp.assert_raises('paper: a file not uploaded is refused',
  $q$ select quotes.mark_signed_paper(c.id, c.updated_at, 'cccccccc-0000-0000-0000-0000000006c2/signed-1766400000009.pdf', 'רון')
      from quotes.contracts c where c.quote_id = 'cccccccc-0000-0000-0000-0000000006c2' $q$, 'הקובץ החתום לא נמצא');
select pg_temp.assert_raises('paper: ...and so is another quote''s file',
  $q$ select quotes.mark_signed_paper(c.id, c.updated_at, 'rls-test/dummy.txt', 'רון')
      from quotes.contracts c where c.quote_id = 'cccccccc-0000-0000-0000-0000000006c2' $q$, 'הקובץ החתום לא נמצא');
select pg_temp.assert_raises('paper: the signer''s name is one line',
  $q$ select quotes.mark_signed_paper(c.id, c.updated_at, 'cccccccc-0000-0000-0000-0000000006c2/signed-1766400000000.pdf', '')
      from quotes.contracts c where c.quote_id = 'cccccccc-0000-0000-0000-0000000006c2' $q$, 'שם החותם');
reset role;
create temp table paper_was as select content from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000006c2';
update quotes.quotes set content = jsonb_set(content, '{items,0,price}', '777') where id = 'cccccccc-0000-0000-0000-0000000006c2';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('paper: a quote changed since it was agreed, not published, is refused',
  $q$ select quotes.mark_signed_paper(c.id, c.updated_at, 'cccccccc-0000-0000-0000-0000000006c2/signed-1766400000000.pdf', 'רון')
      from quotes.contracts c where c.quote_id = 'cccccccc-0000-0000-0000-0000000006c2' $q$, 'שינויים שלא פורסמו');
reset role;
update quotes.quotes q set content = w.content from paper_was w where q.id = 'cccccccc-0000-0000-0000-0000000006c2';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
-- without the customer's signature: the owner alone, and never as if the customer had signed
select pg_temp.assert_raises('no customer signature: a manager, with contracts and settings, may not',
  $q$ select quotes.sign_without_customer(c.id, c.updated_at) from quotes.contracts c where c.quote_id = 'cccccccc-0000-0000-0000-0000000006c2' $q$, '(quotes.sign_alone)');
reset role;
savepoint alone;
update quotes.owner_secrets set owner_signature = '' where id;
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000001');
select pg_temp.assert_raises('no customer signature: refused while Lev Yam has none saved',
  $q$ select quotes.sign_without_customer(c.id, c.updated_at) from quotes.contracts c where c.quote_id = 'cccccccc-0000-0000-0000-0000000006c2' $q$, 'אין חתימה שמורה');
reset role;
update quotes.owner_secrets set owner_signature = 'data:image/png;base64,AAAA' where id;
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000001');
select pg_temp.assert_raises('no customer signature: a contract changed since the screen read it is refused',
  $q$ select quotes.sign_without_customer(c.id, c.updated_at - interval '1 second') from quotes.contracts c where c.quote_id = 'cccccccc-0000-0000-0000-0000000006c2' $q$, 'ההסכם השתנה');
select pg_temp.assert_ok('no customer signature: the owner closes the contract',
  $q$ select quotes.sign_without_customer(c.id, c.updated_at) from quotes.contracts c where c.quote_id = 'cccccccc-0000-0000-0000-0000000006c2' $q$);
select pg_temp.assert_raises('no customer signature: a second time is refused',
  $q$ select quotes.sign_without_customer(c.id, c.updated_at) from quotes.contracts c where c.quote_id = 'cccccccc-0000-0000-0000-0000000006c2' $q$, 'כבר נחתם');
reset role;
select pg_temp.assert_rows('no customer signature: the record is the owner''s, with Lev Yam''s signature, and its name says the customer did not sign',
  $q$ select 1 from quotes.contract_signatures s join quotes.contracts c on c.id = s.contract_id
      where s.quote_id = 'cccccccc-0000-0000-0000-0000000006c2' and s.method = 'owner' and s.by_user = 'aaaaaaaa-0000-0000-0000-000000000001'
        and s.owner_signature = 'data:image/png;base64,AAAA' and s.strokes is null and s.id_number is null and s.ip is null
        and s.version = 1 and s.signer_name like '%ללא חתימת הלקוח%' and c.status = 'signed' and c.signed_name = s.signer_name and c.signed_method = 'owner'
        and s.content_hash = quotes.contract_hash(quotes.contract_terms(c)) $q$, 1);
select pg_temp.assert_rows('no customer signature: the link says so, with Lev Yam''s signature and none of the customer''s',
  $q$ select 1 where pg_temp.slv('cccccccc-0000-0000-0000-0000000006c2') -> 'contract' -> 'signed'
      @> '{"method":"owner","strokes":null,"us":"data:image/png;base64,AAAA"}' $q$, 1);
rollback to savepoint alone;
savepoint alone;
update quotes.owner_secrets set owner_signature = 'data:image/png;base64,AAAA' where id;
alter table quotes.approvals disable trigger user;
delete from quotes.approvals where quote_id = 'cccccccc-0000-0000-0000-0000000006c2' and side = 'customer';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000001');
select pg_temp.assert_raises('no customer signature: refused when the customer never approved',
  $q$ select quotes.sign_without_customer(c.id, c.updated_at) from quotes.contracts c where c.quote_id = 'cccccccc-0000-0000-0000-0000000006c2' $q$, 'שני הצדדים אישרו');
reset role;
rollback to savepoint alone;
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_ok('paper: Lev Yam records the paper signature',
  $q$ select quotes.mark_signed_paper(c.id, c.updated_at, 'cccccccc-0000-0000-0000-0000000006c2/signed-1766400000000.pdf', ' רון כהן ')
      from quotes.contracts c where c.quote_id = 'cccccccc-0000-0000-0000-0000000006c2' $q$);
select pg_temp.assert_raises('paper: a second time is refused',
  $q$ select quotes.mark_signed_paper(c.id, c.updated_at, 'cccccccc-0000-0000-0000-0000000006c2/signed-1766400000000.pdf', 'רון')
      from quotes.contracts c where c.quote_id = 'cccccccc-0000-0000-0000-0000000006c2' $q$, 'כבר נחתם');
reset role;
select pg_temp.assert_rows('paper: the record is Lev Yam''s, with the file and no ID number, strokes or Lev Yam signature',
  $q$ select 1 from quotes.contract_signatures s join quotes.contracts c on c.id = s.contract_id
      where s.quote_id = 'cccccccc-0000-0000-0000-0000000006c2' and s.method = 'paper' and s.signer_name = 'רון כהן'
        and s.by_user = 'aaaaaaaa-0000-0000-0000-000000000002' and s.id_number is null and s.strokes is null
        and s.owner_signature is null and s.ip is null
        and s.document_path = 'cccccccc-0000-0000-0000-0000000006c2/signed-1766400000000.pdf'
        and c.status = 'signed' and c.document_path = s.document_path and c.signed_name = 'רון כהן'
        and s.content_hash = quotes.contract_hash(quotes.contract_terms(c)) $q$, 1);
select pg_temp.assert_rows('paper: the link shows it signed on paper, with no drawn signature and no Lev Yam signature',
  $q$ select 1 where pg_temp.slv('cccccccc-0000-0000-0000-0000000006c2') -> 'contract' -> 'signed'
      @> '{"name":"רון כהן","method":"paper","strokes":null,"us":null}' $q$, 1);
select pg_temp.assert_denied('paper: a file for a quote signed now is refused',
  $q$ select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
      insert into storage.objects (bucket_id, name) values ('quotes-docs', 'cccccccc-0000-0000-0000-0000000006c2/signed-1766400000002.pdf') $q$);
reset role;

-- the Edge Function's role
set local role service_role;
select pg_temp.assert_ok('the Edge Function''s role signs as the customer',
  $q$ select quotes.link_sign('AAAAAAAAAAAAAAAAAAAAAA', 'x9', 1, '', 'x', 'x', '[]', null, null) $q$);
select pg_temp.assert_denied('...and reads no signing record', $q$ select 1 from quotes.contract_signatures $q$);
select pg_temp.assert_denied('...nor records a paper one',
  $q$ select quotes.mark_signed_paper(gen_random_uuid(), now(), 'x', 'x') $q$);
reset role;

-- =====================================================================
--  MONEY — the two payments, the expenses, the profit (71_quotes_money.sql)
--  On the two quotes signed above: 6c1 (118 = 100 + VAT, deposit 35.40), 6c2.
-- =====================================================================
do $$
declare
  helpers text[] := array['quotes.is_vertical(jsonb)', 'quotes.is_old_form(jsonb,text)', 'quotes.event_of(uuid)', 'quotes.is_signed(uuid)', 'quotes.received(uuid,text)',
                          'quotes.planned_deposit(quotes.quotes)', 'quotes.deposit_due(uuid)', 'quotes.take_money(uuid,uuid)', 'quotes.book_amount(uuid)', 'quotes.require_money(boolean)',
                          'quotes.check_money(numeric,date,text)', 'quotes.lay_out_plan(uuid)', 'quotes.expected_paid_guard()',
                          'quotes.paid_status()', 'quotes.paid_when_free()', 'quotes.layout_stays()', 'quotes.money_keeps_quote()', 'quotes.voided_correction_guard()', 'quotes.reverse_entry(uuid,text,text)', 'quotes.payment_ref(uuid)',
                          'quotes.expense_turn(uuid,text)', 'quotes.attached_entry_guard()', 'quotes.profit(quotes.quotes)',
                          'quotes.money(uuid)', 'quotes.link_payment(uuid)', 'quotes.link_more(uuid,integer,boolean)', 'quotes.closed_guard()',
                          'quotes.by_payments(quotes.quotes)', 'quotes.takes_payments(quotes.quotes)', 'quotes.settle(uuid,date)', 'quotes.updated_on(uuid)', 'quotes.record_refund(quotes.quotes,numeric,numeric,date,text,text)'];
  doors   text[] := array['quotes.quote_money(uuid)', 'quotes.record_payment(uuid,text,numeric,date,text,text)',
                          'quotes.void_payment(uuid)', 'quotes.add_expense(uuid,uuid,text,text,numeric,date,text,text)',
                          'quotes.attachable_expenses(uuid)', 'quotes.attach_expense(uuid,text,uuid)', 'quotes.void_expense(uuid)',
                          'quotes.correct_payment(uuid,numeric,date,text,text)', 'quotes.set_closed(uuid,boolean)'];
  bad     text;
begin
  select string_agg(r || ' ' || f, ', ') into bad from unnest(helpers) f, unnest(array['anon', 'authenticated', 'service_role']) r
  where has_function_privilege(r, f, 'execute');
  if bad is not null then raise exception 'FAIL: a money helper is executable by a client role: %', bad; end if;
  select string_agg(f, ', ') into bad from unnest(doors) f
  where has_function_privilege('anon', f, 'execute') or has_function_privilege('service_role', f, 'execute')
     or not has_function_privilege('authenticated', f, 'execute');
  if bad is not null then raise exception 'FAIL: a money door is open to anon or the link, or closed to a signed-in user: %', bad; end if;
  select string_agg(p.oid::regprocedure::text, ', ') into bad
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'quotes'
    and p.proname in (select split_part(split_part(f, '(', 1), '.', 2) from unnest(doors || helpers) f)
    and p.oid::regprocedure::text <> all (doors || helpers);
  if bad is not null then raise exception 'FAIL: a money function has an overload the matrix does not check: %', bad; end if;
  select string_agg(r || ':' || t || ':' || priv, ', ') into bad
  from unnest(array['anon', 'authenticated', 'service_role']) r, unnest(array['quotes.payments', 'quotes.expenses']) t,
       unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE']) priv
  where has_table_privilege(r, t, priv);
  if bad is not null then raise exception 'FAIL: the money tables are open to a client role: %', bad; end if;
  if (select count(*) from pg_class where oid in ('quotes.payments'::regclass, 'quotes.expenses'::regclass) and relrowsecurity) <> 2 then
    raise exception 'FAIL: RLS is off on a money table';
  end if;
  raise notice 'ok: the money tables are closed; their helpers are nobody''s; the doors are a signed-in user''s';
end $$;

create function pg_temp.exp(qid uuid, k text) returns finance.expected language sql as $$
  select * from finance.expected where source_module = 'quotes' and source_ref = qid || ':' || k
$$;
-- what the books hold for a quote's payments, or for its expenses
create function pg_temp.booked(qid uuid, knd text) returns numeric language sql as $$
  select coalesce(sum(amount), 0) from finance.entries
  where kind = knd and event_id = (select id from events.events where source_module = 'quotes' and source_id = qid)
$$;
create function pg_temp.pay(qid uuid, k text) returns uuid language sql as $$
  select id from quotes.payments where quote_id = qid and kind = k and voided_at is null
$$;

-- each permission is needed: the reader's two, the writer's four
create function pg_temp.hold(keys text[]) returns void language sql as $$
  delete from core.role_permissions where role_id = (select id from core.roles where key = 'rls-sign');
  insert into core.role_permissions (role_id, permission_id)
  select r.id, p.id from core.roles r join core.permissions p on p.key = any (keys) where r.key = 'rls-sign';
$$;
select pg_temp.hold(array['quotes.view', 'quotes.manage', 'finance.manage']);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000008');
select pg_temp.assert_raises('money: no finance.view, no reading',
  $q$ select quotes.quote_money('cccccccc-0000-0000-0000-0000000006c1') $q$, '(finance.view)');
reset role;
select pg_temp.hold(array['finance.view', 'quotes.manage', 'finance.manage']);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000008');
select pg_temp.assert_raises('money: no quotes.view, no reading',
  $q$ select quotes.quote_money('cccccccc-0000-0000-0000-0000000006c1') $q$, '(quotes.view)');
reset role;
select pg_temp.hold(array['quotes.view', 'finance.view', 'finance.manage']);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000008');
select pg_temp.assert_ok('money: the two view permissions read it', $q$ select quotes.quote_money('cccccccc-0000-0000-0000-0000000006c1') $q$);
select pg_temp.assert_raises('payment: no quotes.manage, no recording',
  $q$ select quotes.record_payment('cccccccc-0000-0000-0000-0000000006c1', 'deposit', 35.4, current_date, 'bank') $q$, '(quotes.manage)');
reset role;
select pg_temp.hold(array['quotes.view', 'finance.view', 'quotes.manage']);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000008');
select pg_temp.assert_raises('payment: no finance.manage, no recording',
  $q$ select quotes.record_payment('cccccccc-0000-0000-0000-0000000006c1', 'deposit', 35.4, current_date, 'bank') $q$, '(finance.manage)');
select pg_temp.assert_raises('payment: ...no taking back',
  $q$ select quotes.void_payment(gen_random_uuid()) $q$, '(finance.manage)');
select pg_temp.assert_raises('money: ...nor put right',
  $q$ select quotes.correct_payment(gen_random_uuid(), 1, current_date, 'cash') $q$, '(finance.manage)');
select pg_temp.assert_raises('expense: ...no adding',
  $q$ select quotes.add_expense('cccccccc-0000-0000-0000-0000000006c1', gen_random_uuid(), 'food', 'x', 5, current_date, 'cash') $q$, '(finance.manage)');
select pg_temp.assert_raises('expense: ...no attaching',
  $q$ select quotes.attach_expense('cccccccc-0000-0000-0000-0000000006c1', 'food', gen_random_uuid()) $q$, '(finance.manage)');
select pg_temp.assert_raises('expense: ...no list of finance''s expenses',
  $q$ select quotes.attachable_expenses('cccccccc-0000-0000-0000-0000000006c1') $q$, '(finance.manage)');
select pg_temp.assert_raises('expense: ...no taking back', $q$ select quotes.void_expense(gen_random_uuid()) $q$, '(finance.manage)');
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000003');
select pg_temp.assert_denied('staff: the payments cannot be read directly', $q$ select 1 from quotes.payments $q$);
reset role;

-- before anything is paid
select pg_temp.assert_rows('link: a signed quote says what the deposit is, by when, and that nothing came',
  $q$ select 1 where pg_temp.slv('cccccccc-0000-0000-0000-0000000006c1') -> 'payment'
      = jsonb_build_object('deposit', 35.40, 'depositDue', current_date + 7, 'got', 0, 'left', 118, 'total', 118, 'update', null, 'extra', false) $q$, 1);

select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
-- 'paid' is not a choice
select pg_temp.assert_raises('paid: a signed quote is not marked paid by hand',
  $q$ update quotes.quotes set status = 'paid' where id = 'cccccccc-0000-0000-0000-0000000006c1' $q$, 'כשכל הסכום נרשם');
reset role;   -- columns a client no longer writes (73): the rule holds without that
select pg_temp.assert_raises('paid: ...nor with a total of the writer''s own',
  $q$ update quotes.quotes set status = 'paid', final_price = 0 where id = 'cccccccc-0000-0000-0000-0000000006c1' $q$, 'כשכל הסכום נרשם');
select pg_temp.assert_raises('paid: ...nor by cancelling the plan in the same write',
  $q$ update quotes.quotes set status = 'paid', final_price = 0, event_confirmed = false where id = 'cccccccc-0000-0000-0000-0000000006c1' $q$, 'כשכל הסכום נרשם');
insert into quotes.quotes (quote_number, customer_name, content)
  values ('RLS-TEST-UN', 'x', '{"layout":"verticals","items":[{"id":"a","vertical":"venue","name":"x","desc":"","qty":1,"price":5}]}');
select pg_temp.assert_raises('paid: ...nor does an unsigned one drop its layout to borrow the manual step',
  $q$ update quotes.quotes set content = content - 'layout' where quote_number = 'RLS-TEST-UN' $q$, 'מבנה ההצעה');
select pg_temp.assert_raises('paid: ...nor is a shared quote born paid',
  $q$ insert into quotes.quotes (quote_number, customer_name, status, content)
      values ('RLS-TEST-BP', 'x', 'paid', '{"layout":"verticals","items":[]}') $q$, 'כשכל הסכום נרשם');
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
-- what is refused
select pg_temp.assert_raises('payment: the balance waits for the deposit',
  $q$ select quotes.record_payment('cccccccc-0000-0000-0000-0000000006c1', 'balance', 118, current_date, 'bank') $q$, 'אחרי המקדמה');
select pg_temp.assert_raises('payment: more than is owed is refused',
  $q$ select quotes.record_payment('cccccccc-0000-0000-0000-0000000006c1', 'deposit', 118.01, current_date, 'bank') $q$, 'גבוה ממה שנותר');
select pg_temp.assert_raises('payment: zero is refused',
  $q$ select quotes.record_payment('cccccccc-0000-0000-0000-0000000006c1', 'deposit', 0, current_date, 'bank') $q$, 'גדול מאפס');
select pg_temp.assert_raises('payment: ...as is NaN',
  $q$ select quotes.record_payment('cccccccc-0000-0000-0000-0000000006c1', 'deposit', 'NaN', current_date, 'bank') $q$, 'גדול מאפס');
select pg_temp.assert_raises('payment: ...and a part of an agora, never rounded',
  $q$ select quotes.record_payment('cccccccc-0000-0000-0000-0000000006c1', 'deposit', 10.005, current_date, 'bank') $q$, 'גדול מאפס');
select pg_temp.assert_raises('payment: a day to come is refused',
  $q$ select quotes.record_payment('cccccccc-0000-0000-0000-0000000006c1', 'deposit', 10, current_date + 2, 'bank') $q$, 'התאריך הוא היום');
select pg_temp.assert_raises('payment: a method finance does not know is refused',
  $q$ select quotes.record_payment('cccccccc-0000-0000-0000-0000000006c1', 'deposit', 10, current_date, 'cheque') $q$, 'אמצעי תשלום');
select pg_temp.assert_raises('payment: a quote not signed takes none',
  $q$ select quotes.record_payment('cccccccc-0000-0000-0000-0000000006c3', 'deposit', 10, current_date, 'bank') $q$, 'שההסכם שלה נחתם');
select pg_temp.assert_raises('payment: finance''s own screen cannot record it behind the quote',
  $q$ select finance.record_payment((select id from finance.expected where source_ref = 'cccccccc-0000-0000-0000-0000000006c1:deposit')) $q$, 'נרשם במסך ההצעה');
reset role;
select pg_temp.assert_num('payment: none of those reached the books', pg_temp.booked('cccccccc-0000-0000-0000-0000000006c1', 'income'), 0);

-- a deposit smaller than planned: the rest moves to the balance
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_ok('payment: the deposit, less than planned',
  $q$ select quotes.record_payment('cccccccc-0000-0000-0000-0000000006c1', 'deposit', 30, current_date - 1, 'bank', ' 4411 ') $q$);
select pg_temp.assert_raises('payment: a second deposit is refused',
  $q$ select quotes.record_payment('cccccccc-0000-0000-0000-0000000006c1', 'deposit', 5, current_date, 'bank') $q$, 'כבר נרשם');
select pg_temp.assert_raises('payment: a part of the balance is refused',
  $q$ select quotes.record_payment('cccccccc-0000-0000-0000-0000000006c1', 'balance', 87.99, current_date, 'bank') $q$, 'במלואה');
reset role;
select pg_temp.assert_rows('payment: one entry in the books — the amount, the day, how, the event — and the plan closed by it',
  $q$ select 1 from quotes.payments p join finance.entries e on e.id = p.entry_id
      join events.events v on v.source_module = 'quotes' and v.source_id = p.quote_id
      where p.quote_id = 'cccccccc-0000-0000-0000-0000000006c1' and p.reference = '4411' and p.created_by = 'aaaaaaaa-0000-0000-0000-000000000002'
        and e.kind = 'income' and e.category = 'events' and e.amount = 30 and e.entry_date = current_date - 1
        and e.payment_method = 'bank' and e.source_module = 'quotes' and e.event_id = v.id
        and (pg_temp.exp(p.quote_id, 'deposit')).status = 'fulfilled' and (pg_temp.exp(p.quote_id, 'deposit')).fulfilled_by = e.id
        and (pg_temp.exp(p.quote_id, 'deposit')).amount = 30 and (pg_temp.exp(p.quote_id, 'balance')).amount = 88
        and (pg_temp.exp(p.quote_id, 'balance')).status = 'open' $q$, 1);
select pg_temp.assert_rows('payment: ...and the quote is still approved; the link says what came and what is left',
  $q$ select 1 from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000006c1' and status = 'approved' and paid_date is null
      and pg_temp.slv(id) -> 'payment' @> '{"deposit":30,"got":30,"left":88}' $q$, 1);

-- the balance completes it
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_ok('payment: the balance, in full',
  $q$ select quotes.record_payment('cccccccc-0000-0000-0000-0000000006c1', 'balance', 88, current_date, 'cash') $q$);
select pg_temp.assert_rows('paid: the quote is paid, with the day of the last payment',
  $q$ select 1 from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000006c1' and status = 'paid' and paid_date = current_date $q$, 1);
select pg_temp.assert_raises('paid: ...and no other status is chosen for it',
  $q$ update quotes.quotes set status = 'approved' where id = 'cccccccc-0000-0000-0000-0000000006c1' $q$, 'בטלו את רישום התשלום');
reset role;
select pg_temp.assert_raises('paid: ...nor with a total of the writer''s own',
  $q$ update quotes.quotes set status = 'declined', final_price = 99999999 where id = 'cccccccc-0000-0000-0000-0000000006c1' $q$, 'בטלו את רישום התשלום');
select pg_temp.assert_raises('paid: ...nor with none',
  $q$ update quotes.quotes set status = 'declined', final_price = null where id = 'cccccccc-0000-0000-0000-0000000006c1' $q$, 'בטלו את רישום התשלום');
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('paid: ...so the lines stay as they were signed',
  $q$ update quotes.quotes set content = jsonb_set(content, '{items,0,price}', '200') where id = 'cccccccc-0000-0000-0000-0000000006c1' $q$, 'הצעה שנחתמה או שולמה');
select pg_temp.assert_raises('payment: the deposit is not taken back before the balance',
  $q$ select quotes.void_payment((quotes.quote_money('cccccccc-0000-0000-0000-0000000006c1') -> 'payments' -> 0 ->> 'id')::uuid) $q$, 'קודם את מה שנרשם אחריו');
reset role;
select pg_temp.assert_num('paid: the books hold the total, once', pg_temp.booked('cccccccc-0000-0000-0000-0000000006c1', 'income'), 118);
select pg_temp.assert_rows('paid: nothing is expected any more; the link says it is all here, and never how',
  $q$ select 1 where not exists (select 1 from finance.expected where source_ref like 'cccccccc-0000-0000-0000-0000000006c1:%' and status = 'open')
      and pg_temp.slv('cccccccc-0000-0000-0000-0000000006c1') -> 'payment' @> '{"got":118,"left":0}'
      and pg_temp.slv('cccccccc-0000-0000-0000-0000000006c1')::text not like '%4411%' $q$, 1);

-- taken back, the last first
create temp table pays as select kind, id from quotes.payments where quote_id = 'cccccccc-0000-0000-0000-0000000006c1';
grant select on pays to authenticated;
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
-- put right in one step: the books keep what was, its reversal, and what is
savepoint fix;
select pg_temp.assert_raises('correct: not the deposit while the balance stands on it',
  $q$ select quotes.correct_payment((select id from pays where kind = 'deposit'), 40, current_date, 'bank') $q$, 'קודם את מה שנרשם אחריו');
select pg_temp.assert_raises('correct: a balance is still what is left, and no other sum',
  $q$ select quotes.correct_payment((select id from pays where kind = 'balance'), 80, current_date, 'cash') $q$, 'רק כשהתקבלה במלואה');
select pg_temp.assert_ok('correct: how the balance came',
  $q$ select quotes.correct_payment((select id from pays where kind = 'balance'), 88, current_date, 'bank', 'fixed') $q$);
select pg_temp.assert_raises('correct: ...once, by its old record',
  $q$ select quotes.correct_payment((select id from pays where kind = 'balance'), 88, current_date, 'cash') $q$, 'כבר בוטל');
reset role;
select pg_temp.assert_rows('correct: ...the quote is still paid, the books hold the total once',
  $q$ select 1 from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000006c1' and status = 'paid' and pg_temp.booked(id, 'income') = 118
      and exists (select 1 from quotes.payments where quote_id = 'cccccccc-0000-0000-0000-0000000006c1' and voided_at is null and kind = 'balance' and method = 'bank' and reference = 'fixed') $q$, 1);
rollback to savepoint fix;
select pg_temp.assert_ok('void: the balance', $q$ select quotes.void_payment((select id from pays where kind = 'balance')) $q$);
select pg_temp.assert_raises('void: ...once', $q$ select quotes.void_payment((select id from pays where kind = 'balance')) $q$, 'כבר בוטל');
select pg_temp.assert_rows('void: the quote waits for payment again',
  $q$ select 1 from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000006c1' and status = 'approved' and paid_date is null $q$, 1);
savepoint fix;
select pg_temp.assert_ok('correct: the deposit was 40, not 30',
  $q$ select quotes.correct_payment((select id from pays where kind = 'deposit'), 40, current_date - 1, 'bank', '4411') $q$);
reset role;
select pg_temp.assert_rows('correct: ...the books, the plan and the link follow',
  $q$ select 1 where pg_temp.booked('cccccccc-0000-0000-0000-0000000006c1', 'income') = 40 and (pg_temp.exp('cccccccc-0000-0000-0000-0000000006c1', 'balance')).amount = 78
      and pg_temp.slv('cccccccc-0000-0000-0000-0000000006c1') -> 'payment' @> '{"got":40,"left":78}' $q$, 1);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_ok('correct: the same again writes nothing',
  $q$ select quotes.correct_payment((quotes.quote_money('cccccccc-0000-0000-0000-0000000006c1') -> 'payments' -> 0 ->> 'id')::uuid, 40, current_date - 1, 'bank', '4411') $q$);
reset role;
select pg_temp.assert_rows('correct: ...two records, one taken back',
  $q$ select 1 from quotes.payments where quote_id = 'cccccccc-0000-0000-0000-0000000006c1' and kind = 'deposit' having count(*) = 2 and count(voided_at) = 1 $q$, 1);
rollback to savepoint fix;
select pg_temp.assert_ok('void: then the deposit', $q$ select quotes.void_payment((select id from pays where kind = 'deposit')) $q$);
reset role;
select pg_temp.assert_num('void: the books net to nothing', pg_temp.booked('cccccccc-0000-0000-0000-0000000006c1', 'income'), 0);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000001');
select pg_temp.assert_raises('void: the owner cannot correct what was taken back',
  $q$ select finance.post_correction((select id from finance.entries where source_module = 'quotes' and amount = 88 and note like '%RLS-TEST-SG)%'), 0, 'rls') $q$, 'אין מה לתקן');
select pg_temp.assert_raises('void: ...nor its reversal',
  $q$ select finance.post_correction((select id from finance.entries where source_module = 'quotes' and amount = -88 and note like '%RLS-TEST-SG)%'), 0, 'rls') $q$, 'אין מה לתקן');
reset role;
select pg_temp.assert_rows('void: ...by reversals in the period of what they reverse; nothing was edited',
  $q$ select 1 where (select count(*) from finance.entries where note like 'ביטול רישום תשלום%' and amount in (-30, -88)
                      and entry_date = case amount when -30 then current_date - 1 else current_date end) = 2 $q$, 1);
select pg_temp.assert_rows('void: the plan is as signing made it',
  $q$ select 1 where (pg_temp.exp('cccccccc-0000-0000-0000-0000000006c1', 'deposit')).amount = 35.40
      and (pg_temp.exp('cccccccc-0000-0000-0000-0000000006c1', 'deposit')).status = 'open'
      and (pg_temp.exp('cccccccc-0000-0000-0000-0000000006c1', 'deposit')).fulfilled_by is null
      and (pg_temp.exp('cccccccc-0000-0000-0000-0000000006c1', 'deposit')).paid_amount = 0
      and (pg_temp.exp('cccccccc-0000-0000-0000-0000000006c1', 'balance')).amount = 82.60
      and (pg_temp.exp('cccccccc-0000-0000-0000-0000000006c1', 'balance')).status = 'open' $q$, 1);

-- everything at once: the deposit takes the balance's place, and gives it back
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_ok('payment: all of it as the deposit',
  $q$ select quotes.record_payment('cccccccc-0000-0000-0000-0000000006c1', 'deposit', 118, current_date, 'bank') $q$);
reset role;
select pg_temp.assert_rows('payment: ...is paid, with no balance expected',
  $q$ select 1 from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000006c1' and status = 'paid'
      and (pg_temp.exp(id, 'balance')).status = 'cancelled' $q$, 1);
-- a payment is corrected on its quote alone, or the books and the quote would part
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000001');
select pg_temp.assert_raises('payment: the owner''s correction in finance is refused, and says where to make it',
  $q$ select finance.post_correction((select id from finance.entries where amount = 118 and source_module = 'quotes' and note like '%RLS-TEST-SG)%'), 100, 'rls') $q$, 'מתקנים במסך ההצעה');
select pg_temp.assert_ok('void: that payment',
  $q$ select quotes.void_payment((quotes.quote_money('cccccccc-0000-0000-0000-0000000006c1') -> 'payments' -> 0 ->> 'id')::uuid) $q$);
reset role;
select pg_temp.assert_num('void: ...nets to nothing', pg_temp.booked('cccccccc-0000-0000-0000-0000000006c1', 'income'), 0);
select pg_temp.assert_rows('void: ...and the balance is expected again',
  $q$ select 1 where (pg_temp.exp('cccccccc-0000-0000-0000-0000000006c1', 'balance')).status = 'open'
      and (pg_temp.exp('cccccccc-0000-0000-0000-0000000006c1', 'balance')).amount = 82.60 $q$, 1);

-- the owner's override does not reach it either, by its amount or by its name
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000001');
select pg_temp.assert_raises('plan: the owner cannot mark a quote''s deposit paid in finance',
  $q$ update finance.expected set paid_amount = amount, status = 'fulfilled' where source_ref = 'cccccccc-0000-0000-0000-0000000006c1:deposit' $q$, 'נרשם במסך ההצעה');
select pg_temp.assert_raises('plan: ...nor by renaming the row first',
  $q$ update finance.expected set paid_amount = amount, status = 'fulfilled', source_ref = 'zz' where source_ref = 'cccccccc-0000-0000-0000-0000000006c1:deposit' $q$, 'נרשם במסך ההצעה');
reset role;

-- a balance signing did not plan (the deposit was the whole amount) is planned once the deposit falls short
select set_config('levyam.finance_posting', 'on', true);
delete from finance.expected where source_ref = 'cccccccc-0000-0000-0000-0000000006c1:balance';
select set_config('levyam.finance_posting', '', true);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_ok('payment: a short deposit, with no balance planned',
  $q$ select quotes.record_payment('cccccccc-0000-0000-0000-0000000006c1', 'deposit', 30, current_date, 'bank') $q$);
reset role;
select pg_temp.assert_rows('payment: ...plans the balance, by the event day, on its event',
  $q$ select 1 from quotes.quotes q where q.id = 'cccccccc-0000-0000-0000-0000000006c1'
      and (pg_temp.exp(q.id, 'balance')).amount = 88 and (pg_temp.exp(q.id, 'balance')).status = 'open'
      and (pg_temp.exp(q.id, 'balance')).due_date is not distinct from q.event_date
      and (pg_temp.exp(q.id, 'balance')).event_id = (pg_temp.exp(q.id, 'deposit')).event_id $q$, 1);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_ok('void: that deposit',
  $q$ select quotes.void_payment((quotes.quote_money('cccccccc-0000-0000-0000-0000000006c1') -> 'payments' -> 0 ->> 'id')::uuid) $q$);
reset role;

-- expenses: posted once, reversed by a void
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('expense: a quote not agreed takes none',
  $q$ select quotes.add_expense(id, gen_random_uuid(), 'food', 'x', 5, current_date, 'cash') from quotes.quotes where quote_number = 'RLS-TEST-SG-M' $q$, 'ששני הצדדים אישרו');
select pg_temp.assert_raises('expense: it says what it was for',
  $q$ select quotes.add_expense('cccccccc-0000-0000-0000-0000000006c1', gen_random_uuid(), 'food', ' ', 5, current_date, 'cash') $q$, 'על מה ההוצאה');
select pg_temp.assert_ok('expense: added',
  $q$ select quotes.add_expense('cccccccc-0000-0000-0000-0000000006c1', gen_random_uuid(), 'food', 'חומרי גלם', 40.5, current_date, 'cash', 'ספק') $q$);
select pg_temp.assert_raises('expense: its category is the module''s: finance cannot type into it',
  $q$ insert into finance.entries (kind, category, amount) values ('expense', 'event_food', 5) $q$, 'נרשמת אוטומטית');
insert into finance.entries (kind, category, amount, note) values ('expense', 'suppliers', 20, 'rls by hand');
insert into finance.entries (kind, category, amount, note) values ('income', 'bookings', 21, 'rls income');
select pg_temp.assert_rows('expense: finance''s free expenses are offered; income and the module''s own are not',
  $q$ select 1 from (select jsonb_array_elements(quotes.attachable_expenses('cccccccc-0000-0000-0000-0000000006c1')) as e) s
      where e ->> 'note' in ('rls by hand', 'rls income') or e ->> 'note' like 'חומרי גלם%' $q$, 1);
select pg_temp.assert_ok('expense: one from finance attached',
  $q$ select quotes.attach_expense('cccccccc-0000-0000-0000-0000000006c1', 'venue', (select id from finance.entries where note = 'rls by hand')) $q$);
select pg_temp.assert_raises('expense: ...to one quote only',
  $q$ select quotes.attach_expense('cccccccc-0000-0000-0000-0000000006c2', 'venue', (select id from finance.entries where note = 'rls by hand')) $q$, 'לא פנויה');
select pg_temp.assert_raises('expense: income is not attached',
  $q$ select quotes.attach_expense('cccccccc-0000-0000-0000-0000000006c1', 'venue', (select id from finance.entries where note = 'rls income')) $q$, 'לא פנויה');
select pg_temp.assert_raises('expense: an attached one is not deleted in finance',
  $q$ delete from finance.entries where note = 'rls by hand' $q$, 'מצורפת להצעה');
select pg_temp.assert_ok('expense: ...its amount is still finance''s to fix',
  $q$ update finance.entries set amount = 25 where note = 'rls by hand' $q$);
select pg_temp.assert_rows('profit: income before VAT and the expenses, per vertical, as the books hold them',
  $q$ select 1 where quotes.quote_money('cccccccc-0000-0000-0000-0000000006c1') -> 'profit'
      = '[{"vertical":"venue","income":100,"expense":25},{"vertical":"food","income":0,"expense":40.5},{"vertical":"content","income":0,"expense":0}]' $q$, 1);
reset role;
select pg_temp.assert_num('expense: the event''s books hold each once', pg_temp.booked('cccccccc-0000-0000-0000-0000000006c1', 'expense'), 65.5);
-- the answer was lost and the form sent again: one expense, one entry
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select quotes.add_expense('cccccccc-0000-0000-0000-0000000006c1', 'dddddddd-0000-0000-0000-0000000007e1', 'food', 'rls twice', 3, current_date, 'cash') from generate_series(1, 2);
reset role;
select pg_temp.assert_rows('expense: the same form sent twice posts once',
  $q$ select 1 from finance.entries where note like 'rls twice%' $q$, 1);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('expense: ...sent again with another amount, it says the first was saved',
  $q$ select quotes.add_expense('cccccccc-0000-0000-0000-0000000006c1', 'dddddddd-0000-0000-0000-0000000007e1', 'food', 'rls twice', 4, current_date, 'cash') $q$, 'כבר נשמרה');
select quotes.void_expense('dddddddd-0000-0000-0000-0000000007e1');
reset role;

-- finance moved an attached entry to another event: taking it back leaves that alone
create temp table other_event as select id from events.events
  where id is distinct from (select id from events.events where source_module = 'quotes' and source_id = 'cccccccc-0000-0000-0000-0000000006c1') limit 1;
do $$ begin if not exists (select 1 from other_event) then raise exception 'FAIL: no second event to test with'; end if; end $$;
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
insert into finance.entries (kind, category, amount, note) values ('expense', 'suppliers', 7, 'rls moved');
select quotes.attach_expense('cccccccc-0000-0000-0000-0000000006c1', 'venue', (select id from finance.entries where note = 'rls moved'));
reset role;
update finance.entries set event_id = (select id from other_event) where note = 'rls moved';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
create temp table moved_x as select e ->> 'id' as id from jsonb_array_elements(quotes.quote_money('cccccccc-0000-0000-0000-0000000006c1') -> 'expenses') e where (e ->> 'amount')::numeric = 7;
select pg_temp.assert_ok('expense: one finance has moved, taken back', $q$ select quotes.void_expense((select id::uuid from moved_x)) $q$);
reset role;
select pg_temp.assert_rows('expense: ...stays on the event finance chose',
  $q$ select 1 from finance.entries where note = 'rls moved' and event_id = (select id from other_event) $q$, 1);

create temp table exps as select id from quotes.expenses where quote_id = 'cccccccc-0000-0000-0000-0000000006c1' and voided_at is null;
grant select on exps to authenticated;
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_ok('expense: both taken back', $q$ select quotes.void_expense(id) from exps $q$);
select pg_temp.assert_raises('expense: ...once', $q$ select quotes.void_expense(id) from exps $q$, 'כבר בוטלה');
reset role;
select pg_temp.assert_num('expense: the event''s books net to nothing', pg_temp.booked('cccccccc-0000-0000-0000-0000000006c1', 'expense'), 0);
select pg_temp.assert_rows('expense: ...the attached one is finance''s again, whole, and free',
  $q$ select 1 from finance.entries where note = 'rls by hand' and amount = 25 and event_id is null and source_module is null $q$, 1);
select pg_temp.assert_rows('profit: a discount is spread so the verticals sum to the net, to the agora',
  $q$ select 1 from (select quotes.profit(jsonb_populate_record(null::quotes.quotes, jsonb_build_object('id', gen_random_uuid(), 'content',
        '{"layout":"verticals","discountPct":33.33,"items":[{"id":"a","vertical":"venue","qty":1,"price":0.01},{"id":"b","vertical":"food","qty":1,"price":33.33},{"id":"c","vertical":"content","qty":3,"price":7.77}]}'::jsonb))) as p) s
      where (select sum((e ->> 'income')::numeric) from jsonb_array_elements(p) e)
          = (quotes.compute_totals('{"layout":"verticals","discountPct":33.33,"items":[{"id":"a","vertical":"venue","qty":1,"price":0.01},{"id":"b","vertical":"food","qty":1,"price":33.33},{"id":"c","vertical":"content","qty":3,"price":7.77}]}') ->> 'net')::numeric $q$, 1);
-- a quote that comes to 0 is paid once signed, and may leave that; one with money in the books is not deleted
insert into quotes.quotes (id, quote_number, customer_name, event_date, content)
  values ('cccccccc-0000-0000-0000-0000000006c9', 'RLS-TEST-FREE', 'rls free', current_date + 20,
          '{"layout":"verticals","discountPct":100,"depositPct":30,"items":[{"id":"a","vertical":"venue","name":"x","desc":"","qty":1,"price":5}]}');
insert into quotes.contracts (quote_id, status, content) values ('cccccccc-0000-0000-0000-0000000006c9', 'draft', '{"v":2}');
select pg_temp.sign_by_hand('cccccccc-0000-0000-0000-0000000006c9');
select pg_temp.assert_rows('paid: a signed quote that comes to 0 is paid at once',
  $q$ select 1 from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000006c9' and status = 'paid' and final_price = 0 and paid_date is not null $q$, 1);
select pg_temp.assert_rows('link: signed but never agreed, neither the contract nor a payment is shown',
  $q$ select 1 where quotes.link_payment('cccccccc-0000-0000-0000-0000000006c9') is null and quotes.link_contract('cccccccc-0000-0000-0000-0000000006c9') is null $q$, 1);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_ok('paid: ...and may still be declined',
  $q$ update quotes.quotes set status = 'declined' where id = 'cccccccc-0000-0000-0000-0000000006c9' $q$);
select pg_temp.assert_ok('delete: an approved quote for the next check', $q$ update quotes.quotes set status = 'approved' where quote_number = 'RLS-TEST-UN' $q$);
select quotes.attach_expense((select id from quotes.quotes where quote_number = 'RLS-TEST-UN'), 'venue', (select id from finance.entries where note = 'rls by hand'));
select pg_temp.assert_raises('delete: a quote holding an expense is archived instead',
  $q$ delete from quotes.quotes where quote_number = 'RLS-TEST-UN' $q$, 'לארכיון');
select quotes.void_expense((quotes.quote_money((select id from quotes.quotes where quote_number = 'RLS-TEST-UN')) -> 'expenses' -> 0 ->> 'id')::uuid);
select pg_temp.assert_ok('delete: ...one that let go of it is deleted', $q$ delete from quotes.quotes where quote_number = 'RLS-TEST-UN' $q$);
reset role;
rollback to savepoint quotes_sign;

-- =====================================================================
--  QUOTES: THE BOARD AND THE DATE (63_quotes_spine.sql, 72_quotes_board.sql):
--  one quote walked through its whole life, its stage and next step read at
--  every stop; then the old quotes, and the date held in the events spine.
-- =====================================================================
savepoint quotes_board;
do $$
declare bad text;
begin
  select string_agg(r || ':' || f, ', ') into bad
  from unnest(array['anon', 'authenticated', 'service_role']) r,
       unnest(array['quotes.unseen(uuid)', 'quotes.rev(quotes.quotes)', 'quotes.next_step(quotes.quotes,boolean)', 'quotes.board(uuid)',
                    'quotes.holds_date(quotes.quotes)', 'quotes.project_quote(quotes.quotes)', 'quotes.project_event()',
                    'quotes.expected_let_go()', 'quotes.status_fits()', 'quotes.backfill_events()']) f
  where has_function_privilege(r, f, 'execute') and not (r = 'authenticated' and f = 'quotes.board(uuid)');
  if bad is not null then raise exception 'FAIL: a board or spine function is open to: %', bad; end if;
  if not has_function_privilege('authenticated', 'quotes.board(uuid)', 'execute') then
    raise exception 'FAIL: the board is closed to a signed-in user';
  end if;
  raise notice 'ok: the board is a signed-in user''s; its helpers are nobody''s';
end $$;

create function pg_temp.tdy() returns date language sql as $$ select (now() at time zone 'Asia/Jerusalem')::date $$;
create function pg_temp.nx(qid uuid) returns text language sql as $$
  select concat_ws(' ', s ->> 'stage', s ->> 'who', s ->> 'step', case when (s ->> 'late')::boolean then 'late' end)
  from quotes.quotes q, quotes.next_step(q, true) s where q.id = qid
$$;
create function pg_temp.is_next(label text, expected text, qid uuid default 'cccccccc-0000-0000-0000-0000000007b1')
returns void language plpgsql as $$
begin
  if pg_temp.nx(qid) is distinct from expected then
    raise exception 'FAIL: next step, %: expected [%], got [%]', label, expected, pg_temp.nx(qid);
  end if;
  raise notice 'ok: next step, %: %', label, expected;
end $$;
-- what the screens say: whether the customer has another version, and the one they opened
create function pg_temp.is_seen(label text, expected text, qid uuid default 'cccccccc-0000-0000-0000-0000000007b1')
returns void language plpgsql as $$
declare
  got text := (select concat_ws(' ', coalesce(s ->> 'gap', 'same'), coalesce(s ->> 'seen', 'never'))
               from quotes.quotes q, quotes.next_step(q, true) s where q.id = qid);
begin
  if got is distinct from expected then raise exception 'FAIL: what the customer sees, %: expected [%], got [%]', label, expected, got; end if;
  raise notice 'ok: what the customer sees, %: %', label, expected;
end $$;
create function pg_temp.ev(qid uuid) returns text language sql as $$
  select coalesce((select status || ' ' || (event_date - pg_temp.tdy()) from events.events where source_module = 'quotes' and source_id = qid), 'none')
$$;
create function pg_temp.is_ev(label text, expected text, qid uuid default 'cccccccc-0000-0000-0000-0000000007b1')
returns void language plpgsql as $$
begin
  if pg_temp.ev(qid) is distinct from expected then
    raise exception 'FAIL: the date, %: expected [%], got [%]', label, expected, pg_temp.ev(qid);
  end if;
  raise notice 'ok: the date, %: %', label, expected;
end $$;
create function pg_temp.owner() returns void language sql as $$ select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002') $$;
create function pg_temp.tok() returns text language sql as $$
  delete from quotes.link_rate;
  select token from quotes.share_links where quote_id = 'cccccccc-0000-0000-0000-0000000007b1'
$$;
create function pg_temp.lines() returns jsonb language sql as $$
  select '{"layout":"verticals","vatRate":0.18,"discountPct":0,"depositPct":30,
           "items":[{"id":"b1","vertical":"venue","name":"rls venue","desc":"","qty":1,"price":100}]}'::jsonb
$$;

update quotes.settings set sharing_enabled = true, validity_days = 14;
update quotes.owner_secrets set owner_signature = 'data:image/png;base64,iVBORw0KGgo=';
insert into quotes.quotes (id, quote_number, customer_name, event_date, content)
values ('cccccccc-0000-0000-0000-0000000007b1', 'RLS-TEST-BD', 'rls-test board', pg_temp.tdy() + 20, pg_temp.lines() || '{"items":[]}');
select pg_temp.is_next('a new quote', 'draft us build');
select pg_temp.is_ev('a draft holds none', 'none');
update quotes.quotes set content = pg_temp.lines() where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_next('with lines', 'draft us publish');
select pg_temp.is_seen('a draft: there is nothing to differ from', 'same never');
savepoint nx;
update quotes.quotes set valid_until = pg_temp.tdy() - 1 where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_next('a draft past its validity', 'draft us extend');
rollback to savepoint nx;
select pg_temp.owner();
select quotes.publish_version('cccccccc-0000-0000-0000-0000000007b1', 0, '');
reset role;
select pg_temp.is_next('published, no link yet', 'sent us link');
select pg_temp.is_ev('a sent quote is a tentative event', 'tentative 20');
select pg_temp.owner();
select quotes.set_share_link('cccccccc-0000-0000-0000-0000000007b1', 'create');
reset role;
select pg_temp.is_next('the link never opened', 'sent us send');
select pg_temp.is_seen('published, never opened', 'same never');
select quotes.link_seen(pg_temp.tok(), gen_random_uuid()::text, 1);
select pg_temp.is_next('opened: our approval is offered', 'sent us approve');
select pg_temp.is_seen('opened', 'same 1');
update quotes.settings set sharing_enabled = false;
update quotes.share_links set seen_version = null, enabled = false where quote_id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_next('sharing off for everyone: the link is no step', 'sent us approve');
select pg_temp.is_seen('sharing off', 'same never');
update quotes.settings set sharing_enabled = true;
select pg_temp.is_next('the link switched off', 'sent us link');
update quotes.share_links set seen_version = 1, enabled = true where quote_id = 'cccccccc-0000-0000-0000-0000000007b1';
-- the customer first, then taken back to test the other order
savepoint nx;
select quotes.link_approve(pg_temp.tok(), gen_random_uuid()::text, 1, 'דנה לוי');
select pg_temp.is_next('the customer approved first', 'sent us approve_last');
rollback to savepoint nx;
select pg_temp.owner();
select quotes.approve_version('cccccccc-0000-0000-0000-0000000007b1', 1);
reset role;
select pg_temp.is_next('we approved, the customer has not', 'sent customer approve_customer');
select quotes.link_comment(pg_temp.tok(), gen_random_uuid()::text, 1, 'line:b1', 'rls question', 'דנה');
select quotes.link_request(pg_temp.tok(), gen_random_uuid()::text, 1, 'guests', '45', '');
select pg_temp.is_next('the customer wrote', 'sent us answer');
select pg_temp.assert_num('board: a message and a request are two new things', quotes.unseen('cccccccc-0000-0000-0000-0000000007b1'), 2);
select pg_temp.owner();
select quotes.post_reply('cccccccc-0000-0000-0000-0000000007b1', 'line:b1', 'rls answer');
reset role;
-- one transaction has one now(): the answer is moved on, as a later moment would be
update quotes.comment_threads set handled_at = handled_at + interval '1 second' where quote_id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_next('answered, the request still waits', 'sent us answer');
update quotes.change_requests set status = 'declined', decided_at = now() where quote_id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_next('both dealt with', 'sent customer approve_customer');
update quotes.quotes set guests = '46' where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_next('changed since it was published', 'sent us publish_update');
select pg_temp.is_seen('changed since it was published', 'changed 1');
savepoint nx;
select quotes.link_comment(pg_temp.tok(), gen_random_uuid()::text, 1, 'general', 'rls another', 'דנה');
select pg_temp.is_next('changed, and the customer wrote: the answer comes first', 'sent us answer');
select pg_temp.is_seen('...and it is still said that they differ', 'changed 1');
rollback to savepoint nx;
savepoint nx;
update quotes.quotes set archived = true where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_seen('changed and archived: nobody reads it', 'same 1');
rollback to savepoint nx;
savepoint nx;
update quotes.quotes set hours = '10:00–17:00' where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.owner();
select quotes.publish_version('cccccccc-0000-0000-0000-0000000007b1', 1, '');
reset role;
select pg_temp.is_seen('published again, the last one opened is the first', 'unseen 1');
savepoint seen;
update quotes.share_links set seen_version = null where quote_id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_seen('...or none was', 'unseen never');
update quotes.share_links set enabled = false where quote_id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_seen('...with the link off nothing can tell', 'same never');
rollback to savepoint seen;
update quotes.settings set sharing_enabled = false;
select pg_temp.is_seen('...nor with sharing off', 'same 1');
rollback to savepoint seen;
update quotes.quotes set status = 'declined' where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_seen('...and a declined one waits for nobody', 'same 1');
rollback to savepoint seen;
select quotes.link_seen(pg_temp.tok(), gen_random_uuid()::text, 2);
select pg_temp.is_seen('...opened', 'same 2');
rollback to savepoint nx;
update quotes.quotes set guests = '' where id = 'cccccccc-0000-0000-0000-0000000007b1';
-- time: the sweep has not run yet, and has; the event's day has gone
savepoint nx;
update quotes.quotes set valid_until = pg_temp.tdy() where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_next('the last day it holds', 'sent customer approve_customer');
update quotes.quotes set valid_until = pg_temp.tdy() - 1 where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_next('past it, before the sweep', 'expired us extend');
update quotes.quotes set status = 'expired' where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_next('...and after it', 'expired us extend');
select pg_temp.is_ev('an expired quote lets go of it', 'cancelled 20');
update quotes.quotes set event_date = pg_temp.tdy() - 1 where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_next('...with its event behind it', 'expired none date_passed');
select pg_temp.is_seen('...changed, but nothing is published to them any more', 'same 1');
rollback to savepoint nx;
update quotes.quotes set event_date = pg_temp.tdy() - 1 where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_next('sent, its event behind it', 'sent us date_change');
rollback to savepoint nx;
update quotes.quotes set archived = true where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_next('archived', 'sent none archived');
select pg_temp.is_ev('archived unsigned, let go of', 'cancelled 20');
rollback to savepoint nx;
update quotes.quotes set status = 'declined' where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_next('declined', 'declined none declined');
select pg_temp.assert_raises('published: opened again as sent, never as a draft',
  $q$ update quotes.quotes set status = 'draft' where id = 'cccccccc-0000-0000-0000-0000000007b1' $q$, 'כבר פורסמה');
rollback to savepoint nx;

select quotes.link_approve(pg_temp.tok(), gen_random_uuid()::text, 1, 'דנה לוי');
select pg_temp.is_next('both approved', 'agreed customer sign');
select pg_temp.is_ev('an agreed quote holds its date', 'confirmed 20');
savepoint nx;
select quotes.link_comment(pg_temp.tok(), gen_random_uuid()::text, 1, 'general', 'rls again', 'דנה');
select pg_temp.is_next('a message comes before the signature', 'agreed us answer');
rollback to savepoint nx;
update quotes.share_links set enabled = false where quote_id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_next('agreed, the link off', 'agreed us link');
rollback to savepoint nx;
update quotes.quotes set guests = '46' where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_next('agreed and changed', 'agreed us publish_update');
update quotes.quotes set valid_until = pg_temp.tdy() - 1 where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_next('...past its validity: publishing would be refused', 'agreed us extend');
rollback to savepoint nx;
update quotes.contracts set content = jsonb_set(content, '{appendix}', '{}') where quote_id = 'cccccccc-0000-0000-0000-0000000007b1';
do $$ begin
  if (select quotes.sign_blocker(c) from quotes.contracts c where quote_id = 'cccccccc-0000-0000-0000-0000000007b1') is null then
    raise exception 'FAIL: the contract was meant to be blocked here';
  end if;
end $$;
select pg_temp.is_next('agreed, a contract that cannot be signed', 'agreed us contract_fix');
rollback to savepoint nx;
delete from quotes.contracts where quote_id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_next('agreed, no contract', 'agreed us contract');
rollback to savepoint nx;
update quotes.quotes set event_date = pg_temp.tdy() where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_next('agreed, its date moved', 'agreed us publish_update');
rollback to savepoint nx;
update quotes.quotes set content = content || '{"items":null}' where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_next('agreed, a body that cannot be read: answered, not raised', 'agreed us publish_update');
rollback to savepoint nx;
alter table quotes.approvals disable trigger user;
delete from quotes.approvals where quote_id = 'cccccccc-0000-0000-0000-0000000007b1' and side = 'customer';
alter table quotes.approvals enable trigger user;
select pg_temp.is_next('approved with an approval missing: answered, not raised', 'agreed us approve');
rollback to savepoint nx;

select pg_temp.sign_by_hand('cccccccc-0000-0000-0000-0000000007b1');
select pg_temp.is_next('signed', 'signed us deposit');
select pg_temp.assert_rows('board: ...the deposit''s amount and day are the plan''s',
  $q$ select 1 from quotes.quotes q, quotes.next_step(q, true) s where q.id = 'cccccccc-0000-0000-0000-0000000007b1'
      and (s ->> 'amount')::numeric = 35.40 and (s ->> 'day')::date = (select due_date from finance.expected where source_ref = q.id || ':deposit') $q$, 1);
savepoint nx;
select set_config('levyam.finance_posting', 'on', true);
update finance.expected set due_date = pg_temp.tdy() - 1 where source_ref = 'cccccccc-0000-0000-0000-0000000007b1:deposit';
select set_config('levyam.finance_posting', '', true);
select pg_temp.is_next('the deposit is late', 'signed us deposit late');
rollback to savepoint nx;
select pg_temp.assert_raises('signed: not a draft again', $q$ update quotes.quotes set status = 'draft' where id = 'cccccccc-0000-0000-0000-0000000007b1' $q$, 'שני הצדדים אישרו');
-- declined after signing: the plan is let go of; approved again, it is back, and so is the date
update quotes.quotes set status = 'declined' where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_ev('declined after signing', 'cancelled 20');
select pg_temp.assert_rows('spine: ...nothing is expected of it',
  $q$ select 1 from finance.expected where source_ref like 'cccccccc-0000-0000-0000-0000000007b1:%' and status = 'open' $q$, 0);
update quotes.quotes set status = 'approved' where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_ev('approved again', 'confirmed 20');
select pg_temp.assert_rows('spine: ...and its plan is whole again',
  $q$ select 1 from finance.expected where source_ref like 'cccccccc-0000-0000-0000-0000000007b1:%' and status = 'open'
      having count(*) = 2 and sum(amount) = 118 $q$, 1);
select pg_temp.assert_rows('spine: ...and the books'' log has it: two let go of, two back',
  $q$ select 1 from finance.audit_log l join finance.expected e on e.id = l.row_id
      where e.source_ref like 'cccccccc-0000-0000-0000-0000000007b1:%' $q$, 4);
-- what finance decided stands: a corrected amount, a row it cancelled before or after the decline
savepoint nx;
select set_config('levyam.finance_posting', 'on', true);
update finance.expected set amount = 20 where source_ref = 'cccccccc-0000-0000-0000-0000000007b1:deposit';
select set_config('levyam.finance_posting', '', true);
update finance.expected set status = 'cancelled' where source_ref = 'cccccccc-0000-0000-0000-0000000007b1:balance';
update quotes.quotes set status = 'declined' where id = 'cccccccc-0000-0000-0000-0000000007b1';
update quotes.quotes set status = 'approved' where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.assert_rows('spine: a corrected deposit comes back as corrected, a balance finance cancelled does not',
  $q$ select 1 from finance.expected where source_ref like 'cccccccc-0000-0000-0000-0000000007b1:%'
      having string_agg(reason || ' ' || status || ' ' || amount, ', ' order by reason desc) = 'deposit open 20.00, balance cancelled 82.60' $q$, 1);
update quotes.quotes set status = 'declined' where id = 'cccccccc-0000-0000-0000-0000000007b1';
savepoint again;
update finance.expected set status = 'cancelled' where source_ref = 'cccccccc-0000-0000-0000-0000000007b1:deposit';
update quotes.quotes set status = 'approved' where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.assert_rows('spine: ...nor one finance cancelled over the quote''s own cancelling',
  $q$ select 1 from finance.expected where source_ref = 'cccccccc-0000-0000-0000-0000000007b1:deposit' and status = 'cancelled' $q$, 1);
rollback to savepoint again;
update finance.expected set status = 'open' where source_ref = 'cccccccc-0000-0000-0000-0000000007b1:deposit';
update quotes.quotes set notes = 'rls' where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.assert_rows('spine: a row finance reopened stays open through an edit of the declined quote',
  $q$ select 1 from finance.expected where source_ref = 'cccccccc-0000-0000-0000-0000000007b1:deposit' and status = 'open' $q$, 1);
update finance.expected set status = 'cancelled' where source_ref = 'cccccccc-0000-0000-0000-0000000007b1:deposit';
update quotes.quotes set status = 'approved' where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.assert_rows('spine: ...nor one finance reopened and cancelled itself while it was declined',
  $q$ select 1 from finance.expected where source_ref = 'cccccccc-0000-0000-0000-0000000007b1:deposit' and status = 'cancelled' $q$, 1);
rollback to savepoint nx;

select pg_temp.owner();
select quotes.record_payment('cccccccc-0000-0000-0000-0000000007b1', 'deposit', 35.4, pg_temp.tdy(), 'bank');
reset role;
select pg_temp.is_next('the deposit came: nobody''s turn until the event', 'deposit later collect_later');
savepoint nx;
update quotes.quotes set status = 'declined' where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.owner();
select quotes.void_payment((select (p ->> 'id')::uuid from jsonb_array_elements(quotes.quote_money('cccccccc-0000-0000-0000-0000000007b1') -> 'payments') p limit 1));
reset role;
select pg_temp.assert_rows('spine: the deposit of a declined quote given back: nothing is expected of it',
  $q$ select 1 from finance.expected where source_ref like 'cccccccc-0000-0000-0000-0000000007b1:%' and status = 'cancelled' $q$, 2);
update quotes.quotes set status = 'approved' where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.assert_rows('spine: ...approved again, all of it is',
  $q$ select 1 from finance.expected where source_ref like 'cccccccc-0000-0000-0000-0000000007b1:%' and status = 'open' having sum(amount) = 118 $q$, 1);
rollback to savepoint nx;
create function pg_temp.void_deposit(qid uuid) returns void language plpgsql as $$
begin
  perform pg_temp.owner();
  perform quotes.void_payment((select (p ->> 'id')::uuid from jsonb_array_elements(quotes.quote_money(qid) -> 'payments') p limit 1));
  perform set_config('role', 'postgres', true);
end $$;
savepoint nx;
update finance.expected set status = 'cancelled' where source_ref = 'cccccccc-0000-0000-0000-0000000007b1:balance';
update quotes.quotes set status = 'declined' where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.void_deposit('cccccccc-0000-0000-0000-0000000007b1');
update quotes.quotes set status = 'approved' where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.assert_rows('spine: ...but a balance finance cancelled itself',
  $q$ select 1 from finance.expected where source_ref like 'cccccccc-0000-0000-0000-0000000007b1:%'
      having string_agg(reason || ' ' || status, ', ' order by reason desc) = 'deposit open, balance cancelled' $q$, 1);
rollback to savepoint nx;
update quotes.quotes set event_date = pg_temp.tdy() where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_next('the event''s day: the balance is ours', 'deposit us balance');
update quotes.quotes set event_date = pg_temp.tdy() - 1 where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_next('the day after', 'deposit us balance late');
rollback to savepoint nx;
update quotes.quotes set event_date = null where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_next('no date at all: collect now', 'deposit us balance');
rollback to savepoint nx;
-- who may read what
select pg_temp.owner();
select pg_temp.assert_rows('board: a manager reads every quote, and one',
  $q$ select 1 where jsonb_array_length(quotes.board()) = (select count(*) from quotes.quotes)
      and jsonb_array_length(quotes.board('cccccccc-0000-0000-0000-0000000007b1')) = 1
      and (quotes.board('cccccccc-0000-0000-0000-0000000007b1') -> 0 ->> 'amount')::numeric = 82.60 $q$, 1);
select pg_temp.assert_rows('board: a quote that is not there is an empty list', $q$ select 1 where quotes.board(gen_random_uuid()) = '[]' $q$, 1);
reset role;
-- the mark the screens watch: still while nothing happens, and moved by each thing they show
create function pg_temp.moves(label text, act text) returns void language plpgsql as $$
declare
  was text := (select quotes.rev(q) from quotes.quotes q where q.id = 'cccccccc-0000-0000-0000-0000000007b1');
  now_ text;
begin
  execute act;
  now_ := (select quotes.rev(q) from quotes.quotes q where q.id = 'cccccccc-0000-0000-0000-0000000007b1');
  if (was = now_) is distinct from (label like 'nothing%') then raise exception 'FAIL: the mark, %', label; end if;
  raise notice 'ok: the mark, %', label;
end $$;
savepoint nx;
select pg_temp.moves('nothing done: it stands', 'select 1');
select pg_temp.moves('a detail of the quote', $q$ update quotes.quotes set notes = 'rls mark' where id = 'cccccccc-0000-0000-0000-0000000007b1' $q$);
select pg_temp.moves('a message', $q$ insert into quotes.comments (quote_id, anchor, side, author_name, body, version) values ('cccccccc-0000-0000-0000-0000000007b1', 'general', 'customer', 'rls', 'rls', 1) $q$);
select pg_temp.moves('a thread handled', $q$ update quotes.comment_threads set resolved = not resolved where quote_id = 'cccccccc-0000-0000-0000-0000000007b1' $q$);
select pg_temp.moves('a request decided', $q$ update quotes.change_requests set status = 'pending', decided_at = null where quote_id = 'cccccccc-0000-0000-0000-0000000007b1' $q$);
select pg_temp.moves('the link opened', $q$ update quotes.share_links set seen_at = now() + interval '1 minute' where quote_id = 'cccccccc-0000-0000-0000-0000000007b1' $q$);
select pg_temp.moves('the link switched', $q$ update quotes.share_links set enabled = not enabled where quote_id = 'cccccccc-0000-0000-0000-0000000007b1' $q$);
select pg_temp.moves('a payment taken back', $q$ select pg_temp.void_deposit('cccccccc-0000-0000-0000-0000000007b1') $q$);
rollback to savepoint nx;
insert into core.roles (key, label_he, label_ar) values ('rls-board', 'בדיקה', 'اختبار');
insert into core.role_permissions (role_id, permission_id)
  select r.id, p.id from core.roles r, core.permissions p where r.key = 'rls-board' and p.key = 'quotes.view';
delete from core.user_roles where user_id = 'aaaaaaaa-0000-0000-0000-000000000003';
insert into core.user_roles (user_id, role_id) select 'aaaaaaaa-0000-0000-0000-000000000003', id from core.roles where key = 'rls-board';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000003');
select pg_temp.assert_rows('board: quotes.view alone reads the step, not what was received',
  $q$ select 1 where quotes.board('cccccccc-0000-0000-0000-0000000007b1') -> 0 @> '{"step":"collect_later","amount":null}' $q$, 1);
reset role;
delete from core.role_permissions where role_id = (select id from core.roles where key = 'rls-board');
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000003');
select pg_temp.assert_raises('board: without quotes.view there is none', $q$ select quotes.board() $q$, '(quotes.view)');
reset role;

select pg_temp.owner();
select quotes.record_payment('cccccccc-0000-0000-0000-0000000007b1', 'balance', 82.6, pg_temp.tdy(), 'bank');
reset role;
select pg_temp.is_next('all paid before the event', 'paid later expenses_later');
select pg_temp.is_ev('a paid quote holds its date', 'confirmed 20');
update quotes.quotes set archived = true where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_ev('...archived too', 'confirmed 20');
update quotes.quotes set archived = false, event_date = pg_temp.tdy() where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_next('the event''s day, all paid', 'paid us expenses');
select pg_temp.owner();
select quotes.add_expense('cccccccc-0000-0000-0000-0000000007b1', gen_random_uuid(), 'venue', 'rls', 5, pg_temp.tdy(), 'cash');
reset role;
select pg_temp.is_next('its expenses in: Lev Yam closes it', 'paid us close');
savepoint closing;
update quotes.quotes set event_date = pg_temp.tdy() + 1 where id = 'cccccccc-0000-0000-0000-0000000007b1';
select pg_temp.is_next('...not before the event', 'paid later close_later');
select pg_temp.owner();
select pg_temp.assert_raises('close: ...which the database says too', $q$ select quotes.set_closed('cccccccc-0000-0000-0000-0000000007b1', true) $q$, 'אחרי שהאירוע התקיים');
rollback to savepoint closing;
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000003');
select pg_temp.assert_raises('close: needs quotes.manage', $q$ select quotes.set_closed('cccccccc-0000-0000-0000-0000000007b1', true) $q$, '(quotes.manage)');
select pg_temp.owner();
select pg_temp.assert_rows('close: only through its function',
  $q$ select 1 where not has_column_privilege('authenticated', 'quotes.quotes', 'closed_at', 'update') and not has_column_privilege('authenticated', 'quotes.quotes', 'closed_at', 'insert') $q$, 1);
select pg_temp.assert_ok('close: Lev Yam closes it', $q$ select quotes.set_closed('cccccccc-0000-0000-0000-0000000007b1', true) $q$);
select pg_temp.assert_ok('close: ...twice is once', $q$ select quotes.set_closed('cccccccc-0000-0000-0000-0000000007b1', true) $q$);
select pg_temp.assert_raises('closed: no payment is taken back',
  $q$ select quotes.void_payment((select (p ->> 'id')::uuid from jsonb_array_elements(quotes.quote_money('cccccccc-0000-0000-0000-0000000007b1') -> 'payments') p
                               where p ->> 'kind' = 'balance' and p ->> 'voided_at' is null)) $q$, 'ההצעה סגורה');
select pg_temp.assert_raises('closed: no expense is added',
  $q$ select quotes.add_expense('cccccccc-0000-0000-0000-0000000007b1', gen_random_uuid(), 'venue', 'rls', 5, pg_temp.tdy(), 'cash') $q$, 'ההצעה סגורה');
select pg_temp.assert_ok('closed: notes and archive stay open', $q$ update quotes.quotes set notes = 'x', archived = false where id = 'cccccccc-0000-0000-0000-0000000007b1' $q$);
reset role;
select pg_temp.assert_raises('closed: its status stands, whoever writes', $q$ update quotes.quotes set status = 'approved' where id = 'cccccccc-0000-0000-0000-0000000007b1' $q$, 'ההצעה סגורה');
select pg_temp.assert_rows('closed: who and when', $q$ select 1 from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000007b1' and closed_at is not null and closed_by = 'aaaaaaaa-0000-0000-0000-000000000002' $q$, 1);
select pg_temp.is_next('closed', 'paid done done');
select pg_temp.owner();
select pg_temp.assert_ok('close: opened again', $q$ select quotes.set_closed('cccccccc-0000-0000-0000-0000000007b1', false) $q$);
reset role;
select pg_temp.is_next('...and it is Lev Yam''s to close', 'paid us close');
rollback to savepoint closing;

-- a quote with no deposit goes straight to the balance; one signed with no date gets its event late
insert into quotes.quotes (id, quote_number, customer_name, status, content)
values ('cccccccc-0000-0000-0000-0000000007b2', 'RLS-TEST-BN', 'rls-test nodep', 'approved', pg_temp.lines() || '{"depositPct":0}'),
       ('cccccccc-0000-0000-0000-0000000007b3', 'RLS-TEST-BL', 'rls-test late', 'approved', pg_temp.lines());
insert into quotes.contracts (quote_id, status, content)
  select id, 'draft', '{"v":2}' from quotes.quotes where id in ('cccccccc-0000-0000-0000-0000000007b2', 'cccccccc-0000-0000-0000-0000000007b3');
-- the contract holds the quote as it stands (sign_blocker, 68)
create function pg_temp.refresh(qid uuid) returns void language sql as $$
  update quotes.contracts c set content = c.content || jsonb_build_object('appendix', quotes.contract_appendix(q))
  from quotes.quotes q where q.id = c.quote_id and q.id = qid $$;
select pg_temp.refresh('cccccccc-0000-0000-0000-0000000007b2');
select pg_temp.is_next('approved outside the link: the contract is offered to sign', 'agreed customer sign', 'cccccccc-0000-0000-0000-0000000007b2');
savepoint nx;
update quotes.quotes set event_date = pg_temp.tdy() where id = 'cccccccc-0000-0000-0000-0000000007b2';
select pg_temp.is_next('the date changed since the contract was built: refresh it', 'agreed us contract_fix', 'cccccccc-0000-0000-0000-0000000007b2');
select pg_temp.refresh('cccccccc-0000-0000-0000-0000000007b2');
select pg_temp.is_next('the event''s day, still unsigned: ours', 'agreed us sign_now', 'cccccccc-0000-0000-0000-0000000007b2');
update quotes.quotes set event_date = pg_temp.tdy() - 1 where id = 'cccccccc-0000-0000-0000-0000000007b2';
select pg_temp.refresh('cccccccc-0000-0000-0000-0000000007b2');
select pg_temp.is_next('...and the day after', 'agreed us sign_now late', 'cccccccc-0000-0000-0000-0000000007b2');
rollback to savepoint nx;
select pg_temp.sign_by_hand('cccccccc-0000-0000-0000-0000000007b2', 'cccccccc-0000-0000-0000-0000000007b3');
select pg_temp.is_next('no deposit, no date', 'signed us balance', 'cccccccc-0000-0000-0000-0000000007b2');
update quotes.quotes set event_date = pg_temp.tdy() + 9 where id = 'cccccccc-0000-0000-0000-0000000007b2';
select pg_temp.is_next('no deposit, the event ahead', 'signed later collect_later', 'cccccccc-0000-0000-0000-0000000007b2');
-- a deposit of the whole sum, received short: declined, given back, approved again
insert into quotes.quotes (id, quote_number, customer_name, status, event_date, content)
values ('cccccccc-0000-0000-0000-0000000007b7', 'RLS-TEST-BW', 'rls-test whole', 'approved', pg_temp.tdy() + 9, pg_temp.lines() || '{"depositPct":100}');
insert into quotes.contracts (quote_id, status, content) values ('cccccccc-0000-0000-0000-0000000007b7', 'draft', '{"v":2}');
select pg_temp.sign_by_hand('cccccccc-0000-0000-0000-0000000007b7');
select pg_temp.owner();
select quotes.record_payment('cccccccc-0000-0000-0000-0000000007b7', 'deposit', 50, pg_temp.tdy(), 'bank');
reset role;
update quotes.quotes set status = 'declined' where id = 'cccccccc-0000-0000-0000-0000000007b7';
select pg_temp.void_deposit('cccccccc-0000-0000-0000-0000000007b7');
update quotes.quotes set status = 'approved' where id = 'cccccccc-0000-0000-0000-0000000007b7';
select pg_temp.assert_rows('spine: ...never more than the quote''s total is expected',
  $q$ select 1 from finance.expected where source_ref like 'cccccccc-0000-0000-0000-0000000007b7:%' and status = 'open' having sum(amount) = 118 $q$, 1);
select pg_temp.is_ev('no date, no event', 'none', 'cccccccc-0000-0000-0000-0000000007b3');
select pg_temp.assert_raises('signed, never published: not sent by hand', $q$ update quotes.quotes set status = 'sent' where id = 'cccccccc-0000-0000-0000-0000000007b2' $q$, 'ההסכם של ההצעה נחתם');
select pg_temp.assert_raises('...nor expired', $q$ update quotes.quotes set status = 'expired' where id = 'cccccccc-0000-0000-0000-0000000007b2' $q$, 'ההסכם של ההצעה נחתם');
insert into finance.entries (kind, category, amount, note) values ('expense', 'suppliers', 7, 'rls spine');
select pg_temp.owner();
select quotes.record_payment('cccccccc-0000-0000-0000-0000000007b3', 'deposit', 35.4, pg_temp.tdy(), 'bank');
select quotes.add_expense('cccccccc-0000-0000-0000-0000000007b3', gen_random_uuid(), 'food', 'rls', 5, pg_temp.tdy(), 'cash');
select quotes.attach_expense('cccccccc-0000-0000-0000-0000000007b3', 'venue', (select id from finance.entries where note = 'rls spine'));
reset role;
update quotes.quotes set event_date = pg_temp.tdy() + 9 where id = 'cccccccc-0000-0000-0000-0000000007b3';
select pg_temp.assert_rows('spine: the late event takes the money already written: the deposit, both expenses, the plan',
  $q$ select 1 from events.events e where e.source_id = 'cccccccc-0000-0000-0000-0000000007b3' and e.status = 'confirmed'
      and (select count(*) = 3 and sum(case kind when 'income' then amount else -amount end) = 23.40 from finance.entries where event_id = e.id)
      and (select count(*) from finance.expected where event_id = e.id) = 2
      and (select due_date from finance.expected where source_ref = e.source_id || ':balance') = e.event_date $q$, 1);
select pg_temp.owner();
select quotes.void_expense(x.id) from (select (e ->> 'id')::uuid as id from jsonb_array_elements(quotes.quote_money('cccccccc-0000-0000-0000-0000000007b3') -> 'expenses') e where (e ->> 'amount')::numeric = 7) x;
reset role;
select pg_temp.assert_rows('spine: ...and an attached expense taken back lets go of it',
  $q$ select 1 from finance.entries where note = 'rls spine' and event_id is null $q$, 1);

-- quotes built before the vertical editor
insert into quotes.quotes (id, quote_number, customer_name, event_date, content)
values ('cccccccc-0000-0000-0000-0000000007b4', 'RLS-TEST-BO', 'rls-test old', pg_temp.tdy() + 9,
        '{"items":[{"id":"m1","desc":"rls venue","qty":"1","price":"50"}],"vatRate":0.18,"depositPct":"30"}');
create function pg_temp.old(st text, days integer) returns void language sql as $$
  update quotes.quotes set status = st, event_date = pg_temp.tdy() + days where id = 'cccccccc-0000-0000-0000-0000000007b4'
$$;
select pg_temp.is_next('old draft', 'draft us old_draft', 'cccccccc-0000-0000-0000-0000000007b4');
select pg_temp.old('draft', -1);
select pg_temp.is_next('old draft, its date gone', 'draft none date_passed', 'cccccccc-0000-0000-0000-0000000007b4');
select pg_temp.old('sent', 9);
select pg_temp.is_next('old, sent', 'sent customer old_sent', 'cccccccc-0000-0000-0000-0000000007b4');
select pg_temp.old('approved', 9);
select pg_temp.assert_ok('old, unsigned: any status by hand', $q$ select pg_temp.old('draft', 9), pg_temp.old('approved', 9) $q$);
select pg_temp.is_next('old, approved, the event ahead', 'agreed later collect_later', 'cccccccc-0000-0000-0000-0000000007b4');
select pg_temp.is_ev('approved by hand holds its date', 'confirmed 9', 'cccccccc-0000-0000-0000-0000000007b4');
select pg_temp.old('approved', 0);
select pg_temp.is_next('old, the event''s day', 'agreed us collect_old', 'cccccccc-0000-0000-0000-0000000007b4');
select pg_temp.old('approved', -1);
select pg_temp.is_next('old, the day after', 'agreed us collect_old late', 'cccccccc-0000-0000-0000-0000000007b4');
savepoint nx;
select pg_temp.old('sent', 9);
insert into quotes.contracts (quote_id, status, content) values ('cccccccc-0000-0000-0000-0000000007b4', 'draft', '{}');
alter table quotes.contracts disable trigger user;
update quotes.contracts set status = 'signed' where quote_id = 'cccccccc-0000-0000-0000-0000000007b4';
alter table quotes.contracts enable trigger user;
select pg_temp.is_next('old, signed while it still said sent', 'signed later collect_later', 'cccccccc-0000-0000-0000-0000000007b4');
update quotes.quotes set sent_date = pg_temp.tdy() - 30 where id = 'cccccccc-0000-0000-0000-0000000007b4';
select pg_temp.owner();
select quotes.auto_expire();
reset role;
select pg_temp.assert_rows('spine: ...and the sweep leaves it alone',
  $q$ select 1 from quotes.quotes where id = 'cccccccc-0000-0000-0000-0000000007b4' and status = 'sent' $q$, 1);
rollback to savepoint nx;
select pg_temp.old('expired', 9);
select pg_temp.is_next('old, expired', 'expired none expired_old', 'cccccccc-0000-0000-0000-0000000007b4');
select pg_temp.old('paid', -1);
select pg_temp.is_next('old, paid', 'paid us close', 'cccccccc-0000-0000-0000-0000000007b4');
insert into quotes.quotes (id, quote_number, customer_name, status, event_date, content)
values ('cccccccc-0000-0000-0000-0000000007b5', 'RLS-TEST-BE', 'rls-test totals', 'paid', pg_temp.tdy() - 9, '{}'),
       ('cccccccc-0000-0000-0000-0000000007b6', 'RLS-TEST-BF', 'rls-test empty', 'draft', pg_temp.tdy() + 9, '{}');
select pg_temp.is_next('old, paid, only its totals kept', 'paid us close', 'cccccccc-0000-0000-0000-0000000007b5');
select pg_temp.is_next('an empty draft is a new quote', 'draft us build', 'cccccccc-0000-0000-0000-0000000007b6');
-- a finished event is not brought back to life
update events.events set status = 'done' where source_id = 'cccccccc-0000-0000-0000-0000000007b4';
update quotes.quotes set hours = '10:00–14:00' where id = 'cccccccc-0000-0000-0000-0000000007b4';
select pg_temp.is_ev('a done event stays done', 'done -1', 'cccccccc-0000-0000-0000-0000000007b4');
select pg_temp.old('declined', -1);
select pg_temp.is_ev('...its quote declined too', 'done -1', 'cccccccc-0000-0000-0000-0000000007b4');
-- an old signed quote, declined and then marked paid: the income is posted
update events.events set status = 'confirmed' where source_id = 'cccccccc-0000-0000-0000-0000000007b4';
select pg_temp.old('approved', 9);
insert into quotes.contracts (quote_id, status, content) values ('cccccccc-0000-0000-0000-0000000007b4', 'draft', '{}');
select pg_temp.sign_by_hand('cccccccc-0000-0000-0000-0000000007b4');
select pg_temp.old('declined', 9);
select pg_temp.old('paid', 9);
select pg_temp.assert_rows('spine: ...declined and then paid by hand: every planned row is income',
  $q$ select 1 from quotes.quotes q where q.id = 'cccccccc-0000-0000-0000-0000000007b4'
      and q.final_price = (select sum(n.amount) from finance.entries n join finance.expected e on n.source_ref like 'expected:' || e.id || '%' where e.source_ref like q.id || ':%' and e.status = 'fulfilled') $q$, 1);
rollback to savepoint quotes_board;

-- =====================================================================
--  QUOTES: THE LOCKDOWN (73_quotes_lockdown.sql) — what a client may still write
--  by hand. Every rule is checked as the manager, who holds every quotes permission.
-- =====================================================================
savepoint quotes_lockdown;
select pg_temp.seed_actor();
do $$
declare
  helpers text[] := array['quotes.signed_has_record()', 'quotes.assert_vertical_body(jsonb)', 'quotes.client_write()'];
  bad     text;
begin
  select string_agg(r || ':' || f, ', ') into bad
  from unnest(array['anon', 'authenticated', 'service_role']) r, unnest(helpers) f
  where has_function_privilege(r, f, 'execute');
  if bad is not null then
    raise exception 'FAIL: lockdown: a helper is open to a client role: %', bad;
  end if;
  if not has_function_privilege('authenticated', 'quotes.set_contract_status(uuid,text)', 'execute')
     or has_function_privilege('anon', 'quotes.set_contract_status(uuid,text)', 'execute') then
    raise exception 'FAIL: lockdown: set_contract_status is for signed-in users alone';
  end if;
  if has_any_column_privilege('authenticated', 'quotes.contracts', 'insert, update')
     or has_table_privilege('authenticated', 'quotes.contracts', 'delete') then
    raise exception 'FAIL: lockdown: a client can write quotes.contracts';
  end if;
  raise notice 'ok: lockdown: the helpers are closed, contracts take no direct write';
end $$;
select pg_temp.assert_rows('lockdown: contracts keep one policy, to read (30 alone brings the others back)',
  $q$ select 1 from pg_policies where schemaname = 'quotes' and tablename = 'contracts' having string_agg(policyname, ',') = 'quotes_contracts_select' $q$, 1);
select pg_temp.assert_rows('lockdown: exactly these quote columns are inserted by a client',
  $q$ select 1 from pg_attribute where attrelid = 'quotes.quotes'::regclass and attnum > 0 and not attisdropped
        and has_column_privilege('authenticated', attrelid, attnum, 'insert')
      having string_agg(attname, ',' order by attname) = 'contact_person,content,customer_name,email,event_date,event_type,guests,hours,lead_source_id,phone' $q$, 1);
select pg_temp.assert_rows('lockdown: ...and exactly these updated',
  $q$ select 1 from pg_attribute where attrelid = 'quotes.quotes'::regclass and attnum > 0 and not attisdropped
        and has_column_privilege('authenticated', attrelid, attnum, 'update')
      having string_agg(attname, ',' order by attname) = 'archived,contact_person,content,customer_name,email,event_date,event_type,guests,hours,lead_source_id,notes,phone,prep_checklist,status' $q$, 1);

-- LD-S signed · LD-P paid by hand · LD-F an old flat quote · LD-T an old one, only its totals kept
create function pg_temp.ld(n text) returns uuid language sql stable as $$
  select id from quotes.quotes where quote_number = 'RLS-LD-' || n $$;
create function pg_temp.body(patch jsonb default '{}', line jsonb default '{}') returns jsonb language sql immutable as $$
  select '{"layout":"verticals","vatRate":0.18,"discountPct":0,"depositPct":30}'::jsonb
    || jsonb_build_object('items', jsonb_build_array('{"id":"a","vertical":"venue","name":"x","desc":"","qty":1,"price":100}'::jsonb || line)) || patch $$;
insert into quotes.quotes (quote_number, customer_name, status, content)
values ('RLS-LD-S', 'rls ld', 'approved', pg_temp.body()), ('RLS-LD-F', 'rls ld', 'sent', '{"items":[{"qty":1,"price":10}]}'),
       ('RLS-LD-P', 'rls ld', 'approved', '{"items":[{"qty":1,"price":10}]}'), ('RLS-LD-T', 'rls ld', 'sent', '{}');
-- a total with no lines, as the import left it: the totals trigger would clear it
alter table quotes.quotes disable trigger quotes_quotes_totals;
update quotes.quotes set final_price = 5000 where quote_number = 'RLS-LD-T';
alter table quotes.quotes enable trigger quotes_quotes_totals;
update quotes.quotes set status = 'paid' where id = pg_temp.ld('P');
insert into quotes.contracts (quote_id, status, content) values (pg_temp.ld('S'), 'draft', '{"v":2}'), (pg_temp.ld('F'), 'draft', '{}');

-- a contract: sent, and a draft again
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000003');
select pg_temp.assert_raises('contract status: staff cannot',
  $q$ select quotes.set_contract_status(gen_random_uuid(), 'sent') $q$, 'quotes.contracts');
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_ok('contract status: the manager marks it sent',
  $q$ select quotes.set_contract_status(id, 'sent') from quotes.contracts where quote_id = pg_temp.ld('F') $q$);
select pg_temp.assert_rows('contract status: ...with the day it was sent',
  $q$ select 1 from quotes.contracts where quote_id = pg_temp.ld('F') and status = 'sent' and sent_date is not null $q$, 1);
select pg_temp.assert_ok('contract status: ...and a draft again',
  $q$ select quotes.set_contract_status(id, 'draft') from quotes.contracts where quote_id = pg_temp.ld('F') $q$);
select pg_temp.assert_raises('contract status: signed is not a choice',
  $q$ select quotes.set_contract_status(id, 'signed') from quotes.contracts where quote_id = pg_temp.ld('F') $q$, 'חתימה נרשמת');
select pg_temp.assert_raises('contract status: ...nor is none',
  $q$ select quotes.set_contract_status(id, null) from quotes.contracts where quote_id = pg_temp.ld('F') $q$, 'חתימה נרשמת');
select pg_temp.assert_raises('contract status: an unknown contract',
  $q$ select quotes.set_contract_status(gen_random_uuid(), 'sent') $q$, 'לא נמצא');
select pg_temp.assert_denied('contracts: not made by hand',
  $q$ insert into quotes.contracts (quote_id, status, content) values (pg_temp.ld('T'), 'draft', '{}') $q$);
reset role;
select pg_temp.assert_raises('signed: refused without its record, even for the table''s owner',
  $q$ update quotes.contracts set status = 'signed' where quote_id = pg_temp.ld('S') $q$, 'רישום של החתימה');
select pg_temp.sign_by_hand(pg_temp.ld('S'));
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('contract status: a signed one keeps its own',
  $q$ select quotes.set_contract_status(id, 'draft') from quotes.contracts where quote_id = pg_temp.ld('S') $q$, 'כבר נחתם');

-- a new quote, the way the screen saves it
select pg_temp.assert_ok('quote: made with its details and its lines',
  $q$ insert into quotes.quotes (customer_name, phone, event_date, content) values ('rls ld new', '050', current_date + 9, pg_temp.body()) $q$);
select pg_temp.assert_rows('quote: ...numbered, totalled and signed by its author in the database',
  $q$ select 1 from quotes.quotes where customer_name = 'rls ld new' and quote_number is not null and final_price = 118
        and status = 'draft' and created_by = 'aaaaaaaa-0000-0000-0000-000000000002' $q$, 1);
select pg_temp.assert_denied('quote: its number is not the client''s to choose',
  $q$ insert into quotes.quotes (quote_number, customer_name) values ('RLS-LD-X', 'x') $q$);
select pg_temp.assert_denied('quote: ...nor its first status',
  $q$ insert into quotes.quotes (customer_name, status) values ('x', 'sent') $q$);
do $$
declare col text;
begin
  foreach col in array array['subtotal', 'discount_pct', 'final_price', 'vat_rate', 'deposit_pct', 'valid_until', 'event_confirmed',
                             'sent_date', 'paid_date', 'quote_number', 'created_by', 'issue_date'] loop
    perform pg_temp.assert_denied('quote: ' || col || ' is not written by a client',
      format('update quotes.quotes set %1$I = %1$I where quote_number = ''RLS-LD-F''', col));
  end loop;
end $$;

-- the body: only what the editor can open again
create function pg_temp.assert_body(label text, body jsonb, fragment text) returns void language plpgsql as $$
begin
  perform pg_temp.assert_raises('body: ' || label, format('update quotes.quotes set content = %L where customer_name = ''rls ld new''', body), fragment);
  perform pg_temp.assert_raises('body: ' || label || ' (a new quote)', format('insert into quotes.quotes (customer_name, content) values (''x'', %L)', body), fragment);
end $$;
select pg_temp.assert_body('a vertical nobody knows', pg_temp.body('{}', '{"vertical":"zoo"}'), 'שורה שאינה תקינה');
select pg_temp.assert_body('a line with no id', pg_temp.body('{}', '{"id":null}'), 'שורה שאינה תקינה');
select pg_temp.assert_body('a line that is not one', pg_temp.body('{"items":["x"]}'), 'שורה שאינה תקינה');
select pg_temp.assert_body('no list of lines', pg_temp.body('{"items":{}}'), 'אינו תקין');
select pg_temp.assert_body('a price below zero', pg_temp.body('{}', '{"price":-1}'), 'אינם מתחת לאפס');
select pg_temp.assert_body('a quantity below zero', pg_temp.body('{}', '{"qty":-1}'), 'אינם מתחת לאפס');
select pg_temp.assert_body('a discount above 100', pg_temp.body('{"discountPct":101}'), 'בין 0 ל־100');
select pg_temp.assert_body('...below zero', pg_temp.body('{"discountPct":-1}'), 'בין 0 ל־100');
select pg_temp.assert_body('a deposit above 100', pg_temp.body('{"depositPct":101}'), 'בין 0 ל־100');
select pg_temp.assert_body('...with no lines yet too', pg_temp.body('{"items":[],"depositPct":150}'), 'בין 0 ל־100');
select pg_temp.assert_body('a VAT rate above 1', pg_temp.body('{"vatRate":18}'), 'בין 0 ל־1');
select pg_temp.assert_body('a price that is no number', pg_temp.body('{}', '{"price":"abc"}'), 'שאינם מספר');

-- an old quote: read, its status and notes, never its body
select pg_temp.assert_raises('old quote: no new one in the flat shape',
  $q$ insert into quotes.quotes (customer_name, content) values ('x', '{"items":[{"qty":1,"price":10}]}') $q$, 'במבנה החדש');
select pg_temp.assert_raises('old quote: its lines do not change',
  $q$ update quotes.quotes set content = '{"items":[{"qty":1,"price":20}]}' where id = pg_temp.ld('F') $q$, 'מהמבנה הקודם');
select pg_temp.assert_raises('old quote: ...nor are they emptied',
  $q$ update quotes.quotes set content = '{}' where id = pg_temp.ld('F') $q$, 'מהמבנה הקודם');
select pg_temp.assert_raises('old quote: ...nor does one that kept only its totals take a body',
  $q$ update quotes.quotes set content = pg_temp.body() where id = pg_temp.ld('T') $q$, 'מהמבנה הקודם');
select pg_temp.assert_raises('old quote: ...nor its details',
  $q$ update quotes.quotes set customer_name = 'y' where id = pg_temp.ld('F') $q$, 'מהמבנה הקודם');
select pg_temp.assert_raises('old quote: ...nor does it become an empty draft, to be built anew',
  $q$ update quotes.quotes set status = 'draft' where id = pg_temp.ld('T') $q$, 'אינה חוזרת לטיוטה');
select pg_temp.assert_ok('old quote: ...marked expired',
  $q$ update quotes.quotes set status = 'expired' where id = pg_temp.ld('T') $q$);
select pg_temp.assert_raises('old quote: ...nor does a longer validity make it one',
  $q$ select quotes.extend_validity(pg_temp.ld('T'), current_date + 30) $q$, 'אינה חוזרת לטיוטה');
insert into quotes.quotes (customer_name) values ('rls ld blank');
select pg_temp.assert_ok('blank: a draft nothing was written in, marked sent by mistake',
  $q$ update quotes.quotes set status = 'sent' where customer_name = 'rls ld blank' $q$);
select pg_temp.assert_ok('blank: ...is a draft again',
  $q$ update quotes.quotes set status = 'draft' where customer_name = 'rls ld blank' $q$);
select pg_temp.assert_ok('blank: ...and is built',
  $q$ update quotes.quotes set phone = '050', content = pg_temp.body() where customer_name = 'rls ld blank' $q$);
select pg_temp.assert_ok('old quote: one with lines may be a draft again',
  $q$ update quotes.quotes set status = 'draft' where id = pg_temp.ld('F') $q$);
select pg_temp.assert_raises('old quote: ...its lines still closed',
  $q$ update quotes.quotes set content = pg_temp.body() where id = pg_temp.ld('F') $q$, 'מהמבנה הקודם');
select pg_temp.assert_ok('old quote: marked paid by hand, with a note',
  $q$ update quotes.quotes set status = 'paid', notes = 'rls' where id = pg_temp.ld('F') $q$);

-- after signing or payment: the offer is closed, the work around it is not
do $$
declare n text; chg text;
begin
  foreach n in array array['S', 'P'] loop
    foreach chg in array array['customer_name = ''y''', 'contact_person = ''y''', 'phone = ''y''', 'email = ''y''', 'event_type = ''y''', 'event_date = current_date + 77',
                               'guests = ''y''', 'hours = ''y''', 'lead_source_id = (select id from quotes.lead_sources limit 1)', 'content = pg_temp.body(''{"depositPct":10}'')'] loop
      perform pg_temp.assert_raises('closed (' || n || '): ' || chg, format('update quotes.quotes set %s where id = pg_temp.ld(%L)', chg, n), 'הצעה שנחתמה או שולמה');
    end loop;
    perform pg_temp.assert_ok('closed (' || n || '): notes, preparations, archive stay open',
      format('update quotes.quotes set notes = ''y'', prep_checklist = ''[]'', archived = true, customer_name = customer_name where id = pg_temp.ld(%L)', n));
  end loop;
end $$;
select pg_temp.assert_raises('body: a content that is no object',
  $q$ update quotes.quotes set content = '"x"' where customer_name = 'rls ld new' $q$, 'אינו תקין');
select pg_temp.assert_raises('body: ...nor a preparations list that is no list',
  $q$ update quotes.quotes set prep_checklist = '"x"' where customer_name = 'rls ld new' $q$, 'אינו תקין');
select pg_temp.assert_raises('closed: ...nor in the same write that takes the paid status away',
  $q$ update quotes.quotes set status = 'approved', customer_name = 'y' where id = pg_temp.ld('P') $q$, 'הצעה שנחתמה או שולמה');
select pg_temp.assert_ok('closed: an old quote''s paid mark can be taken back',
  $q$ update quotes.quotes set status = 'approved' where id = pg_temp.ld('P') $q$);
select pg_temp.assert_raises('closed: ...and it stays closed',
  $q$ update quotes.quotes set customer_name = 'y', event_date = current_date + 77 where id = pg_temp.ld('P') $q$, 'מהמבנה הקודם');
-- a quote never published: a contract that no longer holds its quote is not signed
select quotes.generate_contract((select id from quotes.quotes where customer_name = 'rls ld new'));
select pg_temp.assert_rows('sign blocker: none for a contract just built',
  $q$ select 1 from quotes.contracts c join quotes.quotes q on q.id = c.quote_id where q.customer_name = 'rls ld new' and quotes.contract_sign_blocker(c.id) is null $q$, 1);
select pg_temp.assert_rows('stale: a contract just built is not',
  $q$ select 1 from quotes.contracts c join quotes.quotes q on q.id = c.quote_id where q.customer_name = 'rls ld new' and quotes.contract_stale(c.id) = false $q$, 1);
update quotes.quotes set content = pg_temp.body('{}', '{"price":900}') where customer_name = 'rls ld new';
select pg_temp.assert_rows('stale: ...it is once the quote changed',
  $q$ select 1 from quotes.contracts c join quotes.quotes q on q.id = c.quote_id where q.customer_name = 'rls ld new' and quotes.contract_stale(c.id) $q$, 1);
select pg_temp.assert_rows('sign blocker: ...the price changed since: refresh it first',
  $q$ select 1 from quotes.contracts c join quotes.quotes q on q.id = c.quote_id where q.customer_name = 'rls ld new' and quotes.contract_sign_blocker(c.id) like '%השתנתה אחרי שההסכם נבנה%' $q$, 1);
select quotes.generate_contract((select id from quotes.quotes where customer_name = 'rls ld new'), 'refresh');
select pg_temp.assert_rows('stale: ...and refreshed, no more',
  $q$ select 1 from quotes.contracts c join quotes.quotes q on q.id = c.quote_id where q.customer_name = 'rls ld new' and quotes.contract_stale(c.id) = false $q$, 1);
select pg_temp.assert_rows('sign blocker: ...refreshed, it can be signed',
  $q$ select 1 from quotes.contracts c join quotes.quotes q on q.id = c.quote_id where q.customer_name = 'rls ld new' and quotes.contract_sign_blocker(c.id) is null $q$, 1);
reset role;
rollback to savepoint quotes_lockdown;

-- =====================================================================
--  QUOTES: ACROSS THE STAGES — what the review of the whole shared quote found
--  where one file meets another (62–73).
-- =====================================================================
savepoint quotes_seams;
select pg_temp.seed_actor();
create function pg_temp.sm(n text) returns uuid language sql stable as $$
  select id from quotes.quotes where quote_number = 'RLS-SM-' || n $$;
create function pg_temp.smtok(n text) returns text language sql stable as $$
  select token from quotes.share_links where quote_id = pg_temp.sm(n) $$;
create function pg_temp.smv(n text) returns jsonb language sql as $$
  delete from quotes.link_rate;
  select quotes.link_view(pg_temp.smtok(n), null) $$;
create function pg_temp.smday(d integer) returns date language sql stable as $$ select quotes.local_today() + d $$;
insert into quotes.quotes (created_by, quote_number, customer_name, event_date, guests, content)
select 'aaaaaaaa-0000-0000-0000-000000000001', 'RLS-SM-' || n, 'rls seams', pg_temp.smday(d), g,
       '{"layout":"verticals","items":[{"id":"s1","vertical":"venue","name":"rls","desc":"","qty":1,"price":100}],"vatRate":0.18,"discountPct":0,"depositPct":30}'
from (values ('A', 2, '40'), ('B', 30, '20'), ('C', 5, '10')) v(n, d, g);
update quotes.settings set sharing_enabled = true, validity_days = 14,
  contract_template = jsonb_set(contract_template, '{facts}', '[{"key":"guestsCap","label":"cap","value":"30","note":""},{"key":"cleaningFee","label":"fee c","value":" ","note":""},{"key":"lateFee","label":"fee l","value":"5","note":""},{"key":"deposit","label":"d","value":"","note":""}]');
update quotes.owner_secrets set owner_signature = '';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select quotes.publish_version(id, 0, ''), quotes.set_share_link(id, 'create') from quotes.quotes where quote_number like 'RLS-SM-%';

-- what a contract will lack, said to whoever reads quotes
select pg_temp.assert_rows('gaps: the fee with no amount, and no signature saved',
  $q$ select 1 where quotes.contract_gaps() = '{"fees":["fee c"],"signature":true}' $q$, 1);
reset role;
update quotes.owner_secrets set owner_signature = 'data:image/png;base64,iVBORw0KGgo=';
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_rows('gaps: ...a saved signature is none',
  $q$ select 1 where (quotes.contract_gaps() ->> 'signature')::boolean is false $q$, 1);
reset role;
select pg_temp.assert_rows('gaps: closed to anon and to the Edge Function',
  $q$ select 1 where has_function_privilege('anon', 'quotes.contract_gaps()', 'execute') or has_function_privilege('service_role', 'quotes.contract_gaps()', 'execute') $q$, 0);

-- a message sent again after a lost answer is one message; another one is another
delete from quotes.link_rate;
select quotes.link_comment(pg_temp.smtok('B'), null, 1, 'general', 'hello', 'dana'), quotes.link_comment(pg_temp.smtok('B'), null, 1, 'general', ' hello ', 'dana');
select pg_temp.assert_rows('comment: sent twice is stored once', $q$ select 1 from quotes.comments where quote_id = pg_temp.sm('B') $q$, 1);
select quotes.link_comment(pg_temp.smtok('B'), null, 1, 'line:s1', 'hello', 'dana'), quotes.link_comment(pg_temp.smtok('B'), null, 1, 'general', 'more', 'dana'),
       quotes.link_comment(pg_temp.smtok('B'), null, 1, 'general', 'hello', 'dana');
select pg_temp.assert_rows('comment: ...elsewhere, or after another, it is its own', $q$ select 1 from quotes.comments where quote_id = pg_temp.sm('B') $q$, 4);

-- a request the new version makes is granted; one it does not make still waits
delete from quotes.link_rate;
select quotes.link_request(pg_temp.smtok('B'), null, 1, 'guests', '25', ''), quotes.link_request(pg_temp.smtok('B'), null, 1, 'hours', '10:00', '12:00'),
       quotes.link_request(pg_temp.smtok('B'), null, 1, 'type', 'party', '');
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
update quotes.quotes set guests = '25', hours = '10:00–12:00' where id = pg_temp.sm('B');
select quotes.publish_version(pg_temp.sm('B'), 1, '');
reset role;
select pg_temp.assert_rows('request: what the version makes waits no more, by whoever published',
  $q$ select 1 from quotes.change_requests where quote_id = pg_temp.sm('B') and status = 'accepted' and field in ('guests', 'hours')
        and decided_by = 'aaaaaaaa-0000-0000-0000-000000000002' $q$, 2);
select pg_temp.assert_rows('request: ...the other does, and the page promises no further change',
  $q$ select 1 where pg_temp.smv('B') -> 'talk' -> 'requests' = '[{"a":"party","b":"","field":"type"}]' and not (pg_temp.smv('B') -> 'talk' ->> 'changed')::boolean $q$, 1);

-- a version whose event's day has passed is approved by nobody; the working copy's day says nothing
update quotes.quotes set event_date = pg_temp.smday(-1) where id = pg_temp.sm('C');
select pg_temp.assert_rows('approve: a past day not published yet closes nothing on the link',
  $q$ select 1 where (pg_temp.smv('C') -> 'agreement' ->> 'canApprove')::boolean $q$, 1);
set local session_replication_role = replica;
update quotes.quote_versions set doc = jsonb_set(doc, '{date}', to_jsonb(pg_temp.smday(-1))) where quote_id = pg_temp.sm('C');
set local session_replication_role = origin;
select pg_temp.assert_rows('approve: an event already past is not approved on the link',
  $q$ select 1 where not (pg_temp.smv('C') -> 'agreement' ->> 'canApprove')::boolean and quotes.link_approve(pg_temp.smtok('C'), null, 1, 'dana') ->> 'error' = 'invalid' $q$, 1);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('approve: ...nor by Lev Yam', $q$ select quotes.approve_version(pg_temp.sm('C'), 1) $q$, 'תאריך האירוע עבר');

-- the guest limit beside the guests
select quotes.approve_version(pg_temp.sm(n), v), quotes.approve_version(pg_temp.sm(n), v, 'phone') from (values ('A', 1), ('B', 2)) x(n, v);
select pg_temp.assert_rows('contract: the guest limit is raised to the quote''s guests, never lowered',
  $q$ select 1 where (select f ->> 'value' from quotes.contracts c, jsonb_array_elements(c.content -> 'facts') f where c.quote_id = pg_temp.sm('A') and f ->> 'key' = 'guestsCap' and f ->> 'src' = 'template') = '40'
        and (select f ->> 'value' from quotes.contracts c, jsonb_array_elements(c.content -> 'facts') f where c.quote_id = pg_temp.sm('B') and f ->> 'key' = 'guestsCap') = '30' $q$, 1);
select pg_temp.assert_rows('board: says both sides approved',
  $q$ select 1 from jsonb_array_elements(quotes.board()) b where b ->> 'id' in (pg_temp.sm('A')::text, pg_temp.sm('B')::text) and (b ->> 'agreed')::boolean $q$, 2);
reset role;
select pg_temp.assert_rows('contract: a guest number that is no number, or a limit in words, changes nothing',
  $q$ select 1 where quotes.contract_template_facts('[{"key":"guestsCap","value":"30"}]', '40-50') -> 0 ->> 'value' = '30'
        and quotes.contract_template_facts('[{"key":"guestsCap","value":"עד 30"}]', '40') -> 0 ->> 'value' = 'עד 30'
        and quotes.contract_template_facts('[{"key":"guestsCap","value":"30"}]', null) -> 0 ->> 'value' = '30'
        and quotes.contract_template_facts('[]', '40') = '[]' $q$, 1);

-- a quote that is off, or in the archive, is not signed on paper
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
insert into storage.objects (bucket_id, name) select 'quotes-docs', pg_temp.sm(n) || '/signed-1766400000000.pdf' from unnest(array['A', 'B']) n;
update quotes.quotes set archived = true where id = pg_temp.sm('B');
select pg_temp.assert_raises('paper: an archived quote is not signed',
  $q$ select quotes.mark_signed_paper(c.id, c.updated_at, c.quote_id || '/signed-1766400000000.pdf', 'dana') from quotes.contracts c where c.quote_id = pg_temp.sm('B') $q$, 'אינה נחתמת');
update quotes.quotes set archived = false, status = 'declined' where id = pg_temp.sm('B');
select pg_temp.assert_rows('paper: ...nor a declined one, and the contract screen says so',
  $q$ select 1 from quotes.contracts c where c.quote_id = pg_temp.sm('B') and quotes.contract_sign_blocker(c.id) like '%אינה נחתמת%' $q$, 1);

-- an event sooner than the week the deposit is given
select pg_temp.assert_ok('plan: a quote two days ahead is signed',
  $q$ select quotes.mark_signed_paper(c.id, c.updated_at, c.quote_id || '/signed-1766400000000.pdf', 'dana') from quotes.contracts c where c.quote_id = pg_temp.sm('A') $q$);
reset role;
select pg_temp.assert_rows('plan: ...its deposit is due by the event''s day, with the balance',
  $q$ select 1 from finance.expected where source_ref in (pg_temp.sm('A') || ':deposit', pg_temp.sm('A') || ':balance') and due_date = pg_temp.smday(2) $q$, 2);
select set_config('levyam.finance_posting', 'on', true);
update finance.expected set due_date = pg_temp.smday(5) where source_ref = pg_temp.sm('A') || ':deposit';
select set_config('levyam.finance_posting', '', true);
alter table quotes.quotes disable trigger user;
update quotes.quotes set event_date = pg_temp.smday(-1) where id = pg_temp.sm('A');
alter table quotes.quotes enable trigger user;
select pg_temp.assert_rows('board: an unpaid deposit is late once the event is over, whatever day it was given',
  $q$ select 1 from quotes.quotes q where q.id = pg_temp.sm('A') and quotes.next_step(q, true) @> '{"step":"deposit","late":true}' $q$, 1);

-- the backfill plans no money for a quote that let go of its date
select pg_temp.sign_by_hand(pg_temp.sm('B'));
select set_config('levyam.finance_posting', 'on', true);
delete from finance.expected where source_ref like pg_temp.sm('B') || ':%';
select set_config('levyam.finance_posting', '', true);
alter table quotes.quotes disable trigger user;
update quotes.quotes set status = 'declined', event_confirmed = true where id = pg_temp.sm('B');
alter table quotes.quotes enable trigger user;
select quotes.backfill_events();
select pg_temp.assert_rows('backfill: a declined quote with a signed contract gets no plan',
  $q$ select 1 from finance.expected where source_ref like pg_temp.sm('B') || ':%' $q$, 0);
alter table quotes.quotes disable trigger user;
update quotes.quotes set status = 'approved' where id = pg_temp.sm('B');
alter table quotes.quotes enable trigger user;
select quotes.backfill_events();
select pg_temp.assert_rows('backfill: ...one that holds its date does',
  $q$ select 1 from finance.expected where source_ref like pg_temp.sm('B') || ':%' and status = 'open' $q$, 2);

-- a correction goes where its entry goes
insert into finance.entries (id, kind, category, amount, payment_method, entry_date, note)
select 'dddddddd-0000-0000-0000-0000000000a1', 'expense', c.key, 100, 'cash', current_date, 'rls seams' from finance.categories c
where c.kind = 'expense' and c.active and c.owned_by_module is null order by c.key limit 1;
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000001');
select finance.post_correction('dddddddd-0000-0000-0000-0000000000a1', 60, 'rls');
reset role;
update finance.entries set event_id = quotes.event_of(pg_temp.sm('B')) where id = 'dddddddd-0000-0000-0000-0000000000a1';
select pg_temp.assert_rows('books: a correction joins the event of the entry it corrects',
  $q$ select 1 from finance.entries where source_ref like 'override:entry:dddddddd-0000-0000-0000-0000000000a1:c%' and amount = -40 and event_id = quotes.event_of(pg_temp.sm('B')) $q$, 1);
rollback to savepoint quotes_seams;

-- =====================================================================
--  UPDATES — what the owner approves: the final participants and price of a
--  signed quote, and a deposit not collected (69_quotes_amendments.sql, ADR 0100)
-- =====================================================================
savepoint quotes_updates;
do $$
declare
  helpers text[] := array['quotes.amendment_stays()', 'quotes.amend_blocker(quotes.quotes,text)', 'quotes.amend_view(jsonb,text,numeric,numeric)',
                          'quotes.amend_lines(jsonb,jsonb)', 'quotes.apply_amendment(quotes.amendments)', 'quotes.waiting_step(jsonb,boolean,boolean)', 'quotes.body_deposit(jsonb)',
                          'quotes.amendment_kept()', 'quotes.amend_mark(quotes.quotes,text)', 'quotes.settings_write()', 'quotes.price_of(quotes.quotes)'];
  doors   text[] := array['quotes.quote_amendments(uuid)', 'quotes.request_amendment(uuid,text,timestamp with time zone,text,text,text,jsonb)',
                          'quotes.decide_amendment(uuid,boolean,text)', 'quotes.withdraw_amendment(uuid)'];
  bad     text;
begin
  select string_agg(r || ' ' || f, ', ') into bad from unnest(helpers) f, unnest(array['anon', 'authenticated', 'service_role']) r
  where has_function_privilege(r, f, 'execute');
  if bad is not null then raise exception 'FAIL: an update helper is executable by a client role: %', bad; end if;
  select string_agg(f, ', ') into bad from unnest(doors) f
  where has_function_privilege('anon', f, 'execute') or has_function_privilege('service_role', f, 'execute')
     or not has_function_privilege('authenticated', f, 'execute');
  if bad is not null then raise exception 'FAIL: an update door is open to anon or the link, or closed to a signed-in user: %', bad; end if;
  select string_agg(p.oid::regprocedure::text, ', ') into bad from pg_proc p
  where p.pronamespace = 'quotes'::regnamespace
    and p.proname in (select split_part(split_part(f, '(', 1), '.', 2) from unnest(doors || helpers) f)
    and p.oid::regprocedure::text <> all (doors || helpers);
  if bad is not null then raise exception 'FAIL: an update function has an overload the matrix does not check: %', bad; end if;
  select string_agg(r || ':' || priv, ', ') into bad
  from unnest(array['anon', 'authenticated', 'service_role']) r, unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE']) priv
  where has_table_privilege(r, 'quotes.amendments', priv);
  if bad is not null then raise exception 'FAIL: the updates table is open to a client role: %', bad; end if;
  if has_column_privilege('authenticated', 'quotes.quotes', 'paid_before', 'update') then
    raise exception 'FAIL: a client can write what an old quote was paid for';
  end if;
  raise notice 'ok: the updates table and its helpers are closed; its doors are a signed-in user''s';
end $$;
select pg_temp.assert_rows('updates: approving is the owner role''s alone',
  $q$ select 1 from core.role_permissions rp join core.roles r on r.id = rp.role_id join core.permissions p on p.id = rp.permission_id
      where p.key = 'quotes.approve_changes' and r.key <> 'owner' $q$, 0);

create function pg_temp.is_step(label text, expected text, n text) returns void language plpgsql as $$
declare got text;
begin
  select concat_ws(' ', s ->> 'stage', s ->> 'who', s ->> 'step') into got
  from quotes.quotes q, quotes.next_step(q, true) s where q.quote_number = 'RLS-AM-' || n;
  if got is distinct from expected then raise exception 'FAIL: %: expected [%], got [%]', label, expected, got; end if;
  raise notice 'ok: %: %', label, expected;
end $$;
create function pg_temp.am(n text) returns uuid language sql stable as $$ select id from quotes.quotes where quote_number = 'RLS-AM-' || n $$;
create function pg_temp.am_booked(n text) returns numeric language sql as $$
  select coalesce(sum(e.amount), 0) from finance.entries e join events.events v on v.id = e.event_id
  where e.kind = 'income' and v.source_module = 'quotes' and v.source_id = pg_temp.am(n)
$$;
create function pg_temp.boss() returns void language sql as $$ select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000001') $$;
-- a request of the final participants and price: the quantity of the first line follows them
create function pg_temp.fin(n text, g text, line jsonb default null, ok text default 'rls whatsapp') returns jsonb language sql as $$
  select quotes.request_amendment(q.id, 'final', q.updated_at, 'rls reason', ok, g,
    jsonb_build_array(coalesce(line, jsonb_build_object('qty', g::integer)), '{}'::jsonb))
  from quotes.quotes q where q.id = pg_temp.am(n) $$;
create function pg_temp.waive(n text, ok text default '') returns jsonb language sql as $$
  select quotes.request_amendment(q.id, 'waive_deposit', q.updated_at, 'rls waived', ok) from quotes.quotes q where q.id = pg_temp.am(n) $$;
create function pg_temp.wait_id(n text) returns uuid language sql security definer as $$
  select id from quotes.amendments where quote_id = pg_temp.am(n) and state = 'pending' $$;
grant execute on function pg_temp.wait_id(text) to authenticated;
create function pg_temp.is_money(label text, n text, expected text) returns void language plpgsql as $$
declare got text;
begin
  select concat_ws(' ', q.status, case when q.closed_at is null then 'open' else 'closed' end, trim_scale(q.final_price), trim_scale(quotes.received(q.id)),
           (select string_agg(split_part(x.source_ref, ':', 2) || '=' || trim_scale(x.amount) || '/' || trim_scale(x.paid_amount) || '/' || x.status, ' ' order by x.source_ref)
            from finance.expected x where x.source_module = 'quotes' and x.source_ref like q.id || ':%'))
  into got from quotes.quotes q where q.id = pg_temp.am(n);
  if got is distinct from expected then raise exception 'FAIL: % — expected "%", got "%"', label, expected, got; end if;
  raise notice 'ok: %', label;
end $$;

-- A and B: signed, 10 people at 10 and a venue at 100 = 200, no VAT, deposit 60. C: still a draft.
insert into quotes.quotes (created_by, quote_number, customer_name, event_date, guests, content)
select 'aaaaaaaa-0000-0000-0000-000000000001', 'RLS-AM-' || n, 'rls updates', quotes.local_today() - 1, '10',
       '{"layout":"verticals","tweaks":{"showVat":false},"vatRate":0.18,"discountPct":0,"depositPct":30,
         "items":[{"id":"f","vertical":"food","name":"rls food","desc":"","qty":10,"price":10},{"id":"v","vertical":"venue","name":"rls venue","desc":"","qty":1,"price":100}]}'
from unnest(array['A', 'B', 'C']) n;
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
update quotes.quotes set status = 'approved' where quote_number in ('RLS-AM-A', 'RLS-AM-B');
select quotes.generate_contract(pg_temp.am('A'), 'create');
select quotes.generate_contract(pg_temp.am('B'), 'create');
reset role;
select pg_temp.sign_by_hand(pg_temp.am('A'), pg_temp.am('B'));
select pg_temp.is_money('updates: a signed quote as it starts', 'A', 'approved open 200 0 balance=140/0/open deposit=60/0/open');
create temp table am_terms as select quote_id, md5(content::text) h from quotes.contracts where quote_id in (pg_temp.am('A'), pg_temp.am('B'));

-- the deposit
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('deposit: no deposit cannot simply be typed',
  $q$ update quotes.quotes set content = jsonb_set(content, '{depositPct}', '0') where id = pg_temp.am('C') $q$, 'באישור בעלים');
select pg_temp.assert_raises('deposit: ...nor something next to nothing',
  $q$ update quotes.quotes set content = jsonb_set(content, '{depositPct}', '0.01') where id = pg_temp.am('C') $q$, 'באישור בעלים');
select pg_temp.assert_raises('deposit: ...nor on a new quote',
  $q$ insert into quotes.quotes (customer_name, content) values ('x', '{"layout":"verticals","items":[],"depositPct":0}') $q$, 'באישור בעלים');
select pg_temp.assert_ok('deposit: a new quote with no lines yet may say 0', $q$ insert into quotes.quotes (customer_name, content) values ('RLS-AM-Z', '{"items":[],"depositPct":0}') $q$);
select pg_temp.assert_raises('deposit: ...and does not keep it once it is built',
  $q$ update quotes.quotes set content = '{"layout":"verticals","items":[],"depositPct":0}' where customer_name = 'RLS-AM-Z' $q$, 'באישור בעלים');
select pg_temp.assert_raises('deposit: ...nor is the default for new quotes a way around',
  $q$ update quotes.settings set quote_defaults = quote_defaults || '{"depositPct":0}' where id $q$, '(quotes.approve_changes)');
select pg_temp.assert_ok('deposit: another default is free', $q$ update quotes.settings set quote_defaults = quote_defaults || '{"depositPct":25}' where id $q$);
select pg_temp.assert_ok('deposit: another percent is free',
  $q$ update quotes.quotes set content = jsonb_set(content, '{depositPct}', '20') where id = pg_temp.am('C') $q$);
select pg_temp.assert_ok('deposit: a manager asks to waive it', $q$ select pg_temp.waive('C') $q$);
select pg_temp.assert_rows('deposit: ...and nothing changed yet', $q$ select 1 from quotes.quotes where id = pg_temp.am('C') and deposit_pct = 20 $q$, 1);
select pg_temp.assert_raises('updates: one request waits at a time', $q$ select pg_temp.waive('C') $q$, 'כבר יש בקשה');
select pg_temp.assert_raises('updates: a manager cannot approve', $q$ select quotes.decide_amendment(pg_temp.wait_id('C'), true) $q$, '(quotes.approve_changes)');
select pg_temp.assert_raises('updates: ...nor decline', $q$ select quotes.decide_amendment(pg_temp.wait_id('C'), false) $q$, '(quotes.approve_changes)');
-- the quote moved while the request waited
savepoint amx;
update quotes.quotes set content = jsonb_set(content, '{items,0,price}', '5000') where id = pg_temp.am('C');
select pg_temp.boss();
select pg_temp.assert_raises('deposit: a waiver of another price is not approved', $q$ select quotes.decide_amendment(pg_temp.wait_id('C'), true) $q$, 'השתנתה מאז הבקשה');
select pg_temp.assert_ok('updates: the owner may take back what a manager asked', $q$ select quotes.withdraw_amendment(pg_temp.wait_id('C')) $q$);
rollback to savepoint amx;
select pg_temp.assert_rows('board: whoever asked waits for the owner', $q$ select 1 where quotes.board(pg_temp.am('C')) -> 0 @> '{"who":"later","step":"change_waits"}' $q$, 1);
select pg_temp.boss();
select pg_temp.assert_rows('board: ...and for the owner it is the next thing to do', $q$ select 1 where quotes.board(pg_temp.am('C')) -> 0 @> '{"who":"us","step":"approve_change"}' $q$, 1);
select pg_temp.assert_ok('deposit: the owner approves', $q$ select quotes.decide_amendment(pg_temp.wait_id('C'), true) $q$);
select pg_temp.assert_rows('deposit: ...and there is none', $q$ select 1 from quotes.quotes where id = pg_temp.am('C') and deposit_pct = 0 and final_price = 200 $q$, 1);
select pg_temp.assert_raises('deposit: a screen from before the waiver does not bring it back with a line',
  $q$ update quotes.quotes set content = jsonb_set(jsonb_set(content, '{depositPct}', '30'), '{items,0,qty}', '11') where id = pg_temp.am('C') $q$, 'המקדמה בוטלה');
savepoint amy;
select pg_temp.assert_ok('deposit: ...by itself it comes back', $q$ update quotes.quotes set content = jsonb_set(content, '{depositPct}', '30') where id = pg_temp.am('C') $q$);
rollback to savepoint amy;
select pg_temp.assert_raises('updates: a quote with an approved one is not deleted', $q$ delete from quotes.quotes where id = pg_temp.am('C') $q$, 'לארכיון');
select pg_temp.assert_raises('deposit: ...none is left to waive', $q$ select pg_temp.waive('C') $q$, 'אין מקדמה');
select pg_temp.assert_raises('final: before the signing the quote itself is changed', $q$ select pg_temp.fin('C', '12') $q$, 'לפני החתימה');
reset role;
-- the id is read before the change of user: hidden rows would make these pass on nothing
select set_config('rls.am', pg_temp.am('A')::text, true);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000003');
select pg_temp.assert_raises('updates: without quotes.manage nothing is asked',
  $q$ select quotes.request_amendment(current_setting('rls.am')::uuid, 'waive_deposit', now(), 'x') $q$, '(quotes.manage)');
select pg_temp.assert_raises('updates: ...nor read', $q$ select quotes.quote_amendments(current_setting('rls.am')::uuid) $q$, '(quotes.view)');
select pg_temp.assert_raises('updates: ...nor decided', $q$ select quotes.decide_amendment(gen_random_uuid(), true) $q$, '(quotes.approve_changes)');
select pg_temp.assert_raises('updates: ...nor taken back', $q$ select quotes.withdraw_amendment(gen_random_uuid()) $q$, '(quotes.manage)');
select pg_temp.assert_denied('updates: the table is not read directly', $q$ select 1 from quotes.amendments $q$);
reset role;

savepoint am;
select pg_temp.boss();
select pg_temp.assert_raises('deposit: after the signing, how the customer agreed is required', $q$ select pg_temp.waive('A') $q$, 'איך הלקוח הסכים');
select pg_temp.assert_ok('deposit: waived after the signing, by the owner at once', $q$ select pg_temp.waive('A', 'rls phone') $q$);
reset role;
select pg_temp.is_money('deposit: ...the whole amount is one payment at the end', 'A', 'approved open 200 0 balance=200/0/open deposit=60/0/cancelled');
select set_config('rls.day', quotes.local_today()::text, true);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_ok('deposit: ...recorded with no deposit before it',
  $q$ select quotes.record_payment(pg_temp.am('A'), 'balance', 200, current_setting('rls.day')::date, 'bank') $q$);
reset role;
select pg_temp.is_money('deposit: ...and the quote is paid', 'A', 'paid open 200 200 balance=200/200/fulfilled deposit=60/0/cancelled');
rollback to savepoint am;

-- the final price: what is refused
select set_config('rls.day', quotes.local_today()::text, true);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('final: a signed quote is still not written directly',
  $q$ update quotes.quotes set guests = '12' where id = pg_temp.am('A') $q$, 'שינוי הוא הצעה חדשה');
select pg_temp.assert_raises('final: how the customer agreed is required', $q$ select pg_temp.fin('A', '12', null, ' ') $q$, 'איך הלקוח הסכים');
select pg_temp.assert_raises('final: nothing changed, nothing asked', $q$ select pg_temp.fin('A', '10') $q$, 'לא השתנה דבר');
select pg_temp.assert_raises('final: participants are a number', $q$ select pg_temp.fin('A', '0') $q$, 'מספר שלם');
select pg_temp.assert_raises('final: a price under zero', $q$ select pg_temp.fin('A', '10', '{"price":-5}') $q$, 'מתחת לאפס');
select pg_temp.assert_raises('final: a price past what a quote can hold', $q$ select pg_temp.fin('A', '10', '{"price":9999999,"qty":9999999}') $q$, 'גבוה מדי');
select pg_temp.assert_raises('final: a discount above the line', $q$ select pg_temp.fin('A', '10', '{"disc":{"kind":"amount","value":101}}') $q$, 'הנחה על שורה');
select pg_temp.assert_raises('final: a line''s name is not up for change', $q$ select pg_temp.fin('A', '10', '{"name":"x"}') $q$, 'אינן השורות');
select pg_temp.assert_raises('final: a screen that read an older quote',
  $q$ select quotes.request_amendment(pg_temp.am('A'), 'final', '2020-01-01', 'x', 'x', '12', '[{},{}]') $q$, 'השתנתה בינתיים');
-- asked, taken back, asked, declined: the quote stands
select pg_temp.assert_ok('final: a manager asks for 15', $q$ select pg_temp.fin('A', '15') $q$);
select pg_temp.assert_ok('final: ...takes it back', $q$ select quotes.withdraw_amendment(pg_temp.wait_id('A')) $q$);
select pg_temp.assert_ok('final: ...asks again', $q$ select pg_temp.fin('A', '15') $q$);
reset role;
select pg_temp.is_money('final: a waiting request moves nothing', 'A', 'approved open 200 0 balance=140/0/open deposit=60/0/open');
savepoint am2;
select pg_temp.boss();
select pg_temp.assert_ok('final: the owner declines, with a note', $q$ select quotes.decide_amendment(pg_temp.wait_id('A'), false, 'rls no') $q$);
reset role;
select pg_temp.is_money('final: ...and the quote stands', 'A', 'approved open 200 0 balance=140/0/open deposit=60/0/open');
select pg_temp.assert_raises('updates: what was decided does not change, whoever writes',
  $q$ update quotes.amendments set reason = 'x' where quote_id = pg_temp.am('A') and state = 'declined' $q$, 'אינה משתנה');
rollback to savepoint am2;
-- approved before any payment
select pg_temp.boss();
select pg_temp.assert_ok('final: the owner approves 15', $q$ select quotes.decide_amendment(pg_temp.wait_id('A'), true) $q$);
reset role;
select pg_temp.is_money('final: ...the plan follows the new total', 'A', 'approved open 250 0 balance=175/0/open deposit=75/0/open');
select pg_temp.assert_rows('final: ...the signed contract does not', $q$ select 1 from quotes.contracts c join am_terms t using (quote_id) where md5(c.content::text) = t.h $q$, 2);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select quotes.record_payment(pg_temp.am('A'), 'deposit', 75, current_setting('rls.day')::date, 'bank');
select pg_temp.assert_raises('deposit: a recorded one is not waived', $q$ select pg_temp.waive('A') $q$, 'כבר נרשם תשלום');
select pg_temp.boss();
select pg_temp.fin('A', '20');
reset role;
select pg_temp.is_money('final: after the deposit, the balance alone moves', 'A', 'approved open 300 75 balance=225/0/open deposit=75/75/fulfilled');
select pg_temp.assert_rows('money: ...and the answer says it was updated', $q$ select 1 where quotes.money(pg_temp.am('A')) -> 'updated' = 'true' and quotes.money(pg_temp.am('B')) -> 'updated' = 'false' $q$, 1);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('extra: there is none while the balance is open',
  $q$ select quotes.record_payment(pg_temp.am('A'), 'extra', 225, current_setting('rls.day')::date, 'bank') $q$, 'אין תוספת');
select quotes.record_payment(pg_temp.am('A'), 'balance', 225, current_setting('rls.day')::date, 'bank');
select quotes.set_closed(pg_temp.am('A'), true);
reset role;
select pg_temp.is_money('final: paid and closed', 'A', 'paid closed 300 300 balance=225/225/fulfilled deposit=75/75/fulfilled');

-- after closing: the same price, more, less
savepoint am3;
select pg_temp.boss();
select pg_temp.fin('A', '21', '{"qty":20}');
reset role;
select pg_temp.is_money('closed: only the participants changed, it stays closed', 'A', 'paid closed 300 300 balance=225/225/fulfilled deposit=75/75/fulfilled');
rollback to savepoint am3;
select pg_temp.boss();
select pg_temp.fin('A', '25');
reset role;
select pg_temp.is_money('closed: a higher price opens it, with an extra charge', 'A', 'approved open 350 300 balance=225/225/fulfilled deposit=75/75/fulfilled extra=50/0/open');
select pg_temp.is_step('...which is the next step', 'deposit us extra', 'A');
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('extra: only in full', $q$ select quotes.record_payment(pg_temp.am('A'), 'extra', 49, current_setting('rls.day')::date, 'bank') $q$, 'במלואה');
select pg_temp.assert_raises('extra: finance''s own screen cannot record it',
  $q$ select finance.record_payment((select id from finance.expected where source_ref = pg_temp.am('A') || ':extra')) $q$, 'נרשם במסך ההצעה');
select quotes.record_payment(pg_temp.am('A'), 'extra', 50, current_setting('rls.day')::date, 'cash');
reset role;
select pg_temp.is_money('extra: recorded, the quote is paid again', 'A', 'paid open 350 350 balance=225/225/fulfilled deposit=75/75/fulfilled extra=50/50/fulfilled');
select pg_temp.assert_num('extra: ...and the books hold it all', pg_temp.am_booked('A'), 350);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('extra: the balance under it is not taken back first', $q$ select quotes.void_payment((select (p ->> 'id')::uuid
  from jsonb_array_elements(quotes.quote_money(pg_temp.am('A')) -> 'payments') p where p ->> 'kind' = 'balance')) $q$, 'בטלו קודם');
savepoint am4;
select quotes.void_payment((select (p ->> 'id')::uuid from jsonb_array_elements(quotes.quote_money(pg_temp.am('A')) -> 'payments') p where p ->> 'kind' = 'extra'));
reset role;
select pg_temp.is_money('extra: taken back, it waits again', 'A', 'approved open 350 300 balance=225/225/fulfilled deposit=75/75/fulfilled extra=50/0/open');
select pg_temp.assert_num('extra: ...and left the books', pg_temp.am_booked('A'), 300);
rollback to savepoint am4;
reset role;
-- a second extra on top of the first
savepoint am5;
select pg_temp.boss();
select pg_temp.fin('A', '30');
select quotes.record_payment(pg_temp.am('A'), 'extra', 50, current_setting('rls.day')::date, 'cash');
reset role;
select pg_temp.is_money('extra: a second one adds to the first', 'A', 'paid open 400 400 balance=225/225/fulfilled deposit=75/75/fulfilled extra=100/100/fulfilled');
rollback to savepoint am5;
-- less than what came in
select pg_temp.boss();
select quotes.set_closed(pg_temp.am('A'), true);
select pg_temp.fin('A', '5', '{"qty":5,"disc":{"kind":"pct","value":50}}');
reset role;
select pg_temp.is_money('closed: a lower price opens it, with a refund to give', 'A', 'paid open 125 350 balance=225/225/fulfilled deposit=75/75/fulfilled extra=50/50/fulfilled');
select pg_temp.is_step('...which is the next step', 'paid us refund', 'A');
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('refund: not closed before it', $q$ select quotes.set_closed(pg_temp.am('A'), true) $q$, 'רשמו את ההחזר');
select pg_temp.assert_raises('refund: only all of it', $q$ select quotes.record_payment(pg_temp.am('A'), 'refund', 224, current_setting('rls.day')::date, 'bank') $q$, 'ונרשם במלואו');
select quotes.record_payment(pg_temp.am('A'), 'refund', 225, current_setting('rls.day')::date, 'bank', 'rls ref');
select pg_temp.assert_raises('refund: not twice', $q$ select quotes.record_payment(pg_temp.am('A'), 'refund', 225, current_setting('rls.day')::date, 'bank') $q$, 'אין החזר');
reset role;
select pg_temp.assert_num('refund: the books hold what stayed', pg_temp.am_booked('A'), 125);
savepoint am6;
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select quotes.void_payment((select (p ->> 'id')::uuid from jsonb_array_elements(quotes.quote_money(pg_temp.am('A')) -> 'payments') p where p ->> 'kind' = 'refund'));
reset role;
select pg_temp.is_money('refund: taken back, the quote is still paid', 'A', 'paid open 125 350 balance=225/225/fulfilled deposit=75/75/fulfilled extra=50/50/fulfilled');
select pg_temp.assert_num('refund: ...and the books hold it all again', pg_temp.am_booked('A'), 350);
rollback to savepoint am6;
-- the refund taken back after the price rose again: still paid, and what is over is given back again
savepoint am7;
select pg_temp.boss();
select pg_temp.fin('A', '10', '{"qty":10,"disc":{"kind":"pct","value":50}}');
select quotes.void_payment((select (p ->> 'id')::uuid from jsonb_array_elements(quotes.quote_money(pg_temp.am('A')) -> 'payments') p where p ->> 'kind' = 'refund'));
reset role;
select pg_temp.is_money('refund: taken back after a rise, the quote is paid', 'A', 'paid open 150 350 balance=225/225/fulfilled deposit=75/75/fulfilled extra=50/50/fulfilled');
select pg_temp.is_step('...with the refund to give', 'paid us refund', 'A');
select pg_temp.boss();
select quotes.record_payment(pg_temp.am('A'), 'refund', 200, current_setting('rls.day')::date, 'bank');
reset role;
rollback to savepoint am7;
savepoint am8;
select pg_temp.boss();
select quotes.request_amendment(q.id, 'final', q.updated_at, 'x', 'x', '10', '[{"price":0},{"price":0}]') from quotes.quotes q where q.id = pg_temp.am('A');
select pg_temp.assert_raises('refund: a quote that came down to nothing is not declined before it',
  $q$ update quotes.quotes set status = 'declined' where id = pg_temp.am('A') $q$, 'כל התשלום התקבל');
select quotes.record_payment(pg_temp.am('A'), 'refund', 125, current_setting('rls.day')::date, 'bank');
reset role;
select pg_temp.assert_num('refund: ...and nothing is left in the books', pg_temp.am_booked('A'), 0);
rollback to savepoint am8;
-- declined while part was missing, a refund taken back, agreed again: it is paid, with money to give back
savepoint am10;
select pg_temp.boss();
select pg_temp.fin('A', '10', '{"qty":10}');
update quotes.quotes set status = 'declined' where id = pg_temp.am('A');
select quotes.void_payment((select (p ->> 'id')::uuid from jsonb_array_elements(quotes.quote_money(pg_temp.am('A')) -> 'payments') p where p ->> 'kind' = 'refund'));
update quotes.quotes set status = 'approved' where id = pg_temp.am('A');
reset role;
select pg_temp.is_step('declined: agreed again with all of it received, it is paid', 'paid us refund', 'A');
rollback to savepoint am10;
-- the extra taken back while money is due back: its row is not fulfilled any more
savepoint am9;
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select quotes.void_payment((select (p ->> 'id')::uuid from jsonb_array_elements(quotes.quote_money(pg_temp.am('A')) -> 'payments') p where p ->> 'kind' = 'refund'));
select quotes.void_payment((select (p ->> 'id')::uuid from jsonb_array_elements(quotes.quote_money(pg_temp.am('A')) -> 'payments') p where p ->> 'kind' = 'extra'));
reset role;
select pg_temp.is_money('extra: taken back while a refund is due, nothing says it was paid', 'A', 'paid open 125 300 balance=225/225/fulfilled deposit=75/75/fulfilled extra=50/0/cancelled');
rollback to savepoint am9;
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_ok('refund: then it is closed', $q$ select quotes.set_closed(pg_temp.am('A'), true) $q$);
reset role;

-- a price that comes down to the deposit already paid
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select quotes.record_payment(pg_temp.am('B'), 'deposit', 60, current_setting('rls.day')::date, 'bank');
select pg_temp.boss();
select quotes.request_amendment(q.id, 'final', q.updated_at, 'x', 'x', '10', '[{"price":0},{"price":60}]') from quotes.quotes q where q.id = pg_temp.am('B');
reset role;
select pg_temp.is_money('final: down to what was received, it is paid', 'B', 'paid open 60 60 balance=140/0/cancelled deposit=60/60/fulfilled');

-- an old quote, paid by hand: only the difference is ever posted
insert into quotes.quotes (created_by, quote_number, customer_name, event_date, guests, status, content, closed_at)
select 'aaaaaaaa-0000-0000-0000-000000000001', 'RLS-AM-' || n, 'rls old', quotes.local_today() - 30, '10', st,
       '{"items":[{"desc":"rls food","qty":"10","price":"10"},{"desc":"rls venue","qty":"1","price":"100 ליום"}],"tweaks":{"showVat":false}}', case st when 'paid' then now() end
from (values ('OP', 'paid'), ('OD', 'draft'), ('OX', 'declined')) t(n, st);
select pg_temp.boss();
select pg_temp.assert_raises('old: a declined one is not updated', $q$ select pg_temp.fin('OX', '12') $q$, 'אינה פעילה');
select pg_temp.assert_ok('old: a draft is, without a customer to have agreed', $q$ select pg_temp.fin('OD', '12', null, '') $q$);
select pg_temp.assert_ok('old: ...and its deposit is waived', $q$ select pg_temp.waive('OD') $q$);
select pg_temp.fin('OP', '12');
reset role;
select pg_temp.is_money('old: the draft has its new price, and no plan', 'OD', 'draft open 220 0');
select pg_temp.assert_rows('old: ...a line that was not touched keeps its words', $q$ select 1 from quotes.quotes where id = pg_temp.am('OD') and content -> 'items' -> 1 ->> 'price' = '100 ליום' and deposit_pct = 0 $q$, 1);
select pg_temp.is_money('old: paid by hand, only the difference is to come', 'OP', 'approved open 220 200 extra=20/0/open');
select pg_temp.is_step('...as its next step', 'agreed us extra', 'OP');
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000002');
select pg_temp.assert_raises('old: ...and it is no longer marked paid by hand', $q$ update quotes.quotes set status = 'paid' where id = pg_temp.am('OP') $q$, 'כשכל הסכום נרשם');
select pg_temp.assert_raises('old: ...nor paid as if it had a balance', $q$ select quotes.record_payment(pg_temp.am('OP'), 'balance', 20, current_setting('rls.day')::date, 'bank') $q$, 'payment kind');
select quotes.record_payment(pg_temp.am('OP'), 'extra', 20, current_setting('rls.day')::date, 'bank');
reset role;
select pg_temp.is_money('old: recorded, it is paid', 'OP', 'paid open 220 220 extra=20/20/fulfilled');
select pg_temp.assert_num('old: ...and the books got the difference alone', pg_temp.am_booked('OP'), 20);
select pg_temp.boss();
select pg_temp.fin('OP', '8');
select quotes.record_payment(pg_temp.am('OP'), 'refund', 40, current_setting('rls.day')::date, 'bank');
reset role;
select pg_temp.is_money('old: a refund, down to under the first price', 'OP', 'paid open 180 180 extra=20/20/fulfilled');
select pg_temp.assert_num('old: ...taken off the books', pg_temp.am_booked('OP'), -20);
select pg_temp.boss();
select pg_temp.fin('OP', '9');
select pg_temp.assert_raises('old: ...and with money to come it is not put back to waiting',
  $q$ update quotes.quotes set status = 'sent' where id = pg_temp.am('OP') $q$, 'שולמה ועודכנה');
reset role;
-- an old quote with a plan finance cancelled, and one whose price is not the sum of its lines
insert into quotes.quotes (created_by, quote_number, customer_name, event_date, guests, status, content)
select 'aaaaaaaa-0000-0000-0000-000000000001', 'RLS-AM-' || n, 'rls old', quotes.local_today() - 30, '10', st,
       '{"items":[{"desc":"rls food","qty":"10","price":"10"},{"desc":"rls venue","qty":"1","price":"100"}],"tweaks":{"showVat":false}}'
from (values ('OF', 'approved'), ('OS', 'paid'), ('ON', 'paid')) t(n, st);
select set_config('levyam.finance_posting', 'on', true);
insert into finance.expected (direction, category, amount, status, reason, source_module, source_ref)
select 'in', 'events', 100, 'cancelled', k, 'quotes', pg_temp.am('OF') || ':' || k from unnest(array['deposit', 'balance']) k
on conflict (source_module, source_ref) where source_module is not null do update set status = 'cancelled';
select set_config('levyam.finance_posting', '', true);
set local session_replication_role = replica;
update quotes.quotes set final_price = 199 where id = pg_temp.am('OS');
update quotes.quotes set final_price = null where id = pg_temp.am('ON');
set local session_replication_role = origin;
select pg_temp.boss();
select pg_temp.fin('OF', '12');
select pg_temp.fin('OS', '12', '{}');
select pg_temp.fin('ON', '12', '{"qty":11}');
reset role;
select pg_temp.assert_rows('old: a plan finance cancelled is not opened again',
  $q$ select 1 from finance.expected where source_ref like pg_temp.am('OF') || ':%' and status <> 'cancelled' $q$, 0);
select pg_temp.assert_rows('old: participants alone leave its price, and the record says so',
  $q$ select 1 from quotes.quotes q join quotes.amendments a on a.quote_id = q.id
      where q.id = pg_temp.am('OS') and q.final_price = 199 and q.paid_before is null and q.guests = '12' and a.after -> 'total' = '199' $q$, 1);
select pg_temp.is_money('old: one with no stored price was paid what its lines came to', 'ON', 'approved open 210 200 extra=10/0/open');
-- a deposit given back whole, and a price again after it: the balance is asked for, not the deposit twice
select pg_temp.boss();
select quotes.request_amendment(q.id, 'final', q.updated_at, 'x', 'x', '10', '[{"price":0},{"price":0}]') from quotes.quotes q where q.id = pg_temp.am('B');
select quotes.record_payment(pg_temp.am('B'), 'refund', 60, current_setting('rls.day')::date, 'bank');
select quotes.request_amendment(q.id, 'final', q.updated_at, 'x', 'x', '10', '[{"price":0},{"price":100}]') from quotes.quotes q where q.id = pg_temp.am('B');
reset role;
select pg_temp.is_step('deposit: given back whole, it is not asked for again', 'signed us balance', 'B');
select pg_temp.assert_rows('deposit: ...the balance is all of the price', $q$ select 1 from quotes.quotes q, quotes.next_step(q, true) s where q.id = pg_temp.am('B') and (s ->> 'amount')::numeric = 100 $q$, 1);
rollback to savepoint quotes_updates;

-- =====================================================================
--  USER LIFECYCLE — delete & deactivate (plans/users-delete-deactivate.md)
--  Runs LAST on purpose: it strips every other users.manage grant in-tx
--  to stage a true "last admin" state, which would poison earlier sections.
-- =====================================================================
reset role;
select pg_temp.assert_rows('users.delete permission is seeded',
  $q$ select 1 from core.permissions where key = 'users.delete' $q$, 1);
select pg_temp.assert_rows('users.delete is granted to owner ONLY',
  $q$ select 1 from core.role_permissions rp
      join core.roles r on r.id = rp.role_id
      join core.permissions p on p.id = rp.permission_id
      where p.key = 'users.delete' and r.key <> 'owner' $q$, 0);
-- users.password (set/reset another user's password) — same owner-only posture
select pg_temp.assert_rows('users.password permission is seeded',
  $q$ select 1 from core.permissions where key = 'users.password' $q$, 1);
select pg_temp.assert_rows('users.password is granted to owner ONLY',
  $q$ select 1 from core.role_permissions rp
      join core.roles r on r.id = rp.role_id
      join core.permissions p on p.id = rp.permission_id
      where p.key = 'users.password' and r.key <> 'owner' $q$, 0);

-- the admin-user-ops helpers are service-side only — even an owner's client
-- JWT must not be able to probe arbitrary users or forge audit rows
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000001');
select pg_temp.assert_denied('owner (client JWT) cannot call users_manage_survives_without',
  $q$ select core.users_manage_survives_without('aaaaaaaa-0000-0000-0000-000000000004') $q$);
select pg_temp.assert_denied('owner (client JWT) cannot call admin_audit_user_event',
  $q$ select core.admin_audit_user_event('aaaaaaaa-0000-0000-0000-000000000001',
        'user.delete', '{}'::jsonb) $q$);
-- the self-grant-owner hole (found + closed 2026-07-16): the service-role-only
-- definer functions must be unreachable from a client JWT — `revoke from
-- authenticated` was a no-op while PUBLIC kept the default execute grant. Test
-- as the no-role user (any authenticated user was the actual exposure).
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000005');
select pg_temp.assert_denied('no-role user cannot call admin_assign_role (no PUBLIC execute → no self-grant owner)',
  $q$ select core.admin_assign_role('aaaaaaaa-0000-0000-0000-000000000005',
        (select id from core.roles where key='owner'),
        'aaaaaaaa-0000-0000-0000-000000000005') $q$);
select pg_temp.assert_denied('no-role user cannot call has_permission_for (no PUBLIC execute)',
  $q$ select core.has_permission_for('aaaaaaaa-0000-0000-0000-000000000001','users.manage') $q$);

reset role;
-- the lifecycle audit writer (as the Edge Function would call it, service-side)
select pg_temp.assert_ok('admin_audit_user_event accepts a lifecycle event',
  $q$ select core.admin_audit_user_event('aaaaaaaa-0000-0000-0000-000000000001',
        'user.deactivate', '{"user_id":"rls-test"}'::jsonb) $q$);
select pg_temp.assert_rows('the lifecycle audit row landed with the real actor',
  $q$ select 1 from core.audit_log
      where action = 'user.deactivate' and table_name = 'auth.users'
        and actor = 'aaaaaaaa-0000-0000-0000-000000000001'
        and row_data->>'user_id' = 'rls-test' $q$, 1);

-- Stage "the no-role test user is the last ACTIVE admin": grant it owner,
-- lift its ban (in-tx only; its random password + unconfirmed email keep it
-- inert regardless), then strip every OTHER users.manage-granting assignment.
-- The statement-level guard passes because one holder survives.
insert into core.user_roles (user_id, role_id)
select 'aaaaaaaa-0000-0000-0000-000000000005', r.id from core.roles r where r.key = 'owner';
update auth.users set banned_until = null
where id = 'aaaaaaaa-0000-0000-0000-000000000005';
delete from core.user_roles ur
using core.role_permissions rp, core.permissions p
where rp.role_id = ur.role_id and p.id = rp.permission_id
  and p.key = 'users.manage'
  and ur.user_id <> 'aaaaaaaa-0000-0000-0000-000000000005';

-- survives-check semantics: banned holders don't count as survivors (every
-- other test user is banned-forever, real grants are stripped above)
select pg_temp.assert_rows('users_manage_survives_without(a non-admin) is true',
  $q$ select 1 where core.users_manage_survives_without('aaaaaaaa-0000-0000-0000-000000000004') $q$, 1);
select pg_temp.assert_rows('users_manage_survives_without(the last active admin) is false',
  $q$ select 1 where core.users_manage_survives_without('aaaaaaaa-0000-0000-0000-000000000005') $q$, 0);

-- THE cascade hole (closed 2026-07-16): statement triggers don't fire on FK
-- cascades, so only the row-level twin can catch a hard delete of the last
-- admin's auth account — this is exactly the admin-user-ops delete path
select pg_temp.assert_raises('deleting the last admin AUTH USER trips the row-level guard (cascade)',
  $q$ delete from auth.users where id = 'aaaaaaaa-0000-0000-0000-000000000005' $q$,
  'users.manage');
-- ...while deleting a record-less NON-admin account (the invite-cleanup path)
-- sails through the same trigger
select pg_temp.assert_ok('deleting a record-less non-admin auth user succeeds',
  $q$ delete from auth.users where id = 'aaaaaaaa-0000-0000-0000-000000000004' $q$);

-- Done — discard everything (test users, seeds, edits).
reset role;
-- ---------------------------------------------------------------------
--  Auto re-post (48_pos_day_lifecycle) — functional, as postgres. A booked
--  day whose money changes afterward must self-correct in finance, including
--  a REDUCING change (the negative-delta path that a leftover finance
--  constraint used to block — see 21_finance_spine.sql). Uses a far-future
--  date so it can't collide with real postings; the whole tx rolls back.
-- ---------------------------------------------------------------------
reset role;
-- re-assert a valid actor: intervening become()/user-delete tests changed the
-- claim, and these postings' corrections need a non-null, still-existing created_by.
select pg_temp.seed_actor();
insert into pos.pos_expenses (business_date, kind, amount, note) values ('2099-01-01', 'food', 100, 'ar-test');
select pos.post_day('2099-01-01'::date);  -- manual first post (as postgres)
select pg_temp.assert_num('auto-repost: books hold the food total after the first post',
  (select coalesce(sum(amount), 0) from finance.entries where source_ref like 'pos:2099-01-01:food%'), 100);
insert into pos.pos_expenses (business_date, kind, amount, note) values ('2099-01-01', 'food', 50, 'ar-test2');
select pg_temp.assert_num('auto-repost: ADDING an expense to a booked day auto-corrects the books',
  (select coalesce(sum(amount), 0) from finance.entries where source_ref like 'pos:2099-01-01:food%'), 150);
delete from pos.pos_expenses where note = 'ar-test' and business_date = '2099-01-01';
select pg_temp.assert_num('auto-repost: DELETING an expense posts a negative correction (was constraint-blocked)',
  (select coalesce(sum(amount), 0) from finance.entries where source_ref like 'pos:2099-01-01:food%'), 50);

-- ---------------------------------------------------------------------
--  Legacy-day revenue preservation (47 post_day two-source fix). A bill
--  closed BEFORE split-payments shipped has no pos_payments rows — its
--  money lives only on the bill. post_day must still book that revenue
--  (net of tip) from the bill, and re-posting after an expense change must
--  NOT wipe it (the bug: revenue recomputed from empty pos_payments → 0,
--  a giant negative correction). grand 200, cash 120 + card 130 = 250 =
--  grand + tip(50). Old grammar: card=least(130,200)=130, cash=200-130=70.
-- ---------------------------------------------------------------------
insert into pos.pos_bills (id, table_num, status, paid_at, grand_total, cash_paid, card_paid, tip)
values ('rls-legacy-day', 993, 'paid', '2099-03-03 12:00+02', 200, 120, 130, 50);
select pos.post_day('2099-03-03'::date);
select pg_temp.assert_num('legacy-day: revenue booked from the bill (cash leg, net of tip)',
  (select coalesce(sum(amount), 0) from finance.entries where source_ref like 'pos:2099-03-03:cash%'), 70);
select pg_temp.assert_num('legacy-day: revenue booked from the bill (card leg, net of tip)',
  (select coalesce(sum(amount), 0) from finance.entries where source_ref like 'pos:2099-03-03:card%'), 130);
-- an expense edit fires auto-repost; revenue must survive it, not zero out
insert into pos.pos_expenses (business_date, kind, amount, note) values ('2099-03-03', 'food', 40, 'legacy-day-exp');
select pg_temp.assert_num('legacy-day: revenue PRESERVED after auto-repost (was wiped to 0)',
  (select coalesce(sum(amount), 0) from finance.entries where source_ref like 'pos:2099-03-03:cash%'), 70);
select pg_temp.assert_num('legacy-day: card revenue PRESERVED after auto-repost',
  (select coalesce(sum(amount), 0) from finance.entries where source_ref like 'pos:2099-03-03:card%'), 130);
select pg_temp.assert_num('legacy-day: the new expense DID post to food',
  (select coalesce(sum(amount), 0) from finance.entries where source_ref like 'pos:2099-03-03:food%'), 40);

-- ---------------------------------------------------------------------
--  55_finance_reconciliation: the drift report must actually DETECT, not just
--  return well-formed JSON. A day with real money and no posting is the exact
--  production failure this initiative exists for (July 2026, found by hand).
-- ---------------------------------------------------------------------
-- Reads finance.reconciliation_items() (the internal row source) rather than
-- finance.reconciliation(): this phase runs as postgres, LATE in the
-- transaction, after the user-lifecycle section has stripped role grants — so a
-- has_permission-gated wrapper would fail for reasons unrelated to detection.
-- The gate itself is asserted in the staff/manager phases above.
select pg_temp.seed_actor();
-- Year-2000 dates, not the 2099 the rest of the suite uses: check 1 only reports
-- a day that is actually OVER (`e.d < today`), so a future-dated fixture would
-- make every assertion below pass for the wrong reason. Still unmistakably
-- synthetic, and every assertion filters on business_date, so widening p_since
-- to reach them isolates nothing less than a narrow future window did.
insert into pos.pos_bills (id, table_num, status, paid_at, grand_total, cash_paid, card_paid, tip)
values ('rls-unposted-day', 994, 'paid', '2000-05-05 12:00+02', 500, 200, 300, 0);
select pg_temp.assert_rows('recon: an UNPOSTED day with money is reported',
  $q$ select 1 from finance.reconciliation_items('2000-01-01') r
      where r.item->>'type' = 'unposted_day' and r.item->>'business_date' = '2000-05-05' $q$, 1);
select pg_temp.assert_num('recon: it reports the day''s full revenue',
  (select (r.item->>'revenue')::numeric from finance.reconciliation_items('2000-01-01') r
   where r.item->>'type' = 'unposted_day' and r.item->>'business_date' = '2000-05-05'), 500);
-- posting it must make the item disappear — the alert clears because the
-- problem is gone, never because someone dismissed it
select pos.post_day('2000-05-05'::date);
select pg_temp.assert_rows('recon: posting the day clears the item',
  $q$ select 1 from finance.reconciliation_items('2000-01-01') r
      where r.item->>'type' = 'unposted_day' and r.item->>'business_date' = '2000-05-05' $q$, 0);
-- TODAY is not late. Every other detection fixture here uses year-2099 dates, so
-- the live path -- a service in progress -- was the one case the suite could not
-- see: an unbounded check 1 reported the current day the moment its first bill
-- was paid, lighting both launcher badges and offering a one-click post of a
-- PARTIAL day. Dated with real now(), deliberately, since that is the bug.
insert into pos.pos_bills (id, table_num, status, paid_at, grand_total, cash_paid, card_paid, tip)
values ('rls-today-open', 991, 'paid', now(), 300, 300, 0, 0);
select pg_temp.assert_rows('recon: the day being served is NOT reported as unposted',
  $q$ select 1 from finance.reconciliation_items((current_date - 2)::date) r
      where r.item->>'type' = 'unposted_day'
        and r.item->>'business_date' = (now() at time zone 'Asia/Jerusalem')::date::text $q$, 0);
-- ...while yesterday, genuinely over and never posted, still is
insert into pos.pos_bills (id, table_num, status, paid_at, grand_total, cash_paid, card_paid, tip)
values ('rls-yesterday', 990, 'paid', now() - interval '1 day', 300, 300, 0, 0);
select pg_temp.assert_rows('recon: but YESTERDAY unposted still is',
  $q$ select 1 from finance.reconciliation_items((current_date - 2)::date) r
      where r.item->>'type' = 'unposted_day'
        and r.item->>'business_date'
            = ((now() - interval '1 day') at time zone 'Asia/Jerusalem')::date::text $q$, 1);
delete from pos.pos_bills where id in ('rls-today-open', 'rls-yesterday');

-- and a silent money change on a booked day must surface as recompute drift
select set_config('levyam.suppress_repost', 'on', true);
update pos.pos_bills set grand_total = 700 where id = 'rls-unposted-day';
select set_config('levyam.suppress_repost', '', true);
select pg_temp.assert_rows('recon: a silently-changed booked day is reported as drift',
  $q$ select 1 from finance.reconciliation_items('2000-01-01') r
      where r.item->>'type' = 'recompute_drift' and r.item->>'business_date' = '2000-05-05' $q$, 1);
select pos.post_day('2000-05-05'::date);
select pg_temp.assert_rows('recon: re-posting clears the drift',
  $q$ select 1 from finance.reconciliation_items('2000-01-01') r
      where r.item->>'business_date' = '2000-05-05' $q$, 0);
-- A drift whose legs CANCEL is still a drift: the same money moved from cash to
-- card and the books did not follow. The day is now grand_total 700 / card 300,
-- booked as cash 400 + card 300; paying 600 of it by card makes the legs
-- -300 cash / +300 card. total_delta is a MAGNITUDE precisely so this reports
-- 600 rather than the "0" a signed roll-up would give it.
select set_config('levyam.suppress_repost', 'on', true);
update pos.pos_bills set card_paid = 600 where id = 'rls-unposted-day';
select set_config('levyam.suppress_repost', '', true);
select pg_temp.assert_rows('recon: legs that cancel are still reported as drift',
  $q$ select 1 from finance.reconciliation_items('2000-01-01') r
      where r.item->>'type' = 'recompute_drift' and r.item->>'business_date' = '2000-05-05' $q$, 1);
select pg_temp.assert_num('recon: and its amount is the money that moved, not the net',
  (select (r.item->>'total_delta')::numeric from finance.reconciliation_items('2000-01-01') r
   where r.item->>'type' = 'recompute_drift' and r.item->>'business_date' = '2000-05-05'), 600);
select pos.post_day('2000-05-05'::date);
select pg_temp.assert_rows('recon: re-posting clears the cancelling drift too',
  $q$ select 1 from finance.reconciliation_items('2000-01-01') r
      where r.item->>'business_date' = '2000-05-05' $q$, 0);

-- ---------------------------------------------------------------------
--  56_finance_override (PR C) — the owner correction and the day pin.
--
--  The two behaviours below are the reason this PR's design differs from the
--  plan, so they are pinned as assertions rather than left to a comment:
--    1. an ADDITIVE correction survives a re-post on its own. post_day totals
--       a leg from source_module = 'pos' rows only, so it cannot see, and
--       therefore cannot undo, an override row. No pin is needed to protect it.
--    2. a pin freezes the WHOLE day — which is why correcting must NOT pin
--       automatically: every cost entered afterwards would silently never land.
-- ---------------------------------------------------------------------
insert into pos.pos_bills (id, table_num, status, paid_at, grand_total, cash_paid, card_paid, tip)
values ('rls-override-day', 993, 'paid', '2099-06-06 12:00+02', 400, 400, 0, 0);
select pos.post_day('2099-06-06'::date);
select pg_temp.assert_num('override: day booked at its computed cash',
  (select coalesce(sum(amount), 0) from finance.entries
   where source_ref like 'pos:2099-06-06:cash%'), 400);

-- post_correction is permission-gated, and this phase runs after the
-- user-lifecycle section stripped role grants — user ...0005 is the one owner
-- left standing, so act as them for the gated call.
select set_config('request.jwt.claims',
  json_build_object('sub', 'aaaaaaaa-0000-0000-0000-000000000005', 'role', 'authenticated')::text,
  true);
-- the owner says the drawer really held 350
select finance.post_correction(
  (select id from finance.entries where source_ref = 'pos:2099-06-06:cash'), 350, 'ספירת קופה');
select pg_temp.assert_num('override: the correction moved the leg to the stated total',
  (select coalesce(sum(amount), 0) from finance.entries
   where source_ref like '%pos:2099-06-06:cash%'), 350);
select pg_temp.assert_num('override: the ORIGINAL posting is untouched (§7.4 holds)',
  (select amount from finance.entries where source_ref = 'pos:2099-06-06:cash'), 400);
select pg_temp.assert_rows('override: correcting does NOT freeze the day',
  $q$ select 1 from pos.day_pins where business_date = '2099-06-06' $q$, 0);
select pg_temp.seed_actor();  -- back to the default actor for the rest

-- (1) a re-post cannot undo it, and new money still lands
insert into pos.pos_expenses (business_date, kind, amount, note)
values ('2099-06-06', 'food', 60, 'rls-test');
select pg_temp.assert_num('override: the correction SURVIVES the auto re-post',
  (select coalesce(sum(amount), 0) from finance.entries
   where source_ref like '%pos:2099-06-06:cash%'), 350);
select pg_temp.assert_num('override: later costs still reach the books',
  (select coalesce(sum(amount), 0) from finance.entries
   where source_ref like 'pos:2099-06-06:food%'), 60);

-- (2) an explicit pin freezes the day: drift is reported as 'pinned', the
--     manual post is refused outright, and the trigger path skips silently
insert into pos.day_pins (business_date, reason) values ('2099-06-06', 'rls-test pin');
select pg_temp.assert_rows('pin: a frozen day is reported as pinned, never as drift',
  $q$ select 1 from finance.reconciliation_items('2000-01-01') r
      where r.item->>'business_date' = '2099-06-06'
        and r.item->>'type' = 'recompute_drift' $q$, 0);
select pg_temp.assert_rows('pin: and it IS listed, so the freeze stays visible',
  $q$ select 1 from finance.reconciliation_items('2000-01-01') r
      where r.item->>'business_date' = '2099-06-06' and r.item->>'type' = 'pinned' $q$, 1);
select pg_temp.assert_rows('pin: a clean frozen day is severity low (never badges)',
  $q$ select 1 from finance.reconciliation_items('2000-01-01') r
      where r.item->>'business_date' = '2099-06-06' and r.severity = 'low' $q$, 1);
select pg_temp.assert_raises('pin: pos.post_day refuses a frozen day',
  $q$ select pos.post_day('2099-06-06'::date) $q$, 'נעול');
-- money entered behind the freeze does NOT reach the books, and the item
-- escalates to 'medium' so the badge lights rather than hiding it
insert into pos.pos_expenses (business_date, kind, amount, note)
values ('2099-06-06', 'labor', 90, 'rls-test');
select pg_temp.assert_num('pin: the trigger skipped silently — labor never posted',
  (select coalesce(sum(amount), 0) from finance.entries
   where source_ref like 'pos:2099-06-06:labor%'), 0);
select pg_temp.assert_rows('pin: money piling up behind the freeze escalates to medium',
  $q$ select 1 from finance.reconciliation_items('2000-01-01') r
      where r.item->>'business_date' = '2099-06-06' and r.item->>'type' = 'pinned'
        and r.severity = 'medium' $q$, 1);
-- A day pinned BEFORE it was ever posted is the nastier case: reported as
-- 'unposted_day' it would offer a post button that post_day() refuses, so the
-- item could never clear and both badges would stay lit forever. It must be
-- reported as pinned — and at 'medium', because its whole takings sit outside
-- the books, which is precisely money piling up behind a freeze.
insert into pos.pos_bills (id, table_num, status, paid_at, grand_total, cash_paid, card_paid, tip)
values ('rls-pinned-unposted', 992, 'paid', '2000-07-07 12:00+02', 250, 250, 0, 0);
insert into pos.day_pins (business_date, reason) values ('2000-07-07', 'rls-test never posted');
select pg_temp.assert_rows('pin: a never-posted frozen day is NOT reported as unposted_day',
  $q$ select 1 from finance.reconciliation_items('2000-01-01') r
      where r.item->>'business_date' = '2000-07-07'
        and r.item->>'type' = 'unposted_day' $q$, 0);
select pg_temp.assert_rows('pin: it is reported as pinned at medium (its takings are outside)',
  $q$ select 1 from finance.reconciliation_items('2000-01-01') r
      where r.item->>'business_date' = '2000-07-07' and r.item->>'type' = 'pinned'
        and r.severity = 'medium' $q$, 1);
select pg_temp.assert_num('pin: and it reports the full withheld amount',
  (select (r.item->>'total_delta')::numeric from finance.reconciliation_items('2000-01-01') r
   where r.item->>'business_date' = '2000-07-07'), 250);
delete from pos.day_pins where business_date = '2000-07-07';

-- ---------------------------------------------------------------------
--  The quotes -> finance money seam, against 54's finance.expected_guard().
--
--  This is the REAL call site of the guard's module carve-out: signing a
--  contract fires quotes_contracts_plan_money, which files two expectations
--  under the quotes-OWNED 'events' category. A guard that rejected them would
--  not fail a test -- it would stop the business from being able to sign a
--  contract. The rule is asserted above with a synthetic insert; this asserts
--  the seam, through the trigger rather than by calling the planner directly
--  (which is correctly revoked from every client role).
--
--  Runs as the one owner surviving this phase's grant stripping (...0005):
--  plan_money_for_quote() gates on quotes.contracts whenever auth.uid() is set.
-- ---------------------------------------------------------------------
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000005');
reset role;   -- a client makes no contract by hand (73); the claim stays the owner's
do $$
declare q uuid;
begin
  -- created_by via auth.uid(), NOT a read of auth.users: `authenticated` has no
  -- select there, and such a join silently kills every later assertion
  -- the total comes from the lines since 62 (quotes_quotes_totals): one line of
  -- 10000, VAT off, 30% deposit
  insert into quotes.quotes
    (quote_number, issue_date, customer_name, content, event_date, status, created_by)
  values ('LY-RLS-GUARD', current_date, 'rls-test',
          '{"items":[{"qty":"1","price":"10000"}],"depositPct":"30","tweaks":{"showVat":false}}',
          current_date + 30, 'draft', auth.uid())
  returning id into q;
  insert into quotes.contracts (quote_id, contract_number, status)
  values (q, 'C-LY-RLS-GUARD', 'draft');
  perform pg_temp.sign_by_hand(q);   -- fires the trigger
end $$;
select pg_temp.assert_rows('quotes seam: signing a contract still plans BOTH expectations',
  $q$ select 1 from finance.expected e, quotes.quotes q
      where q.quote_number = 'LY-RLS-GUARD'
        and e.source_module = 'quotes' and e.category = 'events'
        and e.source_ref in (q.id::text || ':deposit', q.id::text || ':balance') $q$, 2);
-- behind the GUC: since 54's guard covers DELETE, a provenance-carrying
-- expectation cannot be deleted by a client, which is the point of the assertion
-- further down. Test cleanup is a posting-function-equivalent motion.
select set_config('levyam.finance_posting', 'on', true);
delete from finance.expected
 where source_module = 'quotes'
   and source_ref like (select id::text from quotes.quotes where quote_number = 'LY-RLS-GUARD') || ':%';
select set_config('levyam.finance_posting', '', true);
-- the quote and its now-SIGNED contract are deliberately left in place: a signed
-- contract is undeletable by design ("הסכם חתום הוא מסמך משפטי"), and this whole
-- suite runs inside one transaction that rolls back. Neither row is overdue, so
-- neither reaches the reconciliation assertions below.
-- become() switched the DB role; this phase must go back to postgres (it
-- bypasses RLS and calls internal functions), so reset the role, not just the
-- claim. seed_actor() alone leaves `role` = authenticated and the very next
-- fixture insert dies on an RLS with-check.
reset role;
select pg_temp.seed_actor();  -- back to the default actor

-- ---------------------------------------------------------------------
--  Per-module badge counts. Every drift item names the module RESPONSIBLE for
--  it, so the launcher badges that tile rather than lighting POS up with
--  problems POS cannot solve (an overdue deposit is not a POS failure).
--  The shell names no module: the DATA decides which tiles badge.
-- ---------------------------------------------------------------------
-- an expectation created by the quotes module, overdue -> quotes owns it.
-- Behind the GUC, because 'events' is quotes-owned and expected_guard() trusts
-- nothing else (the seam test above proves the real planner does the same).
select set_config('levyam.finance_posting', 'on', true);
insert into finance.expected
  (direction, category, amount, due_date, reason, status, source_module, source_ref)
values ('in', 'events', 4000, current_date - 20, 'deposit', 'open',
        'quotes', 'rls-test-quote:deposit');
select set_config('levyam.finance_posting', '', true);
-- a hand-created one belongs to nobody but finance. The reason carries an
-- rls-test marker so the assertion below identifies THIS row: run against a
-- tier that holds real data (staging, via the management API) a bare
-- 'supplier' also matches the real overdue supplier bill sitting there.
insert into finance.expected (direction, category, amount, due_date, reason, status)
values ('out', 'suppliers', 900, current_date - 5, 'rls-test supplier', 'open');
select pg_temp.assert_rows('badges: a quotes-sourced overdue expectation is owned by quotes',
  $q$ select 1 from finance.reconciliation_items('2000-01-01') r
      where r.item->>'expected_id' = (select id::text from finance.expected
                                      where source_ref = 'rls-test-quote:deposit')
        and r.modules = array['quotes'] $q$, 1);
select pg_temp.assert_rows('badges: a hand-created expectation is owned by no module',
  $q$ select 1 from finance.reconciliation_items('2000-01-01') r
      where r.item->>'reason' = 'rls-test supplier' and r.modules = '{}'::text[] $q$, 1);
select pg_temp.assert_rows('badges: POS items are owned by pos',
  $q$ select 1 where not exists (
        select 1 from finance.reconciliation_items('2000-01-01') r
        where r.item->>'type' in ('unposted_day','recompute_drift','pinned')
          and r.modules <> array['pos']) $q$, 1);
-- the point of the whole change: POS must NOT be badged for finance problems
select pg_temp.assert_rows('badges: no overdue expectation is ever charged to pos',
  $q$ select 1 where not exists (
        select 1 from finance.reconciliation_items('2000-01-01') r
        where r.item->>'type' = 'overdue_expected' and 'pos' = any(r.modules)) $q$, 1);
select set_config('levyam.finance_posting', 'on', true);   -- provenance row, see above
delete from finance.expected where source_ref = 'rls-test-quote:deposit';
select set_config('levyam.finance_posting', '', true);
delete from finance.expected where reason = 'rls-test supplier';

-- unfreezing lets the day resume, and the correction still stands
delete from pos.day_pins where business_date = '2099-06-06';
select pos.post_day('2099-06-06'::date);
select pg_temp.assert_num('pin: unfreezing lets the withheld labor post',
  (select coalesce(sum(amount), 0) from finance.entries
   where source_ref like 'pos:2099-06-06:labor%'), 90);
select pg_temp.assert_num('pin: and the owner correction is still standing',
  (select coalesce(sum(amount), 0) from finance.entries
   where source_ref like '%pos:2099-06-06:cash%'), 350);

-- ---------------------------------------------------------------------
--  pos_bills auto-repost (48). Because post_day now reads revenue from
--  payment-less bills, mutating such a bill on a BOOKED day must re-post it:
--  a fallback/legacy close (INSERT) and a re-open (DELETE) both flow through
--  the new pos_bills triggers — no manual re-post, no silent drift.
-- ---------------------------------------------------------------------
insert into pos.pos_bills (id, table_num, status, paid_at, grand_total, cash_paid, card_paid)
values ('rls-arb-1', 991, 'paid', '2099-04-04 12:00+02', 100, 100, 0);
select pos.post_day('2099-04-04'::date);  -- book the day (cash 100)
select pg_temp.assert_num('pos_bills repost: first payment-less bill booked',
  (select coalesce(sum(amount), 0) from finance.entries where source_ref like 'pos:2099-04-04:cash%'), 100);
-- a SECOND payment-less bill lands on the already-booked day (fallback-close shape)
insert into pos.pos_bills (id, table_num, status, paid_at, grand_total, cash_paid, card_paid)
values ('rls-arb-2', 992, 'paid', '2099-04-04 12:00+02', 60, 0, 60);
select pg_temp.assert_num('pos_bills INSERT auto-reposts a booked day (card leg picked up)',
  (select coalesce(sum(amount), 0) from finance.entries where source_ref like 'pos:2099-04-04:card%'), 60);
select pg_temp.assert_num('pos_bills INSERT auto-repost: cash leg unchanged',
  (select coalesce(sum(amount), 0) from finance.entries where source_ref like 'pos:2099-04-04:cash%'), 100);
-- re-open = delete the bill row; the day must re-post and shed its revenue
delete from pos.pos_bills where id = 'rls-arb-1';
select pg_temp.assert_num('pos_bills DELETE (re-open) auto-reposts: cash leg shed',
  (select coalesce(sum(amount), 0) from finance.entries where source_ref like 'pos:2099-04-04:cash%'), 0);
select pg_temp.assert_num('pos_bills DELETE auto-repost: other bill''s card leg preserved',
  (select coalesce(sum(amount), 0) from finance.entries where source_ref like 'pos:2099-04-04:card%'), 60);

-- ---------------------------------------------------------------------
--  Last-admin guard + bootstrap bypass (staging-environment diff, 2026-07-28).
--  The guard blocks any statement that would leave zero users.manage holders.
--  The new bypass in core.guard_users_manage_survives() must stay INERT unless
--  levyam.bootstrap='on' — otherwise it would be a lockout/last-admin hole.
--  Run as postgres (reset role): session_user is 'postgres', not a data-API
--  role, so it exercises the flag branch. The session_user denylist itself
--  can't be tripped here — every runtime request connects through PostgREST as
--  'authenticator', which is denied — so that half is covered by construction.
--  `delete from core.user_roles` (wipe every role grant → zero admins) is the
--  cleanest trigger; assert_raises catches+rolls back the guarded attempts, and
--  the one allowed delete is wrapped in a savepoint.
-- ---------------------------------------------------------------------
reset role;
select pg_temp.assert_num('bootstrap flag is OFF by default (runtime state)',
  (case when current_setting('levyam.bootstrap', true) = 'on' then 1 else 0 end), 0);
select pg_temp.assert_raises('last-admin guard fires when bypass flag is off',
  $q$ delete from core.user_roles $q$, 'users.manage');

set levyam.bootstrap = 'on';
savepoint guard_bypass;
select pg_temp.assert_ok('bootstrap bypass permits the wipe only when flag is on',
  $q$ delete from core.user_roles $q$);
rollback to savepoint guard_bypass;
reset levyam.bootstrap;

select pg_temp.assert_raises('last-admin guard active again after the flag resets',
  $q$ delete from core.user_roles $q$, 'users.manage');

-- =====================================================================
--  FUNCTION EXECUTE — nothing executable by PUBLIC (70_function_execute_hardening.sql,
--  mandate step 1). The catalog check covers the whole class, so a later file
--  that forgets revoke-before-grant fails here, not in a live audit.
-- =====================================================================
reset role;
select pg_temp.assert_rows('no function in the project schemas is executable by PUBLIC',
  $q$ select p.oid
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
      cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
      where n.nspname in ('core', 'finance', 'quotes', 'events', 'pos')
        and a.grantee = 0 and a.privilege_type = 'EXECUTE'
        and not exists (select 1 from pg_depend d
                        where d.classid = 'pg_proc'::regclass and d.objid = p.oid
                          and d.deptype = 'e') $q$, 0);

-- the helpers keep exactly their callers
select pg_temp.become_anon();
select pg_temp.assert_ok('anon can still call events.next_occurrence (the feed views run as the caller)',
  $q$ select events.next_occurrence(current_date, null, null) $q$);
select pg_temp.assert_denied('anon cannot call events.publishable',
  $q$ select events.publishable('s','t','t','s','s','b','b') $q$);
select pg_temp.assert_denied('anon cannot call events.valid_image_paths',
  $q$ select events.valid_image_paths(gen_random_uuid(), array[]::text[]) $q$);
select pg_temp.become('aaaaaaaa-0000-0000-0000-000000000005');
select pg_temp.assert_ok('a signed-in user can call events.publishable (a CHECK constraint on events.events)',
  $q$ select events.publishable('s','t','t','s','s','b','b') $q$);
select pg_temp.assert_ok('a signed-in user can call events.valid_image_paths (a CHECK constraint on events.events)',
  $q$ select events.valid_image_paths(gen_random_uuid(), array[]::text[]) $q$);
-- a trigger function called directly is now a privilege denial, not 0A000
select pg_temp.assert_denied('a signed-in user cannot call a trigger function (quotes.touch)',
  $q$ select quotes.touch() $q$);
select pg_temp.assert_denied('a signed-in user cannot call a trigger function (finance.entries_guard)',
  $q$ select finance.entries_guard() $q$);
reset role;

do $$ begin raise notice 'RLS MATRIX: ALL ASSERTIONS PASSED'; end $$;
rollback;
