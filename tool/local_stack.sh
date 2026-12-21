#!/usr/bin/env bash
# One-command LOCAL backend: Postgres + Storage + Auth + Edge Functions in Docker
# (Supabase CLI) plus a STAND-IN model server. See supabase/local/README.md.
#   tool/local_stack.sh up | down | reset | status | env
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
RUN="$ROOT/supabase/local/.run"
EXCLUDE="imgproxy,logflare,vector,studio,mailpit,postgres-meta,realtime,supavisor"
mkdir -p "$RUN"

ensure_docker() {
  docker info >/dev/null 2>&1 && return 0
  echo "Starting Docker Desktop..."
  open -a Docker
  for _ in $(seq 1 90); do docker info >/dev/null 2>&1 && return 0; sleep 2; done
  echo "Docker did not start" >&2; exit 1
}

stack_env() { supabase status -o env 2>/dev/null; }
val() { stack_env | grep "^$1=" | head -1 | cut -d= -f2- | tr -d '"'; }

start_bg() { # name, logfile, command...
  local name=$1 log=$2; shift 2
  if [ -f "$RUN/$name.pid" ] && kill -0 "$(cat "$RUN/$name.pid")" 2>/dev/null; then return 0; fi
  nohup "$@" >"$log" 2>&1 &
  echo $! >"$RUN/$name.pid"
}
stop_bg() {
  local f="$RUN/$1.pid"
  [ -f "$f" ] && { pkill -P "$(cat "$f")" 2>/dev/null; kill "$(cat "$f")" 2>/dev/null; rm -f "$f"; }
}

apply_overrides() {
  docker exec -i supabase_db_second-look-local psql -U postgres -v ON_ERROR_STOP=1 \
    < supabase/local/local_overrides.sql >/dev/null && echo "local overrides applied"
}

wait_http() { # url, label, [header...]
  local url=$1 label=$2; shift 2
  for _ in $(seq 1 60); do
    curl -s -o /dev/null --max-time 3 "$@" "$url" && { echo "$label ready"; return 0; }
    sleep 2
  done
  echo "$label NOT ready ($url)" >&2; return 1
}

cmd_up() {
  ensure_docker
  if ! supabase status >/dev/null 2>&1; then
    supabase start -x "$EXCLUDE" || exit 1
    supabase db reset --local >/dev/null 2>&1 || supabase db reset --local || exit 1
  fi
  apply_overrides
  start_bg mock_router "$RUN/mock_router.log" deno run --allow-net --allow-read --allow-env=MOCK_ROUTER_PORT,MOCK_ROUTER_HOST,MOCK_ROUTER_DEMO_KEY supabase/local/mock_router.ts
  start_bg functions "$RUN/functions.log" supabase functions serve --env-file supabase/.env.local
  local anon; anon=$(val ANON_KEY)
  wait_http "http://127.0.0.1:8787/health" "stand-in model server"
  wait_http "http://127.0.0.1:54321/rest/v1/listings?select=id&limit=1" "REST" -H "apikey: $anon"
  # Functions need a moment to boot; a 4xx/200 means the gateway answered.
  wait_http "http://127.0.0.1:54321/functions/v1/recipes" "edge functions" -H "Authorization: Bearer $anon" -X OPTIONS
  echo; cmd_env
}

cmd_down() {
  stop_bg functions; stop_bg mock_router
  docker info >/dev/null 2>&1 && supabase stop --no-backup 2>&1 | tail -1
}

cmd_reset() {
  ensure_docker
  supabase db reset --local && apply_overrides
}

cmd_status() {
  docker info >/dev/null 2>&1 || { echo "docker: down"; exit 1; }
  supabase status 2>&1 | head -12
  for n in mock_router functions; do
    if [ -f "$RUN/$n.pid" ] && kill -0 "$(cat "$RUN/$n.pid")" 2>/dev/null; then echo "$n: running (pid $(cat "$RUN/$n.pid"))"; else echo "$n: stopped"; fi
  done
  curl -s --max-time 2 -D - -o /dev/null http://127.0.0.1:8787/health | grep -i "x-demo-stub" || true
}

cmd_env() {
  echo "--dart-define=SUPABASE_URL=$(val API_URL) --dart-define=SUPABASE_ANON_KEY=$(val ANON_KEY)"
}

case "${1:-}" in
  up) cmd_up;; down) cmd_down;; reset) cmd_reset;; status) cmd_status;; env) cmd_env;;
  *) echo "usage: $0 up|down|reset|status|env"; exit 2;;
esac
