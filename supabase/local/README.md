# Local backend (Docker, demo only)

Everything here is **local-only**. It never touches the cloud project and nothing in it is deployed.

- `supabase/config.toml` - minimal CLI config (project `second-look-local`; auth with email confirmations off, storage, edge runtime; realtime/studio/analytics/etc. off).
- `local_overrides.sql` - recreates only the `listings_insert` policy so `photo_url` may point at local storage (`http://127.0.0.1:54321/storage/v1/object/public/listing-photos/...`; anchored, no `..`, <= 500 chars). Migration 0003 pins the cloud host, and is not edited.
- `mock_router.ts` - **STAND-IN MODEL SERVER, not a real vision model.** It looks at no pixels and returns canned answers in the shape `identify` and `recipes` expect. Every response has `x-demo-stub: true`.
- `../.env.local` (gitignored) - `ROUTER_BASE_URL=http://host.docker.internal:8787/v1`, `ROUTER_API_KEY=local-demo-key`.
- `.run/` (gitignored) - pid files and logs.

## Run

```sh
tool/local_stack.sh up      # docker, supabase, migrations + seed, overrides, stand-in model, functions
tool/local_stack.sh env     # prints --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
flutter run $(tool/local_stack.sh env)
tool/local_stack.sh status | reset | down
```

`reset` re-runs migrations + seed (25 demo listings) and the overrides. URL `http://127.0.0.1:54321` (Android emulator: `10.0.2.2`; the override allows both). The local anon key is the standard public Supabase demo key.

## Controlling what a scan "sees"

Answers come from a FIFO queue; when empty the default is `battery_lithium` at 0.93.

```sh
curl -XPOST localhost:8787/demo/next -d '{"category":"produce_fresh","confidence":0.9,"days_left":3,"name":"Bananas"}'
curl localhost:8787/demo/queue            # inspect
curl -XDELETE localhost:8787/demo/queue   # clear
```

`category` must be an id from `assets/disposal_rules.json`.

## Swapping in a real model

Edit `supabase/.env.local` (`ROUTER_BASE_URL`, `ROUTER_API_KEY`, optional `ROUTER_MODEL`, any OpenAI-compatible chat-completions endpoint that accepts image input), then restart the functions: `tool/local_stack.sh down && tool/local_stack.sh up`. The stand-in server is then unused.

## Stop

`tool/local_stack.sh down` stops the functions, the stand-in server and the Docker containers (data is discarded).

## Stand-in model server: network exposure

`mock_router.ts` binds to `127.0.0.1` only (override with `MOCK_ROUTER_HOST`, for example `0.0.0.0` if your Docker setup cannot reach host loopback via `host.docker.internal`). Set `MOCK_ROUTER_DEMO_KEY` to require an `x-demo-key` header on the `/demo/*` control routes. The control queue is capped at 20 entries. It is only a canned-answer stub and is not used when `supabase/.env.local` points at a real router.
