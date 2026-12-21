-- LOCAL-ONLY. Applied by tool/local_stack.sh after `supabase db reset`; never
-- part of the migrations or the cloud project.
-- Migration 0003 pins listings.photo_url to the CLOUD project's https host, so a
-- listing with a photo would be rejected locally. This recreates only that
-- policy with the same checks, but the allowlist is the local storage URL:
-- http(s)? host 127.0.0.1 / localhost / 10.0.2.2 (Android emulator) on port 54321,
-- the public listing-photos path, a safe character set, no '..', length <= 500.
drop policy if exists listings_insert on public.listings;
create policy listings_insert on public.listings
  for insert to anon, authenticated
  with check (
    status = 'open'
    and is_demo = false
    and lat between -90 and 90
    and lng between -180 and 180
    and length(title) <= 120
    and (
      photo_url is null
      or (
        length(photo_url) <= 500
        and photo_url ~ '^http://(127\.0\.0\.1|localhost|10\.0\.2\.2):54321/storage/v1/object/public/listing-photos/[A-Za-z0-9._/-]+$'
        and photo_url !~ '\.\.'
      )
    )
  );
