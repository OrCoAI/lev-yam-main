-- =====================================================================
--  Lev Yam platform — QUOTES: saved lists, lead sources, totals in the DB
--  (the shared quote, PR 2). Run AFTER 30_quotes.sql and 40_events.sql.
--  Idempotent; safe to re-run. One management-API call per tier.
--  Plan: docs/plans/quotes-shared-document.md.
--
--    * quotes.catalog_items — what Lev Yam offers in each vertical
--      (venue / food / content): a name, a line of detail, a usual price.
--      A new quote picks from here (PR 3). Removing an item archives it
--      (active = false); nothing is ever deleted, so a quote line that
--      names a catalog id keeps meaning something.
--    * quotes.lead_sources — where a customer came from; picked on every new
--      quote (quotes.quotes.lead_source_id). Archived, never deleted, for the
--      same reason. Seeded once with the list the owner approved on the mock.
--    * quotes.compute_totals(content) — the money math of a quote, in
--      Postgres (invariant 4). A BEFORE trigger writes its result into
--      subtotal / discount_pct / final_price / vat_rate / deposit_pct
--      whenever the content or any of those columns is written, so a client
--      cannot store a total its own lines do not add up to. The owner's
--      screens show a mirror (app-src/src/modules/quotes/totals.ts) that is
--      held to the vectors in supabase/tests/rls_matrix.sql.
--
--  Two layouts, one rule set:
--    * content.layout = 'verticals' (new quotes, from PR 3): every amount is
--      rounded half up to the agora where it is born — a line, the
--      discount, the VAT, the deposit — the rule the customer page's
--      totals.ts already follows. final_price is the total to the agora.
--    * anything else (every quote before PR 3): exactly what the old quote
--      page computed — exact sums, final_price rounded half up to the whole
--      shekel. Re-saving an old quote keeps its number except where the old
--      page's floating point erred: a total on exactly half a shekel (now
--      rounded up) and a percent typed with three or more decimals (now
--      read to the hundredth). Saving content identical to what is stored
--      changes nothing, even on a row whose stored total predates this file.
--    Numbers are parsed the way the old page parsed them (quotes.num): drop
--    everything but digits, '.', '-', then read the leading number; nothing
--    readable is 0. VAT applies when tweaks.showVat (default on), the
--    discount when tweaks.showDiscount (default off). A missing key takes
--    the old page's default (vatRate 0.18, discountPct 10, depositPct 30).
--    Content with no items array is not a quote body yet: its totals are
--    NULL. A body holds at most 500 lines.
--    The rates are read at the precision their columns store (percents to
--    hundredths, VAT to thousandths), so the stored row and the events
--    spine's deposit always agree with what was computed.
--
--  Rows written before this file keep their stored totals until their
--  content is next saved; a status change never recomputes anything.
-- =====================================================================

