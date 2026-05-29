-- 0004_personal_sync_storage.sql — Spendwise
-- Personal-data sync uses a private, per-user Supabase Storage bucket holding
-- each device's SQLite snapshot. Peers download a snapshot, open it as a second
-- Drift DB, and merge via the EXISTING delta-sync engine (getAllNewX +
-- processSyncLogs) — exactly like the old Google-Drive sync, just on Supabase.
-- This avoids fragile field-by-field JSON mapping of Drift's converter columns
-- (ADR-014). The typed personal mirror tables (0002) remain but are unused for
-- sync (reserved for any future server-side typed needs).
--
-- Object paths are '<user_id>/<clientID>.sqlite'; RLS restricts each user to
-- their own top-level folder.

insert into storage.buckets (id, name, public)
values ('personal-sync', 'personal-sync', false)
on conflict (id) do nothing;

-- storage.objects already has RLS enabled by Supabase; add owner-folder policies.
drop policy if exists personal_sync_select on storage.objects;
create policy personal_sync_select on storage.objects
  for select using (
    bucket_id = 'personal-sync'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists personal_sync_insert on storage.objects;
create policy personal_sync_insert on storage.objects
  for insert with check (
    bucket_id = 'personal-sync'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists personal_sync_update on storage.objects;
create policy personal_sync_update on storage.objects
  for update using (
    bucket_id = 'personal-sync'
    and (storage.foldername(name))[1] = auth.uid()::text
  )
  with check (
    bucket_id = 'personal-sync'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists personal_sync_delete on storage.objects;
create policy personal_sync_delete on storage.objects
  for delete using (
    bucket_id = 'personal-sync'
    and (storage.foldername(name))[1] = auth.uid()::text
  );
