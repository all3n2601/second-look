# Supabase backend

Contains the schema, demo seed and the `identify` edge function. Nothing here has been deployed yet: no Supabase project and no Anthropic key exist at the time of writing. The commands below are what to run once you have them.

Layout:

- `migrations/0001_init.sql`: PostGIS, tables `listings` / `claims` / `diversions`, RLS, `claim_listing` RPC. Clients can insert `listings` (open, non-demo, valid coordinates, title up to 120 chars) and `diversions`; `claims` has no client access at all, so `claim_listing` is the only way to claim.
- `seed.sql`: 25 DEMO listings near Northeastern (`is_demo = true`, `device_id = 'demo-seed'`).
- `functions/identify/`: `validate.ts` (contract check, including kind/category consistency against the rules), `handler.ts` (testable core), `extract_json.ts` (model reply parsing), `index.ts` (Anthropic call and `Deno.serve`).
- `functions/_shared/disposal_rules.json`: copy of `assets/disposal_rules.json`. Refresh with `tool/sync_rules.sh` whenever the rules change, before deploying.

## Tests (no network, no keys)

```sh
brew install deno
deno test supabase/functions/identify/
```

## One-time setup

1. Create a project at https://supabase.com/dashboard (note the project ref, the anon key and the DB password).
2. Install the CLI (`brew install supabase/tap/supabase`), then from the repo root:

```sh
supabase login
supabase link --project-ref <PROJECT_REF>
supabase db push                       # applies migrations/0001_init.sql
```

3. Seed the demo listings: open the dashboard SQL editor and run `supabase/seed.sql` (or `psql "<DB connection string>" -f supabase/seed.sql`).
4. Set the Anthropic key (type it yourself; do not commit it) and deploy:

```sh
tool/sync_rules.sh
supabase secrets set ANTHROPIC_API_KEY=<your key>
supabase functions deploy identify
```

The function is invoked with the project's anon key as a bearer token. Put `SUPABASE_URL` and the anon key in the app's config.

## Verify live

Photo of AA batteries (use any small JPEG under 1.5 MB, e.g. a resized phone photo):

```sh
IMG=$(base64 < aa_batteries.jpg | tr -d '\n')
curl -sS -X POST "https://<PROJECT_REF>.supabase.co/functions/v1/identify" \
  -H "Authorization: Bearer <ANON_KEY>" -H "Content-Type: application/json" \
  -d "{\"image_base64\":\"$IMG\",\"mime\":\"image/jpeg\"}"
```

Expected: HTTP 200 with JSON containing `"category_id":"battery_alkaline"` and `"confidence"` of 0.6 or higher.

Oversized body (2 MB):

```sh
head -c 2000000 /dev/zero | base64 | tr -d '\n' > /tmp/big.b64
curl -sS -o /dev/null -w "%{http_code}\n" -X POST "https://<PROJECT_REF>.supabase.co/functions/v1/identify" \
  -H "Authorization: Bearer <ANON_KEY>" -H "Content-Type: application/json" \
  --data-binary "{\"image_base64\":\"$(cat /tmp/big.b64)\",\"mime\":\"image/jpeg\"}"
```

Expected: `413`.

If the key is missing or the model misbehaves, the function still returns 200 with `kind: "unknown"`, `confidence: 0` (the app then opens the manual picker). Check `supabase functions logs identify` if you only ever see unknowns.

## `claim_listing` RPC

`rpc('claim_listing', params: {'listing_id': <uuid>, 'device_id': <text>})` returns a text value:

| Value | Meaning |
| --- | --- |
| `claimed` | this call created the claim and closed the listing |
| `already_claimed` | this device already claimed it (no change) |
| `unavailable` | listing already claimed by someone else |
| `not_found` | no such listing |