-- ---------------------------------------------------------------------
--  1) Saved lists, per vertical
-- ---------------------------------------------------------------------
create table if not exists quotes.catalog_items (
  id          uuid primary key default gen_random_uuid(),
  vertical    text not null check (vertical in ('venue', 'food', 'content')),
  name        text not null check (btrim(name) <> '' and char_length(name) <= 120),
  description text not null default '' check (char_length(description) <= 500),
  price       numeric(12,2) check (price is null or price >= 0),
  sort        integer not null default 0,
  active      boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- ---------------------------------------------------------------------
--  2) Lead sources + the quote's pick
-- ---------------------------------------------------------------------
create table if not exists quotes.lead_sources (
  id         uuid primary key default gen_random_uuid(),
  label      text not null check (btrim(label) <> '' and char_length(label) <= 60),
  sort       integer not null default 0,
  active     boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
-- two live sources never share a label; an archived one may be added again
create unique index if not exists quotes_lead_sources_label_live_idx
  on quotes.lead_sources (lower(btrim(label))) where active;

alter table quotes.quotes
  add column if not exists lead_source_id uuid references quotes.lead_sources(id);
create index if not exists quotes_quotes_lead_source_idx on quotes.quotes (lead_source_id);

-- The list approved on the owner's mock (2026-12-17). Seeded only into an
-- empty table, so a re-run never brings back a source the owner archived.
insert into quotes.lead_sources (label, sort)
select v.label, v.sort
from (values ('אתר', 10), ('אינסטגרם', 20), ('פייסבוק', 30), ('גוגל', 40),
             ('המלצה', 50), ('לקוח חוזר', 60), ('אחר', 70)) as v(label, sort)
where not exists (select 1 from quotes.lead_sources);

drop trigger if exists quotes_catalog_items_touch on quotes.catalog_items;
create trigger quotes_catalog_items_touch
  before update on quotes.catalog_items
  for each row execute function quotes.touch();

drop trigger if exists quotes_lead_sources_touch on quotes.lead_sources;
create trigger quotes_lead_sources_touch
  before update on quotes.lead_sources
  for each row execute function quotes.touch();

-- ---------------------------------------------------------------------
--  3) The money math
-- ---------------------------------------------------------------------
-- A jsonb value read as a number the way the old quote page read one:
-- JS parseFloat(String(v).replace(/[^\d.-]/g, '')), NaN → 0. Strings and
-- numbers only; anything else (null, a boolean, a missing key) is 0.
-- A JSON number is read as the exact value it holds. A string may carry a
-- note beside its number (old quotes do) up to 200 characters; no real
-- amount needs twelve whole digits or twenty decimals. A value past that is
-- refused, so one write cannot buy seconds of arithmetic.
create or replace function quotes.num(v jsonb)
returns numeric language plpgsql immutable
set search_path = pg_catalog
as $$
declare
  s text;
  n numeric;
begin
  case jsonb_typeof(v)
    when 'number' then
      n := v::numeric;
    when 'string' then
      s := v #>> '{}';
      if length(s) > 200 then
        raise exception 'מספר ארוך מדי בהצעה / رقم طويل جدًا في العرض';
      end if;
      n := coalesce(
        substring(regexp_replace(s, '[^0-9.-]', '', 'g')
                  from '^-?(?:[0-9]+\.?[0-9]*|\.[0-9]+)')::numeric,
        0);
    else
      return 0;
  end case;
  if abs(n) >= 1e12 or scale(n) > 20 then
    raise exception 'מספר ארוך מדי בהצעה / رقم طويل جدًا في العرض';
  end if;
  return n;
end
$$;

-- A jsonb value read as JS truthiness; `dflt` when the key is absent.
create or replace function quotes.truthy(v jsonb, dflt boolean)
returns boolean language sql immutable
set search_path = pg_catalog
as $$
  select case
    when v is null then dflt
    else case jsonb_typeof(v)
      when 'boolean' then v = 'true'::jsonb
      when 'number'  then (v::text)::numeric <> 0
      when 'string'  then v #>> '{}' <> ''
      when 'null'    then false
      else true
    end
  end
$$;

-- Half up (JS Math.round) to `places` decimals — the one rounding rule.
create or replace function quotes.round_half_up(x numeric, places integer)
returns numeric language sql immutable
set search_path = pg_catalog
as $$
  select trim_scale(floor(x * power(10::numeric, places) + 0.5) / power(10::numeric, places))
$$;

-- The totals of a quote body, or NULL when it has no items array yet.
-- Amounts are in shekels; the layout rules are in the header above.
create or replace function quotes.compute_totals(content jsonb)
returns jsonb language plpgsql immutable
set search_path = pg_catalog, quotes
as $$
declare
  items      jsonb := content -> 'items';
  verticals  boolean;
  show_vat   boolean;
  disc_pct   numeric;
  vat_rate   numeric;
  dep_pct    numeric;
  by_vert    jsonb;
  subtotal   numeric;
  discount   numeric;
  net        numeric;
  vat        numeric;
  total      numeric;
  deposit    numeric;
