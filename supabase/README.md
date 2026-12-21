# Supabase backend

Contains the schema, demo seed and the `identify` and `recipes` edge functions. Recorded as deployed to project `fldyadktabmkosfmmyrq` (migrations 0001 to 0003, seed, both functions with `--no-verify-jwt`); that deployment and the live checks below were not re-run when these docs were last refreshed. Both functions call an OpenAI-compatible chat-completions endpoint (a hosted 9router) through `functions/_shared/llm.ts`, with the secrets `ROUTER_BASE_URL`, `ROUTER_API_KEY` and `ROUTER_MODEL` (default `cc/claude-haiku-4-5-20251001`); the commands below are the one-time setup.

Layout:

- `migrations/0001_init.sql`: PostGIS, tables `listings` / `claims` / `diversions`, RLS, `claim_listing` RPC. Clients can insert `listings` (open, non-demo, valid coordinates, title up to 120 chars) and `diversions`; `claims` has no client access at all, so `claim_listing` is the only way to claim.
- `migrations/0002_nearby.sql`: `nearby_listings(p_category, p_lat, p_lng, p_radius_m default 3000)` RPC (open listings of one category within the radius, nearest first, max 50, radius capped at 50 km; `security invoker` so RLS applies; uses PostGIS `ST_DWithin` on the same `geography` expression as `listings_geog_idx`), plus the public `listing-photos` storage bucket (2 MB, jpeg/png/webp) with an anon insert-only policy.
- `migrations/0003_privacy.sql`: clients can no longer read `listings.device_id`. It revokes all table privileges on `public.listings` from `anon` / `authenticated`, grants back `insert` and a column-level `select` on `id, title, photo_url, category_id, lat, lng, status, is_demo, created_at` (RLS still limits rows to open listings), and tightens `listings_insert` so `photo_url` must be null or match an anchored regex: `^https://[a-z0-9]{20}\.supabase\.co/storage/v1/object/public/listing-photos/[A-Za-z0-9._/-]+$` and contain no `..` (500 characters at most). That confines the host to `*.supabase.co` project hosts and rules out userinfo, ports, query strings, fragments, spaces and percent-encoding. The app's own uploaded URL (`getPublicUrl`) has exactly this shape (`test/data/listing_photo_url_test.dart` runs the pattern from the migration file). `nearby_listings` (security invoker) never touches `device_id`, so it keeps working under the column grants; `claim_listing` is security definer and runs as the table owner, so it still reads and updates `device_id` and `status`. The app inserts with `.select('id')` only (never `select *`), which the column grant allows.
- `seed.sql`: 25 DEMO listings near Northeastern (`is_demo = true`, `device_id = 'demo-seed'`).
- `functions/identify/`: `validate.ts` (contract check, including kind/category consistency against the rules), `handler.ts` (testable core), `index.ts` (model call via `_shared/llm.ts` and `Deno.serve`).
- `functions/recipes/`: `POST { item_name, days_left }` (`days_left` an integer 0 to 365 or null, otherwise 400) -> `{ recipes: [{ title, steps }] }`. `validate.ts` (`validateRecipes`: keeps only fully conforming recipes, 2 to 3 of them, title up to 80 chars and steps up to 240 chars (the prompt asks for 60 and 160, so the server is a little looser), at least 2 steps with more than 6 cut to the first 6, otherwise `[]`), `handler.ts` (testable core: 405 non-POST, 413 over 4 KB, 400 bad body, otherwise always 200 with `{ recipes: [] }` on any model failure), `index.ts` (model call via `_shared/llm.ts`, `max_tokens` 1000; the item name arrives from a model reading a photo, so the prompt treats it as untrusted data and it is sent only as a JSON string value).
- `functions/_shared/extract_json.ts`: model reply parsing (first JSON object, tolerates fences and prose), used by both functions.
- `functions/_shared/disposal_rules.json`: copy of `assets/disposal_rules.json`. Refresh with `tool/sync_rules.sh` whenever the rules change, before deploying.

## Tests (no network, no keys)

```sh
brew install deno
deno test supabase/functions/
```

## One-time setup

1. Create a project at https://supabase.com/dashboard (note the project ref, the anon key and the DB password).
2. Install the CLI (`brew install supabase/tap/supabase`), then from the repo root:

```sh
supabase login
supabase link --project-ref <PROJECT_REF>
supabase db push                       # applies migrations 0001, 0002 and 0003
```

   **Optional, recommended: pin the photo URL pattern to your project** before `supabase db push`. The shipped regex still permits another Supabase project's host. In `supabase/migrations/0003_privacy.sql` replace `[a-z0-9]{20}` with your exact project ref, for example `abcdefghij0123456789` (one-line edit; the project ref is the part of `https://<ref>.supabase.co` before the dot). A project on a custom domain needs its host written into the pattern instead.

