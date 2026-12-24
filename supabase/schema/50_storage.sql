-- =====================================================================
--  Lev Yam platform — STORAGE posture (repo source of truth, H7 2026-07-15;
--  the signed file, shared-quote stage 6, 2026-12-23)
--  Idempotent; safe to re-run in the Supabase SQL editor.
--
--  One private bucket: quotes-docs — signed contracts as files: the PDF/HTML
--  snapshots imported from the legacy quotes app, and the signed file Lev Yam
--  uploads when a contract is signed on paper (68_quotes_signing.sql). Legal
--  records, so (ARCHITECTURE.md §2 "sensitive artifacts get the strictest
--  storage"):
--    * read only by a holder of quotes.contracts AND quotes.view — the same
--      pair that reads the signing record (a signed file is the whole quote);
--    * written only as a new file, by the same pair, at
--      '<quote id>/signed-<13-digit ms>.<pdf|jpg|png>', for a quote whose
--      contract exists and is not signed yet; a PDF, JPEG or PNG of up to 10 MB;
--    * never overwritten or deleted by a client: there is no update or delete
--      policy (an upsert needs one, so it is refused too). Only service_role
--      (dashboard, Edge Functions) reaches past these.
--  Policies live HERE (and supabase/tests/rls_matrix.sql checks them) — never
--  in the dashboard. Each is scoped to bucket_id = 'quotes-docs'; the public
--  events-public bucket (58_events_public.sql) carries its own.
-- =====================================================================

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('quotes-docs', 'quotes-docs', false, 10485760, array['application/pdf', 'image/jpeg', 'image/png'])
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "quotes_docs_select" on storage.objects;
create policy "quotes_docs_select" on storage.objects for select to authenticated
  using (bucket_id = 'quotes-docs'
         and (select core.has_permission('quotes.contracts'))
         and (select core.has_permission('quotes.view')));

drop policy if exists "quotes_docs_insert" on storage.objects;
create policy "quotes_docs_insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'quotes-docs'
              and (select core.has_permission('quotes.contracts'))
              and (select core.has_permission('quotes.view'))
              and name ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/signed-[0-9]{13}\.(pdf|jpg|png)$'
              -- compared as text: a name is never cast, whatever it holds
              and exists (select 1 from quotes.contracts c
                          where c.quote_id::text = split_part(objects.name, '/', 1) and c.status <> 'signed'));
