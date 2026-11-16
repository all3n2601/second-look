-- Second Look: nearby search and listing photos.

-- nearby_listings(category, lat, lng, radius) -> open listings of that
-- category within the radius, nearest first.
-- security invoker: runs as the caller, so the listings_select_open RLS
-- policy still applies (only open listings are ever visible). The ST_DWithin
-- and ST_Distance expressions repeat the indexed expression from
-- listings_geog_idx (0001) exactly, so the gist index can be used.
create or replace function public.nearby_listings(
  p_category text,
  p_lat      double precision,
  p_lng      double precision,
  p_radius_m double precision default 3000
)
returns table (
  id          uuid,
  title       text,
  photo_url   text,
  category_id text,
  lat         double precision,
  lng         double precision,
  is_demo     boolean,
  distance_m  double precision
)
language sql
stable
security invoker
set search_path = public, extensions, pg_temp
as $$
  select
    l.id,
    l.title,
    l.photo_url,
    l.category_id,
    l.lat,
    l.lng,
    l.is_demo,
    st_distance(
      st_setsrid(st_makepoint(l.lng, l.lat), 4326)::geography,
      st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography
    ) as distance_m
  from public.listings l
  where l.status = 'open'
    and l.category_id = p_category
    and p_lat between -90 and 90
    and p_lng between -180 and 180
    and st_dwithin(
      st_setsrid(st_makepoint(l.lng, l.lat), 4326)::geography,
      st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography,
      least(greatest(p_radius_m, 0), 50000)
    )
  order by distance_m, l.created_at desc
  limit 50;
$$;

revoke all on function public.nearby_listings(text, double precision, double precision, double precision) from public;
grant execute on function public.nearby_listings(text, double precision, double precision, double precision)
  to anon, authenticated;

-- Listing photos: public read, 2 MB, images only. The app downscales to
-- 1024 px JPEG before upload.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'listing-photos',
  'listing-photos',
  true,
  2097152,
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do update
  set public = excluded.public,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- Anyone may add a photo to this bucket and nothing else: no select policy
-- (the bucket is public, so object URLs are served without one, and clients
-- cannot list it), no update or delete policy (uploads are write-once; the
-- app uses a random file name per upload).
drop policy if exists listing_photos_insert on storage.objects;
create policy listing_photos_insert on storage.objects
  for insert to anon, authenticated
  with check (bucket_id = 'listing-photos');
