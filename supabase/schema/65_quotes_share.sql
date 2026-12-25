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
