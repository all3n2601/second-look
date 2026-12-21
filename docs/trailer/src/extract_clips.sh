#!/usr/bin/env bash
# Cuts short clips from the real app screen recording into JPG frame sequences (30 fps).
# usage: extract_clips.sh <work-dir>
set -euo pipefail
WORK="${1:?work dir}"
HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/../../demo/second-look-demo.mp4"
cut() { # name start duration
  mkdir -p "$WORK/clips/$1"; rm -f "$WORK/clips/$1"/*.jpg
  ffmpeg -v error -y -ss "$2" -t "$3" -i "$SRC" -vf fps=30 -q:v 2 "$WORK/clips/$1/%04d.jpg"
  echo "clip $1: $(ls "$WORK/clips/$1" | wc -l) frames"
}
cut use    23.6 4.0    # strawberries Result -> Use it screen
cut give   36.5 4.6    # chair Result -> Give screen
cut toss   15.6 3.1    # drop-off map loads, scroll to nearest drop-off
cut impact 49.3 3.2    # My impact ring animates in
cut sett   74.4 0.7    # Settings scroll to "What leaves your phone"
