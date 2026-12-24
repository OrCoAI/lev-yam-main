-- =====================================================================
--  Takes back 73_quotes_lockdown.sql, for a client reverted to the one before
--  it: that page writes contracts and every column of a quote directly.
--
--  Not a schema file: nothing runs it but a person, by hand, when the client is
--  rolled back (supabase/README.md). Everything else of the shared quote stays.
--  Then `notify pgrst, 'reload schema'`. To close the door again, run 73.
--
--  That page knows only its own contracts: opening one the database built and
--  saving it would drop its parties, its price and its appendix. So such a contract
--  can be read there and not changed.
--
--  The deploy that carries the reverted client must pass the grant audit: the
--  commit takes back app-src/ alone, removes supabase/schema/73_quotes_lockdown.sql
--  and regenerates the baseline (supabase/README.md, "The way back").
-- =====================================================================
begin;

drop trigger if exists quotes_quotes_client_write on quotes.quotes;
drop trigger if exists quotes_contracts_signed_has_record on quotes.contracts;

revoke insert, update on quotes.quotes from authenticated;   -- 73's column grants
grant insert, update on quotes.quotes to authenticated;
grant insert, update, delete on quotes.contracts to authenticated;

-- as 64 has them: no read comes with a write
drop policy if exists quotes_contracts_insert on quotes.contracts;
drop policy if exists quotes_contracts_update on quotes.contracts;
drop policy if exists quotes_contracts_delete on quotes.contracts;
create policy quotes_contracts_insert on quotes.contracts for insert to authenticated
  with check ((select core.has_permission('quotes.contracts')));
create policy quotes_contracts_update on quotes.contracts for update to authenticated
  using ((select core.has_permission('quotes.contracts')))
  with check ((select core.has_permission('quotes.contracts')));
create policy quotes_contracts_delete on quotes.contracts for delete to authenticated
  using ((select core.has_permission('quotes.contracts')));

-- the function of 73 that a signed-in user could call: the reverted page does not
drop function if exists quotes.set_contract_status(uuid, text);

create or replace function quotes.built_contract_kept()
returns trigger language plpgsql
set search_path = pg_catalog
as $$
begin
  raise exception 'ההסכם הזה נבנה במערכת החדשה ואינו משתנה במסך הזה / أُنشئت هذه الاتفاقية في النظام الجديد ولا تتغير في هذه الشاشة';
end
$$;
revoke all on function quotes.built_contract_kept() from public, anon, authenticated;
drop trigger if exists quotes_contracts_built on quotes.contracts;
create trigger quotes_contracts_built
  before update on quotes.contracts
  for each row when (current_user = 'authenticated' and old.content ->> 'v' = '2')
  execute function quotes.built_contract_kept();

commit;
