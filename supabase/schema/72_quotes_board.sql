-- =====================================================================
--  72_quotes_board.sql — the stage of every quote, its next step and whose turn
--  it is (stage 8 of docs/plans/quotes-shared-document.md; ADR 0091).
--
--  Run AFTER 63 and 71. Re-runnable; nothing is stored.
--
--  quotes.next_step is the ONE place that rule lives. The home list, the
--  calendar, the table and the quote screen show its answer; no screen works it
--  out for itself. The words are the screen's (i18n.ts), by the step's name.
--
--    stage  draft · sent · agreed · signed · deposit · paid · declined · expired
--           ('signed' and 'deposit' are read from the contract and the payments;
--           the six stored status values stay)
--    who    us        Lev Yam's turn: the quote is on the to-do list
--           customer  the customer's
--           later     nobody's now; it comes back by itself on a day
--           done      nothing is left
--           none      not active
--           A request that waits for the owner's approval (69) goes before all of it.
--    gap    the customer has another version than Lev Yam sees, or null:
--           changed   it was changed since it was published (68)
--           unseen    a new version was published and they have not opened it on their
--                     link. A first version has nothing older to be mistaken for.
--    seen   the latest version the customer opened on the link
--    rev    a mark that moves with anything the quote's screens show: they ask for
--           the board every few seconds and read the rest again only when it moved
-- =====================================================================

-- What the customer wrote that Lev Yam has not answered or marked handled, and
-- the requests not decided (talk.ts, waitingCount, counts the same).
create or replace function quotes.unseen(p_quote uuid)
returns integer language sql stable
set search_path = pg_catalog, quotes
as $$
  select ((select count(*) from quotes.comments c
           left join quotes.comment_threads t on t.quote_id = c.quote_id and t.anchor = c.anchor
           where c.quote_id = p_quote and c.side = 'customer'
             and (t.handled_at is null or c.created_at >= t.handled_at))
        + (select count(*) from quotes.change_requests r where r.quote_id = p_quote and r.status = 'pending'))::integer
$$;

-- What the screens of one quote show, as one mark. Counts and stamps, never the
-- values: an opaque text for any holder of quotes.view, the money's rows included.
create or replace function quotes.rev(q quotes.quotes)
returns text language sql stable
set search_path = pg_catalog, quotes
as $$
  select md5(concat_ws('|', q::text,
    (select concat_ws(',', c.id, c.status, c.updated_at) from quotes.contracts c where c.quote_id = q.id),
    (select concat_ws(',', l.enabled, l.created_at, l.replaced_at, l.seen_version, l.seen_at) from quotes.share_links l where l.quote_id = q.id),
    (select concat_ws(',', count(*), max(v.version)) from quotes.quote_versions v where v.quote_id = q.id),
    (select concat_ws(',', count(*), max(a.created_at)) from quotes.approvals a where a.quote_id = q.id),
    (select concat_ws(',', count(*), max(c.id)) from quotes.comments c where c.quote_id = q.id),
    (select string_agg(concat_ws(',', t.anchor, t.resolved, t.handled_at), ';' order by t.anchor) from quotes.comment_threads t where t.quote_id = q.id),
    (select string_agg(concat_ws(',', r.id, r.status), ';' order by r.id) from quotes.change_requests r where r.quote_id = q.id),
    (select concat_ws(',', count(*), count(p.voided_at), max(p.created_at)) from quotes.payments p where p.quote_id = q.id),
    (select concat_ws(',', count(*), count(x.voided_at), max(x.created_at)) from quotes.expenses x where x.quote_id = q.id),
    (select concat_ws(',', count(*), count(a.decided_at), max(a.created_at)) from quotes.amendments a where a.quote_id = q.id)))
$$;

-- p_money: the caller may see amounts received (finance.view).
create or replace function quotes.next_step(q quotes.quotes, p_money boolean)
returns jsonb language plpgsql stable
set search_path = pg_catalog, quotes
as $$
declare
  today    date := quotes.local_today();
  lines    boolean := coalesce(jsonb_typeof(q.content -> 'items') = 'array' and jsonb_array_length(q.content -> 'items') > 0, false);
  old_form boolean := quotes.is_old_form(q.content, q.status);
  c        quotes.contracts;
  signed   boolean;
  sharing  boolean := (select s.sharing_enabled from quotes.settings s where s.id);
  ver      integer := quotes.latest_version(q.id);
  agreed   boolean := quotes.is_agreed(q.id);
  link     quotes.share_links;
  no_link  boolean;
  us       boolean;
  them     boolean;
  got      numeric;
  dep      numeric;
  n        integer := quotes.unseen(q.id);
  stage    text;
  who      text := 'us';
  step     text;
  late     boolean := false;
  amount   numeric;
  day      date;
  changed  boolean := false;
  has_cost boolean;