begin
  if jsonb_typeof(content) is distinct from 'object' or jsonb_typeof(items) is distinct from 'array' then
    return null;
  end if;
  if jsonb_array_length(items) > 500 then
    raise exception 'בהצעה יותר מ-500 שורות / في العرض أكثر من 500 سطر';
  end if;

  verticals := content ->> 'layout' is not distinct from 'verticals';
  show_vat  := quotes.truthy(content -> 'tweaks' -> 'showVat', true);
  -- the rates at the precision their columns store (discount_pct and
  -- deposit_pct numeric(5,2), vat_rate numeric(4,3)), so what is computed here
  -- is what the events spine plans from the stored row
  disc_pct  := case when quotes.truthy(content -> 'tweaks' -> 'showDiscount', false)
                 then quotes.round_half_up(quotes.num(coalesce(content -> 'discountPct', '"10"')), 2)
                 else 0 end;
  vat_rate  := quotes.round_half_up(quotes.num(coalesce(content -> 'vatRate', '0.18')), 3);
  dep_pct   := quotes.round_half_up(quotes.num(coalesce(content -> 'depositPct', '"30"')), 2);

  if verticals then
    -- in agorot, every step rounded half up where it is born; a line whose
    -- vertical is not a string counts under ''
    select coalesce(sum(s), 0), coalesce(jsonb_object_agg(k, s * 0.01), '{}'::jsonb)
      into subtotal, by_vert
    from (
      select k, sum(line) as s
      from (
        select case when jsonb_typeof(e -> 'vertical') = 'string' then e ->> 'vertical' else '' end as k,
               quotes.round_half_up(
                 quotes.num(e -> 'qty') * quotes.round_half_up(quotes.num(e -> 'price') * 100, 0), 0) as line
        from jsonb_array_elements(items) as e
      ) as lines
      group by k
    ) as per_vertical;
    discount := quotes.round_half_up(subtotal * disc_pct * 0.01, 0);
    net      := subtotal - discount;
    vat      := case when show_vat then quotes.round_half_up(net * vat_rate, 0) else 0 end;
    total    := net + vat;
    deposit  := quotes.round_half_up(total * dep_pct * 0.01, 0);
    subtotal := subtotal * 0.01;
    discount := discount * 0.01;
    net      := net * 0.01;
    vat      := vat * 0.01;
    total    := total * 0.01;
    deposit  := deposit * 0.01;
  else
    -- the old page's math: exact sums, the total to the whole shekel
    select coalesce(sum(quotes.num(e -> 'qty') * quotes.num(e -> 'price')), 0)
      into subtotal from jsonb_array_elements(items) as e;
    discount := subtotal * disc_pct * 0.01;
    net      := subtotal - discount;
    vat      := case when show_vat then net * vat_rate else 0 end;
    total    := quotes.round_half_up(net + vat, 0);
    -- the deposit as the events spine plans it (40_events.sql): to the agora
    deposit  := quotes.round_half_up(total * dep_pct * 0.01, 2);
    subtotal := quotes.round_half_up(subtotal, 2);
    discount := quotes.round_half_up(discount, 2);
    net      := quotes.round_half_up(net, 2);
    vat      := quotes.round_half_up(vat, 2);
    by_vert  := null;
  end if;

  return jsonb_build_object(
    'layout',      case when verticals then 'verticals' else 'flat' end,
    'subtotal',    subtotal,
    'discountPct', disc_pct,
    'discount',    discount,
    'net',         net,
    'vatRate',     vat_rate,
    'vat',         vat,
    'total',       total,
    'depositPct',  dep_pct,
    'deposit',     deposit,
    'balance',     total - deposit,
    'byVertical',  by_vert);
end;
$$;

-- Writes the totals onto the row. Recomputes when the content or any total
-- column is written; a write that touches neither (a status flip, a note)
-- leaves the stored totals alone. Without an items array the totals cannot
-- be derived: a fresh row, or new content without lines, has NULL totals;
-- a write of a total alone over such content keeps what was stored.
-- SECURITY DEFINER so the money math needs no grant to any client role: it
-- reads nothing but NEW and OLD, and no client can call it directly.
create or replace function quotes.apply_totals()
returns trigger language plpgsql security definer
set search_path = pg_catalog, quotes
as $$
declare
  t jsonb;
