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
