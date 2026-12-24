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
