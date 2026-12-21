#!/usr/bin/env bash
# Rebuild both trailer cuts. usage: build.sh [work-dir]   (default: /tmp/second-look-trailer)
# Needs: ffmpeg, python3 with playwright + numpy installed, and a Chromium for Playwright (or CHROME_PATH).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="$HERE/.."
WORK="${1:-/tmp/second-look-trailer}"
PY="${PYTHON:-python3}"
mkdir -p "$WORK"
"$HERE/extract_clips.sh" "$WORK"
"$PY" "$HERE/music.py" "$WORK/music.wav"
enc() { # layout out-name
  rm -rf "$WORK/frames-$1"
  "$PY" "$HERE/render.py" "$WORK" "$1"
  ffmpeg -v error -y -framerate 30 -i "$WORK/frames-$1/%05d.png" -i "$WORK/music.wav" \
    -c:v libx264 -preset slow -crf 19 -pix_fmt yuv420p -r 30 -profile:v high -movflags +faststart \
    -c:a aac -b:a 128k -shortest "$OUT/$2"
  ls -l "$OUT/$2"
}
enc h second-look-trailer.mp4
enc v second-look-trailer-vertical.mp4
echo "done. delete $WORK when finished (about 1 GB of frames)."