3. Seed the demo listings: open the dashboard SQL editor and run `supabase/seed.sql` (or `psql "<DB connection string>" -f supabase/seed.sql`).
4. Set the model-router secrets (type them yourself; do not commit them) and deploy:

```sh
tool/sync_rules.sh
supabase secrets set ROUTER_BASE_URL=<https://your-router/v1> ROUTER_API_KEY=<your key> ROUTER_MODEL=cc/claude-haiku-4-5-20251001
supabase functions deploy identify
supabase functions deploy recipes
```

The functions are invoked with the project's anon key as a bearer token. Put `SUPABASE_URL` and the anon key in the app's config.

**Pick one key option before you deploy (this decides whether scans work at all).** Edge Functions deploy with `verify_jwt = true` by default, which only accepts a key that is a JWT. A Supabase project created recently may show only the new `sb_publishable_...` keys, and those are not JWTs, so the gateway answers every call with `401` and every scan ends in the Result screen's "Can't reach the scanner right now" banner. Either:

- **Use the legacy anon JWT key.** In the dashboard open Project Settings, API Keys, "Legacy anon, service_role API keys" and copy the `anon` key (it starts with `eyJ`). Use it as `SUPABASE_ANON_KEY` in the app and in the curl checks. Never use the `service_role` key. Or
- **Deploy both functions without JWT verification**, as a conscious choice: `supabase functions deploy identify --no-verify-jwt` and `supabase functions deploy recipes --no-verify-jwt`. The client key is public by design, so the gateway check adds little here; the real protection is the input caps in the functions and the spend limit on the router key (next step). Anyone who finds the function URL can call it either way.

This repo deliberately does not commit `supabase/config.toml` and does not weaken JWT verification itself; the choice is yours.

**Before the repo or the app is public: set a spend or rate limit on the key the router uses for these models** (in the router dashboard or the upstream provider console). `identify` and `recipes` have no per-user rate limit, so anyone holding the public client key can spend your model credit; the spend limit is the only cap.

## Verify live

Photo of AA batteries (use any small JPEG under 1.5 MB, e.g. a resized phone photo):

```sh
IMG=$(base64 < aa_batteries.jpg | tr -d '\n')
curl -sS -X POST "https://<PROJECT_REF>.supabase.co/functions/v1/identify" \
  -H "Authorization: Bearer <ANON_KEY>" -H "Content-Type: application/json" \
  -d "{\"image_base64\":\"$IMG\",\"mime\":\"image/jpeg\"}"
```

Expected: HTTP 200 with JSON containing `"category_id":"battery_alkaline"` and `"confidence"` of 0.6 or higher.

If you instead get **HTTP 401** with a body like `{"code":401,"message":"Invalid JWT"}`, the key you passed is not a JWT (typically an `sb_publishable_...` key) and the function was deployed with JWT verification on: switch to the legacy anon key or redeploy with `--no-verify-jwt` (see "One-time setup"). The app maps 401, 403, 429 and 5xx to the "Can't reach the scanner right now" banner, so a 401 shows up there, not as "We couldn't tell what that is".

Oversized body (2 MB):

```sh
head -c 2000000 /dev/zero | base64 | tr -d '\n' > /tmp/big.b64
curl -sS -o /dev/null -w "%{http_code}\n" -X POST "https://<PROJECT_REF>.supabase.co/functions/v1/identify" \
  -H "Authorization: Bearer <ANON_KEY>" -H "Content-Type: application/json" \
  --data-binary "{\"image_base64\":\"$(cat /tmp/big.b64)\",\"mime\":\"image/jpeg\"}"
```

Expected: `413`.

### Verify `recipes` live (not yet run: no project or key existed when it was written)

```sh
curl -sS -X POST "https://<PROJECT_REF>.supabase.co/functions/v1/recipes" \
  -H "Authorization: Bearer <ANON_KEY>" -H "Content-Type: application/json" \
  -d '{"item_name":"bananas","days_left":2}'
```

Expected: HTTP 200 and `{"recipes":[...]}` with 2 to 3 recipes, each with a short title and 2 to 6 short steps. Also check: a GET gives `405`, `{"item_name":""}` gives `400`, a body over 4 KB gives `413`, and with the router secrets unset the response is still `200` with `{"recipes":[]}` (the app then shows a plain tip). `supabase functions logs recipes` shows why you only ever get empty lists.

The app waits 8 s for `recipes`; if live calls regularly take longer than that, raise `ScanApi`'s timeout or lower `max_tokens` (currently 1000) in `recipes/index.ts`.

If the key is missing or the model misbehaves, `identify` still returns 200 with `kind: "unknown"`, `confidence: 0` (the app then opens the manual picker). Check `supabase functions logs identify` if you only ever see unknowns.

## `claim_listing` RPC

`rpc('claim_listing', params: {'listing_id': <uuid>, 'device_id': <text>})` returns a text value:

