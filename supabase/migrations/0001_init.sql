-- Second Look: initial schema. Anonymous, device-keyed (no auth accounts).
create extension if not exists postgis;

create table public.listings (
  id          uuid primary key default gen_random_uuid(),
  device_id   text not null,
  title       text not null,
  photo_url   text,
  category_id text not null,
  lat         double precision not null,
  lng         double precision not null,
  status      text not null default 'open' check (status in ('open', 'claimed')),
  is_demo     boolean not null default false,
  created_at  timestamptz not null default now()
);

create table public.claims (
  id         uuid primary key default gen_random_uuid(),
  listing_id uuid not null references public.listings (id) on delete cascade,
  device_id  text not null,
  created_at timestamptz not null default now(),
  constraint claims_listing_device_key unique (listing_id, device_id)
);

create table public.diversions (
  id          uuid primary key default gen_random_uuid(),
  device_id   text not null,
  tier        text not null,
  category_id text not null,
  kg          double precision not null check (kg >= 0),
  co2e_kg     double precision not null check (co2e_kg >= 0),
  created_at  timestamptz not null default now()
);

-- PostGIS index on the listing location (lng, lat order).
create index listings_geog_idx on public.listings
  using gist ((st_setsrid(st_makepoint(lng, lat), 4326)::geography));
create index listings_status_idx on public.listings (status);
create index claims_listing_idx on public.claims (listing_id);

-- Row level security.
alter table public.listings   enable row level security;
alter table public.claims     enable row level security;
alter table public.diversions enable row level security;

create policy listings_select_open on public.listings
  for select to anon, authenticated using (status = 'open');
create policy listings_insert on public.listings
  for insert to anon, authenticated
  with check (
    status = 'open'
    and is_demo = false
    and lat between -90 and 90
    and lng between -180 and 180
    and length(title) <= 120
  );
create policy diversions_insert on public.diversions
  for insert to anon, authenticated with check (true);
-- No update/delete policies: clients cannot change or remove rows directly.
-- claims has NO client policies at all: claim_listing() (security definer, runs
-- as the table owner) is the only way to create a claim, so claims can never
-- disagree with listings.status and a direct insert cannot be used to probe
-- the unique constraint.
revoke insert, update, delete on public.claims from anon, authenticated;

-- claim_listing(listing_id, device_id) -> text
-- Inserts the claim and flips listings.status to 'claimed' in one transaction.
-- The listing row is locked (for update) so two devices cannot both win, and
-- unique (listing_id, device_id) makes a repeat claim by one device harmless.
-- Return value (the client maps it to its claimed / alreadyClaimed result):
--   'claimed'         this call created the claim and closed the listing
--   'already_claimed' this device already holds a claim on the listing (no change)
--   'unavailable'     listing is not open (someone else claimed it first)
--   'not_found'       no such listing
create or replace function public.claim_listing(listing_id uuid, device_id text)
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_status   text;
  v_inserted integer;
begin
  select l.status into v_status
    from public.listings l
   where l.id = claim_listing.listing_id
   for update;

  if not found then
    return 'not_found';
  end if;

  if exists (
    select 1 from public.claims c
     where c.listing_id = claim_listing.listing_id
       and c.device_id = claim_listing.device_id
  ) then
    return 'already_claimed';
  end if;

  if v_status <> 'open' then
    return 'unavailable';
  end if;

  insert into public.claims (listing_id, device_id)
  values (claim_listing.listing_id, claim_listing.device_id)
  on conflict on constraint claims_listing_device_key do nothing;
  get diagnostics v_inserted = row_count;

  if v_inserted = 0 then
    return 'already_claimed';
  end if;

  update public.listings l set status = 'claimed'
   where l.id = claim_listing.listing_id;

  return 'claimed';
end;
$$;

revoke all on function public.claim_listing(uuid, text) from public;
grant execute on function public.claim_listing(uuid, text) to anon, authenticated;
