# Second Look

Point the camera at something you are about to throw out. Second Look tells you
what to do with it, using the waste hierarchy: **Use it, Give it, or Toss it
right.** One scan, one answer.

Built solo for Arbiter Hacks V1, Theme Track: Rethinking Waste. A Flutter app
(iOS first, Android configured) with a small Supabase backend.

## The loop

1. **Scan.** The camera photographs the item (high resolution preset). The photo is
   downscaled to 1024 px, all EXIF (including GPS) is stripped, and it goes to an Edge Function that asks
   a vision model one question: which of our known categories is this?
2. **Decide.** A pure Dart decision engine turns the category plus context into
   ranked actions.
   - Hazardous item (lithium battery, paint, CFL bulb, vape, sharps, propane,
     medication, aerosol, mercury thermometer and so on): **Toss only.** Use and
     Give are suppressed.
   - Food with at least 1 day left: **Use** first (a few recipes), then **Give** (nearest
     pantry), then Toss. With 0 or unknown days left only Use and Toss are offered,
     and food already past its date goes straight to Toss.
   - A reusable object in good or fair condition: **Give** (list it for a
     neighbor), plus a **Use** reuse tip where the category has one, then Toss.
   - Low confidence or unknown: the manual category picker. The app never guesses
     silently.
3. **Act.** Toss shows the disposal rule for the category and the nearest valid
   drop-offs on a map, with a directions hand-off. Use shows days left and
   recipes. Give shows nearby listings or the nearest pantry, and lets you list
   your own item.
4. **Log.** The completion button ("I dropped it off", "I used it" or "I gave it away")
   records the diversion on the device and returns to the Scan tab (so the same item
   cannot be logged again from its Result screen). The My impact screen
   shows "You kept N things out of the trash" with a ring split by tier, items diverted per tier, kilograms kept out of the trash, a CO2e
   estimate and, for hazardous items, "X of Y hazardous items scanned went to a
   drop-off". Y is the number of distinct scanned images (one per image hash
   in the local scan cache) that the model identified as hazardous with enough
   confidence to act on. Manual picks are not scans, and a retake (a slightly
   different photo is a new image) raises Y, so retakes can inflate it. When
   more hazardous items were sent than scanned, the screen shows a plain count
   instead of the "of Y" form.

## Architecture

```
Flutter app
  Scan screen ──(1024 px JPEG, no EXIF)──▶ Supabase Edge Function `identify` ──▶ vision model
       │                                       (key stays server-side; returns a category id,
       │                                        validated against the rules; never rules text)
       ▼
  Decision engine (pure Dart, lib/core/decision_engine.dart)
       │  reads
       ▼
  Curated rules table (assets/disposal_rules.json, 43 categories)
       │
       ├─ Toss: Overpass (OpenStreetMap) query by the rule's tag filter ─▶ fallback: bundled seed
       ├─ Use:  Edge Function `recipes` (short recipes; plain tip when it returns nothing)
       └─ Give: Supabase `listings` / `claim_listing`; food uses the pantry lookup

  Local-first impact log (sqflite, lib/data/diversion_repo.dart)
       └─ best-effort mirror to the Supabase `diversions` table
```

- **Decision engine.** `lib/core/decision_engine.dart`: no I/O, unit-tested. It is
  the only place that decides which of Use, Give and Toss to offer and in what
  order. The 0.6 confidence threshold lives here.
- **Curated rules table, not LLM rules.** `assets/disposal_rules.json` holds 43
  categories (12 hazardous, 7 food, 24 object), each with its hazard note,
  Boston-area guidance, an OSM tag filter for valid drop-offs, per-item kg and CO2e
  factors, and the official source page the text was taken from. The model only
  picks a category id; the Edge Function rejects any id that is not in the table
  and any id whose kind disagrees with the table. Nothing the app says about
  *how* to dispose of something is generated. Another city is another JSON file.
  `supabase/functions/_shared/disposal_rules.json` is a synced copy
  (`tool/sync_rules.sh`).
