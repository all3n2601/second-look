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

## Full-length demo with captions

`second-look-demo-full.mp4` is a second real screen recording of the debug build
on the same simulator: about 167 s, 604x1312, about 5 MB, no audio, with
burned-in captions. It starts at the splash like the production app, then:
login (Continue as guest), Scan (camera-off card), the list picker (battery) ->
Result -> Toss map and "I dropped it off", Use (strawberries, recipe card,
"I used it"), Give (chair, empty board, "List yours" form), My impact with the
two logged items, a Settings tour (units to Metric, text size Large then Normal,
"What leaves your phone", the Reset my impact confirm cancelled, About), and back
to Scan.

Real vs pushed: the splash, login, picker, Toss and every "done" button are
tapped through the app. The strawberries and chair Result screens are opened by
pushing `/result` with a prepared scan (the simulator has no camera). Scan
cache and impact log are in-memory and start empty; location is fixed to Boston;
no Supabase, so no accounts and no live AI scanning is shown. Captions are
rendered with Pillow (this ffmpeg has no drawtext) and overlaid with a 0.2 s
fade. Some captions sit over the bottom action button.

Re-record (the simulator must be booted):

```sh
pkill -f "flutter_tools.snapshot run"
docs/demo/record_demo_full.sh AF9EB808-8912-41FC-86AB-8977D6AFADA4 /tmp/demo-work   # raw.mov + caps.txt
python3 docs/demo/make_captions.py /tmp/demo-work/raw.mov /tmp/demo-work/caps.txt \
  docs/demo/second-look-demo-full.mp4 3.7 1.06   # needs Pillow; trims the pre-app lead-in, 1.06x
```

The test is `integration_test/demo_flow_full_test.dart`.

## Android emulator with live camera

`second-look-demo-android-camera.mp4` (2:43, 720 px wide, about 3.5 MB; the first cut is kept as `second-look-demo-android-camera-v1.mp4`) shows the release-style UI (no DEBUG banner) on an Android 36 emulator. The emulator's virtual-scene camera is pointed at real photographs, so the scan screen shows a live preview and each shutter press runs the real pipeline: downscale and EXIF strip, local identify edge function, real model. Three scans, each in its own segment (photo swapped by rewriting the virtual poster in `emulator/resources/Toren1BD.posters` and cold-restarting the emulator, then the segments are concatenated):

1. Strawberries: Use it, recipes, I used it (splash and Continue as guest first).
2. Wooden chair: real model answer, then Give. The local seed has no furniture listings, so the Give screen honestly shows "Nothing listed yet" (no claim shown).
3. Old phone: electronics, Toss it right, drop-offs; then Pick from a list, lithium battery: "Don't put it in the bin" and the drop-off map. None of the photos classifies as hazardous with the real model (old phone, LED bulb and paint can are all "object" rules), so the hazardous item is picked by hand.

Ends on My impact (3 things, real totals) and Settings. Android's own location-accuracy prompt appears over the Give and drop-off screens because the emulator has location off. The debug manifest allows cleartext HTTP so the app can reach the host stack at `10.0.2.2:54321`. Captions: `make_captions_android.py`.

## Narrated version (macOS text-to-speech)

`second-look-demo-android-camera-narrated.mp4` is the Android live-camera video with a voiceover
generated by macOS `say` (voice "Ava (Premium)"). The video stream is copied unchanged and
the narration is timed to the on-screen beats. Rebuild it with:

```bash
cd docs/demo && python3 make_narration.py
```

Needs macOS (`say`), `ffmpeg` and `ffprobe`. Edit the `LINES` list in `make_narration.py` to
change the wording or timing (start second, text). Install the premium voice in
System Settings > Accessibility > Spoken Content > System voice > Manage Voices if it is missing.

## Full-stack demo (`second-look-demo-fullstack.mp4`, about 2:50)

A real screen recording of the app against the **local Docker Supabase stack** (auth, Postgres, storage, edge functions `identify` and `recipes`, called through a real hosted model). Nothing is mocked except the camera: the simulator has none, so `integration_test/demo_flow_fullstack_test.dart` fakes the camera gateway with real JPEGs from `integration_test/fixtures/` (the preview is a static frame; a shutter tap runs the real downscale + EXIF strip + identify call). Photo pick uses a fake picker the same way.

Shown for real: sign-up with a throwaway local account, batteries scan (the real model says alkaline, so "trash is fine"), old phone -> electronics drop-offs, strawberries -> recipes, LED bulb -> seeded listings and a real claim, chair -> "List yours" (insert + photo upload) and the new listing appearing, My impact, Settings (account email, units, radius, text size, privacy), AI off -> Scan card -> on, sign-out cancelled. Not shown: a lithium-battery hazard result (no photo the model rated hazardous).

```sh
tool/local_stack.sh up                      # backend; the script also resets the seed
docs/demo/record_demo_fullstack.sh UDID /tmp/fs_work
python3 docs/demo/make_captions_fullstack.py /tmp/fs_work/raw.mov /tmp/fs_work/caps.txt \
  docs/demo/second-look-demo-fullstack.mp4 3.5 1.55   # needs Pillow; pads a 150 px caption strip under the app
```
