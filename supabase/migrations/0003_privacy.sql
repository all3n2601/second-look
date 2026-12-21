-- Second Look: privacy hardening for the swap board.
--
-- 1. device_id is no longer readable by clients. The anon key ships inside the
--    app, so anyone holding it could otherwise read every lister's device id
--    from `listings` (and match it against claims or diversions).
-- 2. listings.photo_url can only point into a Supabase project's listing-photos
--    bucket (or be empty), so the board cannot be used to point viewers'
--    image loads at an arbitrary host.
--
-- Clients keep exactly what the app uses: insert a listing (returning its id),
-- read the non-sensitive columns of open listings, and call the nearby_listings
-- and claim_listing functions.

-- Start from nothing for the client roles. Supabase's default privileges grant
-- them everything on new tables; RLS blocks update and delete today, but
-- TRUNCATE and TRIGGER are not covered by RLS, so take them away too.
revoke all on table public.listings from anon, authenticated;

-- Insert stays (id, status defaults and created_at need no privilege; the
-- listings_insert policy below still checks every row).
grant insert on table public.listings to anon, authenticated;

-- Column-level select: everything except device_id. `insert ... returning id`
-- and the nearby_listings function (security invoker, so it runs with these
-- privileges) only touch these columns. The listings_select_open policy still
-- limits rows to status = 'open'.
grant select (
  id, title, photo_url, category_id, lat, lng, status, is_demo, created_at
) on table public.listings to anon, authenticated;

-- claim_listing is security definer and runs as the table owner, so it is not
-- affected by the revoke above and still reads and updates device_id and
-- status. seed.sql also runs as the owner.

-- Policy comments (the policies themselves are in 0001).
comment on policy listings_select_open on public.listings is
  'Clients see open listings only, and only the granted non-sensitive columns '
  '(device_id is not readable; see 0003).';

-- listings_insert, tightened: same checks as 0001 plus photo_url must be empty
-- or match an anchored pattern: https, a *.supabase.co project host (project
-- refs are 20 lowercase letters and digits), the public listing-photos path,
-- then only letters, digits, dot, underscore, slash and hyphen. That rules out
-- other hosts, userinfo (@), ports, query strings, fragments, spaces and
-- percent-encoding; '..' segments are rejected separately. It still permits
-- another Supabase project's host. To pin it to this project, replace
-- `[a-z0-9]{20}` below with the exact project ref before `supabase db push`
-- (see supabase/README.md). The app's own uploads (getPublicUrl) have exactly
-- this shape; test/data/listing_photo_url_test.dart runs this pattern.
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
        and photo_url ~ '^https://fldyadktabmkosfmmyrq\.supabase\.co/storage/v1/object/public/listing-photos/[A-Za-z0-9._/-]+$'
        and photo_url !~ '\.\.'
      )
    )
  );
comment on policy listings_insert on public.listings is
  'Clients may add an open, non-demo listing with valid coordinates, a title '
  'up to 120 characters and a photo_url that is null or an https URL into a '
  'Supabase project''s listing-photos bucket (anchored pattern).';
