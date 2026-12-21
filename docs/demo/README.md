# Second Look demo video

`second-look-demo.mp4` is a real screen recording of the running iOS app
(debug build, iPhone 18 Pro simulator, iOS 27), about 88 seconds, 604x1312,
3.6 MB, no audio. Nothing is mocked in the UI: the real app code runs a
scripted walk-through.

## What it shows

1. Scan screen. The simulator has no camera, so it shows the "Camera is off"
   card with the "Not sure? Pick from a list" way in.
2. Hazardous item: search "lithium", pick lithium batteries. Result says
   "Don't put it in the bin"; "See drop-offs" opens the Toss screen with the map
   and nearest drop-off. Back out.
3. Food with days left (strawberries, 3 days): Result offers Use / Give / Toss;
   Use shows the offline recipe fallback.
4. Reusable object (wooden desk chair): Result offers Use / Give / Toss; the
   Give option opens the swap board ("Nothing listed yet": no backend).
5. My impact tab, with a seeded log (6 things kept out of the trash).
6. Settings via the gear: units to Metric, search radius to 25 km, text size
   Large then Normal, the "Reset my impact?" confirm sheet (cancelled with
   "Keep it").
7. Back to Scan.

Stills are in `shots/`.

## What is scripted rather than tapped

- Steps 3 and 4 open Result by pushing `/result` with a prepared scan instead of
  tapping a recent scan or using the camera. Reason: the camera-off Scan screen
  has no "Recent" strip, and the simulator cannot take a photo. A hand-picked
  list item is never "reusable", so the picker alone can never reach Give.
- The test uses an in-memory scan cache and diversion log (seeded with six
  entries), in-memory SharedPreferences, and a fixed Boston location, so the run
  is repeatable and shows no permission dialog. Supabase is not configured, so
  there is no network dependency except map tiles.
- Taps appear as the orange crosshair Flutter's live test binding draws.
- Video is sped up 1.1x during conversion.

## How it was recorded

`xcrun simctl io <udid> recordVideo` works headless (no Simulator.app needed).
`docs/demo/record_demo.sh` runs `flutter test integration_test/demo_flow_test.dart`
on the simulator, starts the recorder when the test prints `DEMO_READY`, takes a
still at each `SHOT <name>` marker, and stops the recorder (SIGINT) after the
test ends. The test lives in `integration_test/demo_flow_test.dart` (adds the
`integration_test` dev dependency). `kPace` in the test sets the speed.

## Re-record

```sh
# from the repo root; the simulator must be booted
xcrun simctl list devices booted                 # find the UDID
pkill -f "flutter_tools.snapshot run"            # stop any other flutter run
docs/demo/record_demo.sh AF9EB808-8912-41FC-86AB-8977D6AFADA4   # writes raw.mov + shots/ (all 15 stills)

ffmpeg -y -i docs/demo/raw.mov \
  -vf "setpts=PTS/1.1,fps=30,scale=604:1312:flags=lanczos,format=yuv420p" \
  -c:v libx264 -preset slow -crf 27 -movflags +faststart -an \
  docs/demo/second-look-demo.mp4
rm docs/demo/raw.mov
```

The first run includes a full iOS build (a few minutes) before the recording
starts. Re-running the script overwrites everything in `shots/`.
