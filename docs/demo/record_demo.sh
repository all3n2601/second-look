#!/usr/bin/env bash
# Records the scripted demo walk-through on the iOS simulator, headless.
# Usage: docs/demo/record_demo.sh [SIMULATOR_UDID]
# Output: docs/demo/raw.mov and docs/demo/shots/*.png (stills taken at each
# SHOT marker the test prints). Convert with the ffmpeg command in README.md.
set -euo pipefail

UDID="${1:-AF9EB808-8912-41FC-86AB-8977D6AFADA4}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$ROOT/docs/demo"
LOG="${DEMO_LOG:-$(mktemp -t second-look-demo.XXXXXX)}"
mkdir -p "$OUT/shots"
rm -f "$OUT/raw.mov" "$OUT"/shots/*.png

pkill -f "flutter_tools.snapshot run" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b >/dev/null

cd "$ROOT"
flutter test integration_test/demo_flow_test.dart -d "$UDID" >"$LOG" 2>&1 &
TEST_PID=$!

REC_PID=""
SEEN=0
cleanup() {
  if [ -n "$REC_PID" ] && kill -0 "$REC_PID" 2>/dev/null; then
    kill -INT "$REC_PID" 2>/dev/null || true
    wait "$REC_PID" 2>/dev/null || true
  fi
}
trap cleanup EXIT

while kill -0 "$TEST_PID" 2>/dev/null; do
  if [ -z "$REC_PID" ] && grep -q DEMO_READY "$LOG"; then
    xcrun simctl io "$UDID" recordVideo --codec=h264 --force "$OUT/raw.mov" \
      >/dev/null 2>&1 &
    REC_PID=$!
    echo "recording started"
  fi
  # Grab a still for every new SHOT marker.
  N=$(grep -c '^SHOT ' "$LOG" || true)
  if [ "$N" -gt "$SEEN" ]; then
    NAME=$(grep '^SHOT ' "$LOG" | sed -n "$((SEEN + 1))p" | cut -d' ' -f2)
    xcrun simctl io "$UDID" screenshot "$OUT/shots/$NAME.png" >/dev/null 2>&1 || true
    SEEN=$((SEEN + 1))
    echo "shot $NAME"
    continue
  fi
  sleep 0.3
done

set +e
wait "$TEST_PID"
STATUS=$?
set -e
sleep 2
cleanup
REC_PID=""
echo "test exit status: $STATUS (log: $LOG)"
exit "$STATUS"
