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