begin
  select * into c from quotes.contracts k where k.quote_id = q.id;
  select * into link from quotes.share_links l where l.quote_id = q.id;
  -- with sharing off for everyone the link is no step: the customer answers by phone (65)
  no_link := sharing and not coalesce(link.enabled, false);
  signed := coalesce(c.status = 'signed', false);
  got := quotes.received(q.id);
  stage := case
    when q.status in ('declined', 'expired', 'paid') then q.status
    -- an old contract could be signed while its quote still said 'sent'
    when signed then case when got > 0 then 'deposit' else 'signed' end
    when q.status = 'approved' then 'agreed'
    -- the sweep (65, auto_expire) runs when the home opens; a link can be read before it
    when q.status = 'sent' and q.valid_until < today then 'expired'
    else q.status end;
  -- a published quote still open to change: whatever Lev Yam wrote since is not what the customer reads
  if ver is not null and not q.archived and stage in ('sent', 'agreed', 'expired') then
    changed := not lines or quotes.unpublished_changes(q.id);
  end if;

  if q.archived then
    who := 'none'; step := 'archived';
  elsif stage = 'declined' then
    who := 'none'; step := 'declined';
  elsif stage = 'paid' then
    if got > q.final_price and quotes.by_payments(q) then
      -- an approved update left the total under what was received (69)
      step := 'refund'; amount := got - q.final_price;
    -- done only when Lev Yam closed it (71, ADR 0099)
    elsif q.closed_at is not null then
      who := 'done'; step := 'done';
    else
      has_cost := old_form or exists (select 1 from quotes.expenses x where x.quote_id = q.id and x.voided_at is null);
      if q.event_date > today then
        who := 'later'; day := q.event_date;
        step := case when has_cost then 'close_later' else 'expenses_later' end;
      else
        step := case when has_cost then 'close' else 'expenses' end;
      end if;
    end if;

  elsif q.paid_before is not null then
    -- an old quote, paid by hand and updated since: what the update added is still to come in
    step := 'extra'; amount := q.final_price - got;

  elsif old_form then
    -- no payments are recorded on it: it is marked paid by hand after the event
    if stage = 'expired' then
      who := 'none'; step := 'expired_old';
    elsif stage = 'draft' then
      if q.event_date < today then who := 'none'; step := 'date_passed'; else step := 'old_draft'; end if;
    elsif stage = 'sent' then
      who := 'customer'; step := 'old_sent';
    elsif q.event_date > today then
      who := 'later'; step := 'collect_later'; day := q.event_date; amount := q.final_price;
    else
      step := 'collect_old'; amount := q.final_price; day := q.event_date; late := q.event_date < today;
    end if;

  elsif stage in ('signed', 'deposit') then
    dep := quotes.planned_deposit(q);
    -- (one that was recorded and then given back whole is not asked for again: what is left is the balance)
    if dep > 0 and got = 0 and quotes.received(q.id, 'deposit') = 0 then
      step := 'deposit'; amount := dep;
      day := quotes.deposit_due(q.id);
      -- a plan made before 63 may be due after the event itself
      late := day < today or q.event_date < today;
    elsif quotes.received(q.id, 'balance') > 0 then
      step := 'extra'; amount := q.final_price - got;
    else
      -- the balance is Lev Yam's from the event day, and late from the day after
      amount := q.final_price - got;
      day := q.event_date;
      if q.event_date > today then
        who := 'later'; step := 'collect_later';
      else
        step := 'balance'; late := q.event_date < today;
      end if;
    end if;

  elsif stage = 'expired' then
    day := q.valid_until;
    -- nothing to extend once the event's own day is gone
    if q.event_date < today then who := 'none'; step := 'date_passed'; else step := 'extend'; end if;
  elsif n > 0 then
    step := 'answer';

  elsif stage = 'agreed' then
    if c.id is null then
      step := 'contract';
    elsif ver is not null and not agreed then
      -- no door leads here (67); sign_blocker would raise, and take every other quote's answer with it
      step := 'approve';
    elsif changed then
      -- publishing asks for a validity that has not passed
      if q.valid_until < today then step := 'extend'; day := q.valid_until; else step := 'publish_update'; end if;
    elsif quotes.sign_blocker(c) is not null then
      step := 'contract_fix';
    elsif q.event_date <= today then
      -- it took place, or does today, unsigned: no payment can be recorded until it is signed
      step := 'sign_now'; day := q.event_date; late := q.event_date < today;
    elsif ver is not null and no_link then
      step := 'link';
    else
      who := 'customer'; step := 'sign';
    end if;

  -- a draft, or sent and waiting
  elsif q.event_date < today then
    step := 'date_change'; day := q.event_date;
  elsif not lines then
    step := 'build';
  elsif q.valid_until < today then
    step := 'extend'; day := q.valid_until;
  elsif ver is null then
    step := 'publish';
  elsif changed then
    step := 'publish_update';
  else
    select coalesce(bool_or(a.side = 'owner'), false), coalesce(bool_or(a.side = 'customer'), false) into us, them
    from quotes.approvals a where a.quote_id = q.id and a.version = ver;
    if not them and no_link then
      step := 'link';
    elsif sharing and not them and coalesce(link.seen_version, 0) < ver then
      step := 'send';
    elsif not us then
      step := case when them then 'approve_last' else 'approve' end;
    else
      who := 'customer'; step := 'approve_customer'; day := q.valid_until;
    end if;
  end if;

  return jsonb_build_object('id', q.id, 'stage', stage, 'who', who, 'step', step, 'late', coalesce(late, false), 'unseen', n,
                            'day', day, 'amount', case when p_money then amount end, 'version', ver,
                            -- both sides approved it: the statuses offered by hand follow (67)
                            'agreed', agreed,
                            'gap', case
                              -- closed, or its day has passed: nothing is published to them any more
                              when who = 'none' then null
                              when changed then 'changed'
                              when stage in ('sent', 'agreed', 'expired') and sharing and link.enabled
                                   and ver > 1 and coalesce(link.seen_version, 0) < ver then 'unseen'
                            end,
                            'seen', link.seen_version,
                            'rev', quotes.rev(q));