| Value | Meaning |
| --- | --- |
| `claimed` | this call created the claim and closed the listing |
| `already_claimed` | this device already claimed it (no change) |
| `unavailable` | listing already claimed by someone else |
| `not_found` | no such listing |

## `nearby_listings` RPC and listing photos

`rpc('nearby_listings', params: {'p_category': <text>, 'p_lat': <float>, 'p_lng': <float>, 'p_radius_m': <float, optional>})` returns rows `id, title, photo_url, category_id, lat, lng, is_demo, distance_m` for open listings, nearest first. Claimed listings never appear (the `listings_select_open` policy plus the `status = 'open'` filter).

Photos go to the public bucket `listing-photos` under `<random uuid>.jpg` (no device id or folder in the path). Listing coordinates are rounded to 3 decimals (about 100 m) by the app before the insert. Anon can insert only (no list, update or delete); reads are served from the public URL. The app downscales to 1024 px JPEG first, and creates the listing without a photo if the upload fails.

### Verify live (after `supabase db push`)

```sql
-- as the SQL editor (or any role): 25 demo rows near Northeastern are seeded.
select title, round(distance_m) from nearby_listings('<a category id from the seed>', 42.3398, -71.0892);
-- claim one and confirm it drops out:
select claim_listing('<listing uuid>', 'verify-device');   -- claimed
select count(*) from nearby_listings('<same category>', 42.3398, -71.0892);  -- one fewer
```

Then in the app: Scan an item whose category has demo listings, open Give, claim a row (it disappears), and use "List yours" to add one (it appears after you return).

### What was and was not tested locally

**Migration 0003** was applied on top of 0001, 0002 and `seed.sql` on a throwaway local Postgres 17 with roles `anon` / `authenticated` and Supabase-style default privileges (all on new tables). As `anon` and `authenticated`: `select *` and `select device_id` on `listings` fail with "permission denied"; selecting the nine granted columns works and returns open rows only; `nearby_listings` returns the nearest demo rows; `insert ... returning id` (what the app does) works with a null photo and with an `https://.../storage/v1/object/public/listing-photos/...` URL; inserts whose `photo_url` is another host, a look-alike host, has userinfo, a port, a query string, a fragment, `..`, percent-encoding, an `http://` scheme or a `javascript:` scheme are rejected by the policy (the regex was also run in Postgres, where `\.` and the character class behave as intended; 21 URL cases, 2 accepted and 19 rejected, as expected), as are demo, claimed-status and over-long-title inserts; `update`, `delete` and `truncate` are denied; `claim_listing` returns `claimed`, `already_claimed` and `unavailable` correctly (it reads `device_id` as the owner); re-running 0003 is a no-op. Not tested: real PostGIS (stand-ins, see below), and PostgREST itself (the app's `.insert(...).select('id').single()` is expected to work because it only returns `id`; verify with the app after `db push`). Existing deployments need `supabase db push` for 0003.

Earlier migrations (0001, 0002):

Tested on a throwaway local Postgres 17 with roles `anon` / `authenticated`: 0001 (minus `create extension postgis` and the gist index) plus 0002 applied cleanly; as `anon`, `nearby_listings` returned only open listings of the category within the radius, nearest first, honoured a 500 m radius, returned nothing for out-of-range coordinates, clamped a huge radius, and dropped a listing right after `claim_listing` closed it; the bucket row had the intended limits; `anon` could insert into `storage.objects` for `listing-photos` and was rejected for another bucket and could not select.

Not tested: **PostGIS is not installed locally**, so those runs used stand-in `geography`/`st_*` functions (spherical distance over a `point`) in place of the real ones. Real `ST_DWithin`/`ST_Distance` semantics, the gist index being used (check with `explain`), and `create extension postgis` placement (`public` vs `extensions` schema; the function's `search_path` includes both) are unverified. The `storage` schema was also a stand-in; the real Supabase Storage upload path (`uploadBinary`, public URL) is unverified.

## Trust model (device id; accounts are optional and not yet used by policies)

The app offers optional email sign-in (Supabase Auth), but no table, policy or function uses `auth.uid()` yet, so the database still cannot tell clients apart. Know what that means:

- `claim_listing(listing_id, device_id)` trusts the `device_id` it is given. Anyone with the public key can claim as any device id.
- `diversions` accepts inserts from any client (`with check (true)`) and clients cannot read it back, so the table is write-only noise if abused.
- `listings` accepts inserts from any client that passes the policy checks (open, non-demo, valid coordinates, title and `photo_url` limits). Clients cannot read `device_id`, update or delete.
- The `listing-photos` bucket accepts anonymous uploads (insert-only, 2 MB, jpeg/png/webp) and is publicly readable.
- `identify` and `recipes` have size caps but no per-user rate limit; the spend limit on the router key is the only cap.

## Limitation: no pickup flow

There is no contact or pickup flow. "Claim" only marks the listing as claimed (and records which device claimed it); the lister is not notified and no messages are exchanged. It demonstrates the give-and-claim loop, nothing more.
