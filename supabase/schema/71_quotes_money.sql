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
-- a second deposit, or a second balance, is refused whoever writes
create unique index if not exists quotes_payments_live_uniq
  on quotes.payments (quote_id, kind) where voided_at is null;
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

-- What was received: of one kind, or in all.
create or replace function quotes.received(p_quote uuid, p_kind text default null)
returns numeric language sql stable
set search_path = pg_catalog, quotes
as $$
  select coalesce(sum(p.amount), 0) from quotes.payments p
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
                       where x.source_module = 'quotes' and x.source_ref in (p_quote || ':deposit', p_quote || ':balance'));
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

  for r in
    select k.kind, k.amount, k.day, k.paid, k.entry
    -- signing planned the deposit, with its day; only a balance can be missing here
    -- (a deposit of the whole amount, received short)
    from (values ('deposit', due, null::date, dep.amount, dep.entry_id),
                 ('balance', q.final_price - due, q.event_date, bal.amount, bal.entry_id)) as k(kind, amount, day, paid, entry)
  loop
    if r.amount > 0 then
      perform set_config('levyam.quote_lets_go', case when held then '' else 'on' end, true);
      insert into finance.expected as x
        (direction, category, amount, paid_amount, status, fulfilled_by, due_date, reason, event_id, source_module, source_ref)
      values ('in', 'events', r.amount, coalesce(r.paid, 0), case when r.paid is not null then 'fulfilled' when held then 'open' else 'cancelled' end, r.entry,
              r.day, r.kind, quotes.event_of(q.id), 'quotes', q.id || ':' || r.kind)
      on conflict (source_module, source_ref) where source_module is not null do update
      set amount = excluded.amount, paid_amount = excluded.paid_amount, status = excluded.status, fulfilled_by = excluded.fulfilled_by
      -- of a declined quote, a row finance cancelled itself stays its own
      where held or x.status <> 'cancelled' or x.let_go;
      perform set_config('levyam.quote_lets_go', '', true);
    else
      -- nothing left to expect: the deposit took it all. A row let go of is settled too, or it would come back
      update finance.expected set status = 'cancelled'
      where source_module = 'quotes' and source_ref = q.id || ':' || r.kind and (status = 'open' or let_go);
    end if;
  end loop;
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
    join quotes.quotes q on e.module = 'quotes' and e.ref in (q.id || ':deposit', q.id || ':balance')
    where quotes.is_vertical(q.content)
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
  if (new.status = 'paid') = was_paid
     or not quotes.is_vertical(new.content) then
    return new;
  end if;
  covered := quotes.is_signed(new.id) and coalesce(quotes.received(new.id) >= new.final_price, false);
  if new.status = 'paid' and not covered then
    raise exception 'הצעה מסומנת כשולמה כשכל הסכום נרשם — בלשונית שיתוף, תשלומים / يُعلَّم العرض مدفوعًا عندما يُسجَّل كامل المبلغ — في تبويب المشاركة، الدفعات';
  end if;
  -- a quote that comes to 0 has no payment to take back
  if was_paid and covered and new.final_price > 0 then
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
  if not found or not quotes.is_vertical(q.content) or q.status not in ('approved', 'paid') or not quotes.is_signed(q.id) then
    raise exception 'תשלום נרשם להצעה שמסומנת ״סוכמה״ ושההסכם שלה נחתם / تُسجَّل دفعة لعرض حالته «متفق عليه» ووُقّعت اتفاقيته';
  end if;
  perform quotes.check_money(p_amount, p_day, p_method);
  if ref <> '' and quotes.talk_text_problem(ref, 40, true) is not null then
    raise exception 'האסמכתה היא שורה אחת, עד 40 תווים / المرجع سطر واحد، حتى 40 حرفًا';
  end if;
  if p_kind is null or p_kind not in ('deposit', 'balance') then
    raise exception 'payment kind';
  end if;
  if quotes.received(q.id, p_kind) > 0 then
    raise exception 'התשלום הזה כבר נרשם / هذه الدفعة مسجّلة';
  end if;
  owed := q.final_price - quotes.received(q.id);
  if p_kind = 'deposit' and quotes.planned_deposit(q) = 0 then
    raise exception 'בהצעה הזאת אין מקדמה / لا عربون في هذا العرض';
  end if;
  if p_kind = 'balance' and quotes.planned_deposit(q) > 0 and quotes.received(q.id, 'deposit') = 0 then
    raise exception 'היתרה נרשמת אחרי המקדמה / يُسجَّل الباقي بعد العربون';
  end if;
  if p_amount > owed then
    raise exception 'הסכום גבוה ממה שנותר לגבייה (₪%) / المبلغ أعلى مما بقي للتحصيل (₪%)', owed, owed;
  end if;
  if p_kind = 'balance' and p_amount <> owed then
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
          concat_ws(' · ', case p_kind when 'deposit' then 'מקדמה' else 'יתרה' end || ' — ' || q.customer_name || ' (' || q.quote_number || ')',
                    nullif(ref, '')),
          'quotes', quotes.payment_ref(x.id), x.event_id)
  returning id into entry;
  insert into quotes.payments (quote_id, kind, amount, received_on, method, reference, entry_id)
  values (q.id, p_kind, p_amount, p_day, p_method, ref, entry);
  perform quotes.lay_out_plan(q.id);
  perform set_config('levyam.finance_posting', '', true);

  if quotes.received(q.id) >= q.final_price then
    update quotes.quotes set status = 'paid', paid_date = p_day where id = q.id;
  end if;
  return quotes.money(q.id);
end
$$;

-- A payment recorded by mistake, taken back: the books get its reversal, the
-- plan expects it again, and a paid quote is waiting for payment again. The
-- balance goes first, as it was recorded last.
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
  if p.kind = 'deposit' and quotes.received(q.id, 'balance') > 0 then
    raise exception 'בטלו קודם את רישום היתרה / ألغوا أولًا تسجيل الباقي';
  end if;
  update quotes.payments set voided_at = clock_timestamp(), voided_by = auth.uid() where id = p.id;
  perform set_config('levyam.finance_posting', 'on', true);
  perform quotes.reverse_entry(p.entry_id,
    (select quotes.payment_ref(x.id) from finance.expected x where x.source_module = 'quotes' and x.source_ref = q.id || ':' || p.kind),
    'ביטול רישום תשלום — ' || q.customer_name || ' (' || q.quote_number || ')');
  perform quotes.lay_out_plan(q.id);
  perform set_config('levyam.finance_posting', '', true);
  if q.status = 'paid' then
    update quotes.quotes set status = 'approved', paid_date = null where id = q.id;
  end if;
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
  if found and p.voided_at is null and (p.amount, p.received_on, p.method, p.reference)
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
    'got',     quotes.received(q.id),
    'left',    coalesce(q.final_price, 0) - quotes.received(q.id),
    'deposit', quotes.planned_deposit(q),
    'depositDue', quotes.deposit_due(q.id),
    'payments', coalesce((
      select jsonb_agg(jsonb_build_object('id', p.id, 'kind', p.kind, 'amount', p.amount, 'date', p.received_on,
                                          'method', p.method, 'reference', p.reference) order by p.kind desc)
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
  from quotes.quotes q where q.id = p_quote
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
    'deposit',    coalesce(p.deposit, quotes.planned_deposit(q)),
    'depositDue', quotes.deposit_due(q.id),
    'got',        p.got,
    'left',       coalesce(q.final_price, 0) - p.got)
  from quotes.quotes q, lateral (
    select coalesce(sum(y.amount), 0) as got, sum(y.amount) filter (where y.kind = 'deposit') as deposit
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
