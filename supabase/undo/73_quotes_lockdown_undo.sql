-- =====================================================================
--  Takes back 73_quotes_lockdown.sql, for a client reverted to the one before
--  it: that page writes contracts and every column of a quote directly.
--
--  Not a schema file: nothing runs it but a person, by hand, when the client is
--  rolled back (supabase/README.md). Everything else of the shared quote stays.
--  Then `notify pgrst, 'reload schema'`. To close the door again, run 73.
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

commit;