end
$$;

-- A request that waits is the owner's to decide, and everybody else's to wait for: it takes the step's place.
create or replace function quotes.waiting_step(p_next jsonb, p_waits boolean, p_approver boolean)
returns jsonb language sql stable
set search_path = pg_catalog, quotes
as $$
  select p_next || case when p_waits and p_next ->> 'who' <> 'none'
    then jsonb_build_object('who', case when p_approver then 'us' else 'later' end,
                            'step', case when p_approver then 'approve_change' else 'change_waits' end,
                            'late', false, 'day', null, 'amount', null)
    else '{}' end
$$;

-- Every quote, or one. Needs quotes.view.
create or replace function quotes.board(p_quote uuid default null)
returns jsonb language plpgsql stable security definer
set search_path = pg_catalog, quotes, core
as $$
declare
  money boolean;
  boss  boolean;
begin
  perform core.require('quotes.view');
  boss := core.has_permission('quotes.approve_changes');
  money := core.has_permission('finance.view');
  return coalesce((
    select jsonb_agg(quotes.waiting_step(quotes.next_step(q, money), a.id is not null, boss))
    from quotes.quotes q
    left join quotes.amendments a on a.quote_id = q.id and a.state = 'pending'     -- one at most (69)
    where p_quote is null or q.id = p_quote), '[]');
end
$$;

revoke all on function quotes.unseen(uuid) from public, anon, authenticated;
revoke all on function quotes.rev(quotes.quotes) from public, anon, authenticated;
revoke all on function quotes.next_step(quotes.quotes, boolean) from public, anon, authenticated;
revoke all on function quotes.waiting_step(jsonb, boolean, boolean) from public, anon, authenticated;
revoke all on function quotes.board(uuid) from public, anon, authenticated;
grant execute on function quotes.board(uuid) to authenticated;
