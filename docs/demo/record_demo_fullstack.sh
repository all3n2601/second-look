#!/usr/bin/env bash
# Records the full-stack walk-through (real local Supabase + stand-in model).
# Needs `tool/local_stack.sh up` first.
# Usage: docs/demo/record_demo_fullstack.sh [SIMULATOR_UDID] [OUT_DIR]
# Output: OUT_DIR/raw.mov and OUT_DIR/caps.txt ("<n|END> <seconds since the
# recorder started>"). Captions are then burned in by docs/demo/make_captions.py.
set -euo pipefail
UDID="${1:-AF9EB808-8912-41FC-86AB-8977D6AFADA4}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${2:-$ROOT/docs/demo/work}"
LOG="$OUT/test.log"
mkdir -p "$OUT"; rm -f "$OUT/raw.mov" "$OUT/caps.txt"; : > "$OUT/caps.txt"
pkill -f "flutter_tools.snapshot run" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b >/dev/null
cd "$ROOT"
ANON="$("$ROOT/tool/local_stack.sh" env | sed -n 's/.*SUPABASE_ANON_KEY=\([^ ]*\).*/\1/p')"
[ -n "$ANON" ] || ANON="eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZS1kZW1vIiwicm9sZSI6ImFub24iLCJleHAiOjE5ODM4MTI5OTZ9.CRXP1A7WOeoJeXxjNni43kdQwgnWNReilDMblYTn_I0"
"$ROOT/tool/local_stack.sh" reset >/dev/null 2>&1  # fresh seed: unclaimed listings, no old users
flutter test integration_test/demo_flow_fullstack_test.dart -d "$UDID" \
  --dart-define=SUPABASE_URL=http://127.0.0.1:54321 --dart-define=SUPABASE_ANON_KEY="$ANON" \
  --dart-define=FIXTURE_DIR="$ROOT/integration_test/fixtures" >"$LOG" 2>&1 &
TEST_PID=$!
REC_PID=""; T0=""; SEEN=0
cleanup() { if [ -n "$REC_PID" ] && kill -0 "$REC_PID" 2>/dev/null; then kill -INT "$REC_PID" 2>/dev/null || true; wait "$REC_PID" 2>/dev/null || true; fi; }
trap cleanup EXIT
while kill -0 "$TEST_PID" 2>/dev/null; do
  if [ -z "$REC_PID" ] && grep -q DEMO_READY "$LOG"; then
    perl -e '$SIG{INT}="DEFAULT"; exec @ARGV' xcrun simctl io "$UDID" recordVideo --codec=h264 --force "$OUT/raw.mov" >/dev/null 2>&1 &
    REC_PID=$!; T0=$(python3 -c 'import time;print(time.time())'); echo "recording started"
  fi
  if [ -n "$T0" ]; then
    N=$(grep -c -E '^(CAP [0-9]+|CAP_END|APP_START)$' "$LOG" || true)
    if [ "$N" -gt "$SEEN" ]; then
      L=$(grep -E '^(CAP [0-9]+|CAP_END|APP_START)$' "$LOG" | sed -n "$((SEEN + 1))p")
      T=$(python3 -c "import time;print(round(time.time()-$T0,2))")
      echo "${L#CAP } $T" | sed 's/CAP_END/END/' >> "$OUT/caps.txt"; SEEN=$((SEEN + 1)); continue
    fi
  fi
  sleep 0.2
done
set +e; wait "$TEST_PID"; STATUS=$?; set -e
sleep 2; cleanup; REC_PID=""
echo "test exit status: $STATUS (log: $LOG)"; exit "$STATUS"