- **Edge Function proxy.** `supabase/functions/identify` and `recipes`. The model
  key exists only as a Supabase secret. Both functions cap request size, validate
  everything the model returns, and fall back to `unknown` / no recipes instead
  of erroring.
- **OSM plus seed fallback.** `lib/data/dropoff_repo.dart` asks Overpass first
  (4 s timeout). If that is empty or fails, it uses `assets/seed/` (25 drop-offs
  and 10 pantries in Boston, each with its source URL; dated entries expire).
  Result: the Toss screen works on a bad network.
- **Local-first impact log.** Every completion tap is written to a local sqflite
  table first; the My impact screen reads only that. The Supabase mirror is
  best-effort and its failure never affects the user.
- **Identity.** No accounts. A random device id (UUID) is created on first use and
  stored locally.

## Setup

Requirements: Flutter (this repo was built with 3.47), Deno for the Edge Function
tests, and a Supabase project plus an OpenAI-compatible model endpoint (we use a hosted 9router) for the live backend.

```sh
flutter pub get
flutter run \
  --dart-define=SUPABASE_URL=https://<PROJECT_REF>.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=<project anon key>
```

Without the two `--dart-define` values the app still runs: scans report offline
and send you to the manual picker, Toss works from the seed, and Impact works. Run
on a real device for the camera. Put the anon key on the command line only; it is
not stored in the repo, and `.env` is git-ignored.

Backend setup (create the project, `supabase db push`, seed, secrets, deploy) is in
[`supabase/README.md`](supabase/README.md). Accuracy evaluation (photograph about
60 items, run the real function, write `docs/eval-results.md`) is in
[`tool/eval/README.md`](tool/eval/README.md).

### Tests and checks

```sh
flutter analyze
flutter test                      # app, decision engine, repos, screens, eval harness
deno test supabase/functions/     # Edge Function handlers and validators, no network or keys
```

The Edge Function tests inject a fake model, so they need neither keys nor the
network.

### App icon and launch screen

The Pebble icon (white pebble with a camera lens and an amber dot on a blue-to-green
gradient) is generated by `tool/make_icon.py` (needs Pillow). It writes the iOS
AppIcon set, the launch image, the Android launcher icons and `assets/icon/`. The iOS
launch screen is the Pebble background with the app mark.

For reference, the older flow:

`dart run flutter_launcher_icons` regenerates the platform icons from
`assets/icon/` (vector sources in `tool/icon/`).

## Settings

The gear button on each main screen opens Settings. Everything is stored on the
phone (shared_preferences); nothing is sent anywhere. "Reset" restores the defaults.

- **Units.** Metric or imperial for distances and weights (default imperial).
- **Search radius.** How far to look for drop-offs and listings: 2, 5, 10 or 25 km
  (default 10).
- **Haptics.** Tap, success and warning feedback on or off (default on).
- **Reduce motion.** Follow the system, always on, or always off.
- **Text size.** Small, normal or large.
- **Identify with AI.** When off, Scan goes straight to the manual picker and no photo
  ever leaves the device (default on).
- **Use my location.** When off, no GPS is used: the app uses the bundled Boston seed
  data and a default centre (default on).
- **Save scan history.** Keeps the on-device scan cache (default on).
- **Show demo listings.** Shows or hides the seeded sample listings (default on).
- **Show CO2e.** Shows or hides the CO2e estimate on My impact (default on).
- **Hazard reminders.** The optional extra reminder lines on hazardous items (default
  on). The core "Don't put it in the bin" line is always shown.
- **About.** Licenses and map credits.

## What is verified and what is not yet

Verified by automated tests in this repo (no network): the decision engine and
impact math, the rules table (unique ids, every category has guidance, a source and positive kg and CO2e values, hazardous ones have a drop-off filter),
the scan API (cache, thresholds, failure mapping), the drop-off repository (Overpass
parsing, seed fallback, expiry), the screens (Scan, Result, Toss, Use, Give, Impact,
About), local persistence, EXIF stripping, and the Edge Function handlers and
validators with a fake model.

