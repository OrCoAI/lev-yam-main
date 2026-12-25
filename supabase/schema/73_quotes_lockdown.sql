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