begin
  -- `update of` fires whenever one of these columns is in the SET list; a
  -- write that names one but changes nothing still leaves the totals alone
  if tg_op = 'UPDATE'
     and (new.content, new.subtotal, new.discount_pct, new.final_price, new.vat_rate, new.deposit_pct)
         is not distinct from
         (old.content, old.subtotal, old.discount_pct, old.final_price, old.vat_rate, old.deposit_pct) then
    return new;
  end if;

  t := quotes.compute_totals(new.content);
  if t is null then
    if tg_op = 'INSERT' or new.content is distinct from old.content then
      new.subtotal := null; new.discount_pct := null; new.final_price := null;
      new.vat_rate := null; new.deposit_pct := null;
    else
      new.subtotal := old.subtotal; new.discount_pct := old.discount_pct;
      new.final_price := old.final_price; new.vat_rate := old.vat_rate;
      new.deposit_pct := old.deposit_pct;
    end if;
    return new;
  end if;

  new.subtotal     := (t ->> 'subtotal')::numeric;
  new.discount_pct := (t ->> 'discountPct')::numeric;
  new.final_price  := (t ->> 'total')::numeric;
  new.vat_rate     := (t ->> 'vatRate')::numeric;
  new.deposit_pct  := (t ->> 'depositPct')::numeric;
  return new;
end;
$$;

drop trigger if exists quotes_quotes_totals on quotes.quotes;
create trigger quotes_quotes_totals
  before insert or update of content, subtotal, discount_pct, final_price, vat_rate, deposit_pct
  on quotes.quotes
  for each row execute function quotes.apply_totals();

-- ---------------------------------------------------------------------
--  4) Row-Level Security — read with quotes.view, write with quotes.settings
-- ---------------------------------------------------------------------
alter table quotes.catalog_items enable row level security;
alter table quotes.lead_sources  enable row level security;

drop policy if exists "quotes_catalog_select" on quotes.catalog_items;
drop policy if exists "quotes_catalog_insert" on quotes.catalog_items;
drop policy if exists "quotes_catalog_update" on quotes.catalog_items;
create policy "quotes_catalog_select" on quotes.catalog_items for select to authenticated
  using ((select core.has_permission('quotes.view')));
create policy "quotes_catalog_insert" on quotes.catalog_items for insert to authenticated
  with check ((select core.has_permission('quotes.settings')));
create policy "quotes_catalog_update" on quotes.catalog_items for update to authenticated
  using ((select core.has_permission('quotes.settings')))
  with check ((select core.has_permission('quotes.settings')));

drop policy if exists "quotes_leads_select" on quotes.lead_sources;
drop policy if exists "quotes_leads_insert" on quotes.lead_sources;
drop policy if exists "quotes_leads_update" on quotes.lead_sources;
create policy "quotes_leads_select" on quotes.lead_sources for select to authenticated
  using ((select core.has_permission('quotes.view')));
create policy "quotes_leads_insert" on quotes.lead_sources for insert to authenticated
  with check ((select core.has_permission('quotes.settings')));
create policy "quotes_leads_update" on quotes.lead_sources for update to authenticated
  using ((select core.has_permission('quotes.settings')))
  with check ((select core.has_permission('quotes.settings')));

-- ---------------------------------------------------------------------
--  5) Grants — no delete: removing is archiving. Functions are born revoked
--     (revoke-before-grant, 30_quotes.sql) and stay revoked: only the
--     definer trigger runs the money math, so no client can make the
--     database spend its time on it through the API.
-- ---------------------------------------------------------------------
grant select, insert, update on quotes.catalog_items to authenticated;
grant select, insert, update on quotes.lead_sources  to authenticated;

revoke all on function quotes.num(jsonb) from public, anon, authenticated;
revoke all on function quotes.truthy(jsonb, boolean) from public, anon, authenticated;
revoke all on function quotes.round_half_up(numeric, integer) from public, anon, authenticated;
revoke all on function quotes.compute_totals(jsonb) from public, anon, authenticated;
revoke all on function quotes.apply_totals() from public, anon, authenticated;
