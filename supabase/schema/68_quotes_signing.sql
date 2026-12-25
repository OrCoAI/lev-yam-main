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
