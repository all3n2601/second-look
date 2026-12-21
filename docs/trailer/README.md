# Second Look trailer

`second-look-trailer.mp4` (1920x1080) and `second-look-trailer-vertical.mp4` (1080x1920): 40 s, 30 fps,
H.264 yuv420p, faststart, with a quiet generated ambient track (peak about -18 dBFS).

Real material only: the app is the real screen recording and screenshots in `docs/demo/`, drawn inside a plain
rounded-rectangle phone frame; the item photos are free-licence photographs (see `CREDITS.md`). The camera
viewfinder shot (corner brackets plus shutter) is an HTML mock-up over a real photo, because the simulator has
no camera; everything after the shutter press is the real app.

## How it works

`src/index.html` + `src/scene.js` are one HTML scene driven by a global time `t`. `src/render.py` loads it in
headless Chromium (Playwright), calls `render(t)` for each of the 1200 frames and screenshots it. ffmpeg then
encodes the PNGs and muxes `src/music.py`'s audio. Short clips from `docs/demo/second-look-demo.mp4` are cut
to JPG frame sequences by `src/extract_clips.sh` (written to the scratch dir, never to the repo).

## Rebuild

```sh
# from the repo root; needs ffmpeg and Python 3 (outside the repo tree, keep the venv in /tmp)
python3 -m venv /tmp/trailer-venv
/tmp/trailer-venv/bin/pip install playwright numpy
/tmp/trailer-venv/bin/playwright install chromium     # or: export CHROME_PATH=/path/to/chrome

PYTHON=/tmp/trailer-venv/bin/python docs/trailer/src/build.sh /tmp/second-look-trailer
rm -rf /tmp/second-look-trailer                       # about 1 GB of PNG frames
```

Faster loop while editing: render a few stills instead of the whole film

```sh
PYTHON=/tmp/trailer-venv/bin/python
$PYTHON docs/trailer/src/render.py /tmp/second-look-trailer h --only 1.4,6.2,12.5,23,31,38   # needs extract_clips.sh run once
```

Timeline: 0-4 s hook montage of photos with snapping camera brackets; 4-9 s viewfinder, shutter, Result;
9-26 s Use it / Give it / Toss it right (colour wash per tier, calm fade for the hazard beat); 26-33.5 s
My impact and Settings (privacy); 33.5-40 s end card.

## Photos

`src/photos/*.jpg` (max 1600 px long edge, each under 1 MB). Authors and licences: `CREDITS.md`.