Not yet verified, because it needs things that do not exist at the time of writing:

- **Live backend.** No Supabase project is deployed and no model key is set, so
  `identify`, `recipes`, `claim_listing`, listing photo upload and the `diversions`
  mirror have not run against real services. PostGIS-specific behavior was only
  exercised against stand-in functions (see `supabase/README.md`).
- **Device camera.** The camera path is covered with a fake gateway; it has not
  been run on a physical phone.
- **Accuracy numbers.** There are no eval results yet: category accuracy, fallback
  rate and latency come from `tool/eval/` and will be written to
  `docs/eval-results.md` only from a real run. Nothing in this repo quotes numbers
  that were not measured.

## Data sources and licenses

- **Map data:** OpenStreetMap contributors, via the Overpass API and the standard
  tile server. OSM data is licensed under the Open Database License (ODbL);
  "Map data © OpenStreetMap contributors" is shown on the map and in the app's About
  screen. See https://www.openstreetmap.org/copyright.
- **Disposal rules:** written from public guidance, with the source page recorded on
  every rule: City of Boston and Cambridge waste pages, MassDEP (mass.gov), EPA,
  Recycle Smart MA, and a few retailer or nonprofit take-back pages. CO2e factors
  follow the spirit of the EPA WARM approach and are rounded estimates (see the
  `method` note in the rules file).
- **Seed drop-offs and pantries:** hand-curated from the sources named on each entry.
- **Font:** Nunito, under the SIL Open Font
  License 1.1. The license texts are in `assets/fonts/` and listed on the app's
  About / licenses page.
- Code dependencies keep their own licenses, shown on the same page.

## Limitations

- **No pickup flow.** "Claim" marks a listing claimed and records which device
  claimed it. The lister is not notified and there is no messaging.
- **Swap listings are seeded demo data.** The 25 listings near Northeastern are
  inserted by `supabase/seed.sql` and tagged `demo` in the app. There is no real
  user base. Claiming a listing does not count toward Impact; listing your own item
  does.
- **Listings are not private.** A listing you create stores the location you listed
  from (or the campus fallback when location is off), rounded to about 100 m, and an
  optional photo in a public bucket. The listing's location is visible to anyone who
  holds the app's public key, because that is how a neighbor finds it; the device id
  is not readable by clients, and the photo path is a random uuid. Scan photos are
  not stored by the `identify` function.
- **Your approximate location goes to a public API.** To find drop-offs the app
  sends your location, rounded to about 100 m, to the public Overpass API
  (OpenStreetMap), a third-party service; distances are then computed on the phone
  from your exact position, which does not leave it for that lookup. The app also
  sends your location to Supabase when you look for nearby listings.
- **Trash-bound items are not counted as diverted.** When a category's own guidance
  sends the item to household trash (alkaline batteries, dried latex paint, LED
  bulbs, foam packaging, hangers and a few more), Toss shows "Got it", logs nothing
  and adds no kg or CO2e. Categories without a drop-off concept (their `osmFilter`
  is empty) skip the places list entirely.
- **Manual picks of objects only reach Toss.** The manual picker has no "still
  works?" toggle yet, so an object chosen by hand is treated as not reusable and the
  app offers Toss only (food still gets Use). Use the camera path for Give on objects.
- **The completion buttons are self-reported.** The app cannot confirm that someone actually
  reached a drop-off, so the Impact numbers count confirmations, not verified
  deliveries.
- **CO2e and kg are rough estimates.** Per-item masses and factors are rounded
  order-of-magnitude values, not measurements.
- **Boston only.** Rules text and the seed are Boston-area; OSM drop-offs work
  anywhere but the guidance does not.
- **Drop-off tags are not guarantees.** Some categories use a proxy filter (for
  example any pharmacy); those show a caveat. Always check hours and acceptance
  with the site.
- **Recognition can be wrong.** The model can mislabel an item; the 0.6 threshold and
  the manual picker are the safety net, and accuracy is unmeasured until the eval is
  run.
