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
