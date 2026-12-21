<h1 align="center">
  <img src="docs/assets/hero.svg" width="100%" alt="Second Look. Use it. Give it. Toss it right. App icon, wordmark and three tier pills: Use it (green), Give it (blue), Toss it right (amber).">
</h1>

<p align="center">
  <img src="https://img.shields.io/badge/Flutter-3.47%2B-02569B?logo=flutter&logoColor=white" alt="Flutter 3.47 or newer">
  <img src="https://img.shields.io/badge/Dart-%5E3.13-0175C2?logo=dart&logoColor=white" alt="Dart ^3.13">
  <img src="https://img.shields.io/badge/Supabase-Edge%20Functions%20%2B%20Postgres-3ECF8E?logo=supabase&logoColor=white" alt="Supabase backend">
  <img src="https://img.shields.io/badge/platform-iOS%20%7C%20Android-3B6BFF" alt="Platform: iOS and Android">
  <img src="https://img.shields.io/badge/tests-633%20passing-16A36B" alt="633 Flutter tests passing">
</p>

<p align="center">
  <b>Point the camera at something you are about to throw out. One scan, one answer: Use it, Give it, or Toss it right.</b><br>
  <a href="https://youtube.com/shorts/snz3Xa7ciEE">Watch the demo on YouTube</a>
  &nbsp;|&nbsp; <a href="#screenshots">Screenshots</a>
  &nbsp;|&nbsp; <a href="#the-loop">How it works</a>
  &nbsp;|&nbsp; <a href="#privacy-model">Privacy</a>
</p>

<p align="center">
  <img src="docs/assets/phones.png" width="860" alt="Three Second Look screens: the live scan viewfinder with the shutter, the hazardous result 'Don't put it in the bin', and the My impact ring.">
</p>

Second Look tells you what to do with it, using the waste hierarchy: **Use it,
Give it, or Toss it right.** One scan, one answer.

Built solo for Arbiter Hacks V1, Theme Track: Rethinking Waste. A Flutter app
(iOS first, Android configured but not the focus) with a small Supabase backend.
Guest mode by default, optional email account, no ads, no dark mode.

## Contents

[Demo video](#demo-video) | [Screenshots](#screenshots) | [The loop](#the-loop) | [Architecture](#architecture) |
[Pebble design system](#pebble-design-system) | [Settings](#settings) |
[Privacy model](#privacy-model) | [Project structure](#project-structure) |
[Setup](#setup) | [Supabase](#supabase-setup) | [Testing](#testing) |
[Rules data](#rules-data) | [Icon](#app-icon-and-launch-screen) |
[Verified and not verified](#what-is-verified-and-what-is-not) |
[Data sources](#data-sources-and-licenses) | [Limitations](#known-limitations)

## Demo video

**Watch the demo on YouTube: https://youtube.com/shorts/snz3Xa7ciEE**

It runs the app on an Android emulator whose virtual camera is pointed at real
photographs, against a local Docker Supabase backend and a real model, with a
voiceover (macOS text-to-speech). It shows live scans of strawberries (Use it),
a wooden chair (Give it) and an old phone (Toss it right), a hand-picked lithium
battery ("Don't put it in the bin"), My impact and Settings.

More recordings, how they were made and the re-record scripts are in
[`docs/demo/README.md`](docs/demo/README.md). The 40 second trailer is in
[`docs/trailer/`](docs/trailer/). The shot-by-shot script is
[`docs/demo-script.md`](docs/demo-script.md).

## Screenshots

<table>
  <tr>
    <td align="center" valign="top"><img src="docs/assets/screens/01-login.png" width="180" alt="Login screen with Sign in, Create account and Continue as guest"><br><sub><b>Guest or account</b><br>Continue as guest, or sign in</sub></td>
    <td align="center" valign="top"><img src="docs/assets/screens/02-scan-live.png" width="180" alt="Scan screen with a viewfinder showing strawberries and the shutter button"><br><sub><b>Scan</b><br>Viewfinder and shutter, recent scans</sub></td>
    <td align="center" valign="top"><img src="docs/assets/screens/03-result-hazard.png" width="180" alt="Result screen for lithium batteries: Don't put it in the bin"><br><sub><b>Result</b><br>Hazardous: Toss only</sub></td>
    <td align="center" valign="top"><img src="docs/assets/screens/04-toss-map.png" width="180" alt="Toss screen with a map of battery drop-off locations and the nearest drop-off"><br><sub><b>Toss</b><br>Map and nearest drop-off</sub></td>
  </tr>
  <tr>
    <td align="center" valign="top"><img src="docs/assets/screens/05-use-recipes.png" width="180" alt="Use screen for strawberries showing 5 days left and a Strawberry Jam recipe"><br><sub><b>Use</b><br>Days left and short recipes</sub></td>
    <td align="center" valign="top"><img src="docs/assets/screens/06-give.png" width="180" alt="Give screen listing two nearby LED bulb listings with Claim buttons"><br><sub><b>Give</b><br>Nearby listings (seeded demo data)</sub></td>
    <td align="center" valign="top"><img src="docs/assets/screens/07-impact.png" width="180" alt="My impact screen: a ring split by tier, Used, Given and Tossed right counts, weight and CO2 estimate"><br><sub><b>My impact</b><br>Ring by tier, kg and CO2 estimate</sub></td>
    <td align="center" valign="top"><img src="docs/assets/screens/08-settings.png" width="180" alt="Settings screen with search radius, units, text size and reduce motion"><br><sub><b>Settings</b><br>Radius, units, text size, motion</sub></td>
  </tr>
</table>

These are frames from the iOS simulator recordings in [`docs/demo/`](docs/demo/)
(local Supabase backend, real model; impact numbers and listings are demo data).
The simulator has no camera, so the Scan frame shows a test photograph in the
viewfinder. The Android video above uses an emulator camera pointed at real photographs.

## The loop

<p align="center">
  <img src="docs/assets/loop.svg" width="880" alt="The loop: 1 Scan, 2 Decide, 3 Act (Use, Give or Toss), 4 Log.">
</p>

1. **Scan.** The camera photographs the item (`camera` package, high resolution
   preset). The photo is downscaled to 1024 px (JPEG quality 80), all EXIF
   (including GPS) is stripped on the phone, and it goes to the `identify` Edge
   Function, which asks a vision model one question: which of our known categories
   is this? There is an 8 second timeout. "Not sure? Pick from a list" skips the
   camera entirely.
2. **Decide.** A pure Dart decision engine turns the category plus context into
   ranked actions:

   | Scan | Offered, in order |
   | --- | --- |
   | Hazardous (12 categories: lithium and lead-acid batteries, CFL bulbs, oil paint, vapes, sharps, propane, medication, aerosols, household chemicals, fire extinguishers, mercury thermometers) | Toss only. Use and Give are never offered. |
   | Food, 1 or more days left | Use, Give (nearest pantry), Toss |
   | Food, 0 or unknown days left | Use, Toss |
   | Food already past its date | Toss only |
   | Object, reusable and in good or fair condition | Use (only where the category has a reuse tip), Give (list it for a neighbor), Toss |
   | Object otherwise | Toss only |
   | Confidence under 0.6, kind unknown, or id not in the rules | The manual category picker. The app never guesses silently. |

   <p align="center">
     <img src="docs/assets/decision.svg" width="760" alt="Decision tree: low confidence or unknown goes to the manual picker; hazardous offers Toss only; food past its date offers Toss only; food with 0 or unknown days left offers Use and Toss; food with 1 or more days left offers Use, Give and Toss; a reusable object in good or fair condition offers Use (where there is a reuse tip), Give and Toss; any other object offers Toss only.">
   </p>

   The Result screen shows the winning option as one big colored card with a single
   button ("See how", "Give it away" or "See drop-offs"), and the other options as
   quieter cards underneath. Confidence is shown as words: "We're pretty sure"
   (0.85 and above), "Best guess", or "You picked this".
3. **Act.**
   - **Toss** shows the category's disposal rule. Categories with a drop-off
     search (28 of 43) show a map, the nearest valid places (up to 5), "Also nearby"
     and a "Directions" hand-off. Categories without one show a plain "How to sort
     it at home" card, or "This one can go in the trash" when the rule itself says
     household trash.
   - **Use** shows days left, a few short recipes ("Ways to use it up") for food, or
     a reuse tip for objects.
   - **Give** shows the nearest food pantry (food) or nearby listings with a Claim
     button (objects), and "List yours" opens a short form: title (prefilled), fixed
     category, "Pickup near", optional photo.
4. **Log.** The completion button ("I dropped it off" or "I sorted it", "I used it",
   "I gave it away", or "List item" for a new listing) records the diversion on the
   device and returns to the Scan tab, so the same item cannot be logged again from
   its Result screen. Toss on a trash-bound category shows "Got it" and logs nothing.
   **My impact** shows "You kept N things out of the trash", a ring split by tier,
   Used / Given / Tossed right counts, kilograms kept out of the trash, a CO2 estimate
   (labelled "rough estimate") and, for hazardous items, "X of Y hazardous items
   scanned went to a drop-off". Y is the number of distinct scanned images (one per
   image hash in the local scan cache) that the model identified as hazardous with
   enough confidence to act on. Manual picks are not scans, retakes raise Y, and when
   more hazardous items were sent than scanned (or Save scan history is off) the
   screen shows a plain count instead of the "of Y" form.

Screens: Scan, Result (also the category picker), Toss, Use, Give, List an item, My
impact, Settings, About. Two tabs (Scan, My impact) in a floating pill bar; everything
else is a full-screen route with a round back button. The gear button (Scan, Result,
My impact) opens Settings.

## Architecture

<p align="center">
  <img src="docs/assets/architecture.svg" width="900" alt="Architecture: the Flutter app (Scan, Decision engine, Settings, Impact log, local sqflite and shared_preferences) inside a dashed privacy boundary, calling Supabase (Edge Functions identify and recipes, Postgres listings, claims and diversions, Storage listing-photos, optional Auth), a model router behind the Edge Functions, and the public OpenStreetMap Overpass API.">
</p>

<details>
<summary>Text version of the diagram</summary>

```
Flutter app
  Scan screen ──(1024 px JPEG, no EXIF)──▶ Supabase Edge Function `identify` ──▶ vision model
       │                                       (router key stays server-side; returns a category id,
       │                                        validated against the rules; never rules text)
       ▼
  Decision engine (pure Dart, lib/core/decision_engine.dart)
       │  reads
       ▼
  Curated rules table (assets/disposal_rules.json, 43 categories)
       │
       ├─ Toss: Overpass (OpenStreetMap) query by the rule's tag filter ─▶ fallback: bundled seed
       ├─ Use:  Edge Function `recipes` (short recipes; plain tip when it returns nothing)
       └─ Give: Supabase `listings` / `nearby_listings` / `claim_listing`; food uses the pantry lookup

  Settings (shared_preferences, lib/data/settings_repo.dart) ─▶ read through settingsProvider by
       the scan gate, location, radius, units, haptics, MediaQuery (text size, motion) and listings

  Local-first impact log (sqflite, lib/data/diversion_repo.dart)
       └─ best-effort mirror to the Supabase `diversions` table
```

</details>

- **Decision engine.** `lib/core/decision_engine.dart`: no I/O, unit-tested. It is
  the only place that decides which of Use, Give and Toss to offer and in what
  order. The 0.6 confidence threshold lives here.
- **Curated rules table, not LLM rules.** The model only picks a category id; the
  Edge Function rejects any id that is not in the table and any id whose kind
  disagrees with the table. Nothing the app says about *how* to dispose of
  something is generated. Another city is another JSON file. See [Rules data](#rules-data).
- **Edge Function proxy.** `supabase/functions/identify` and `recipes` call an
  OpenAI-compatible chat-completions endpoint (a hosted 9router) through
  `_shared/llm.ts`. Router URL, key and model are Supabase secrets, never in the
  app. Both functions cap request size, validate everything the model returns, and
  fall back to `unknown` / no recipes instead of erroring.
- **OSM plus seed fallback.** `lib/data/dropoff_repo.dart` asks Overpass first
  (4 s timeout, radius from Settings). If that is empty or fails, it uses
  `assets/seed/` (25 drop-offs and 10 pantries in Boston, each with its source URL;
  dated entries expire). The Toss screen works on a bad network.
- **Local-first impact log.** Every completion tap is written to a local sqflite
  table first; My impact reads only that. The Supabase mirror is best-effort and its
  failure never affects the user.
- **Identity.** Guest by default: a random device id (UUID) is created on first use and
  stored locally. An optional email + password account (Supabase Auth, `lib/data/auth_repo.dart`,
  `lib/features/auth/`) can be created from the login screen or Settings > Account. Without
  `SUPABASE_URL` / `SUPABASE_ANON_KEY` the login screen is guest only. Listing claims still use
  the device id in both modes.
- **Launch flow.** Native launch screen (Pebble blue) > animated splash (`lib/features/splash/`)
  > login screen on first run (sign in, create account, or Continue as guest) > Scan. The choice
  is remembered; Settings > Account lets a guest sign in later and a signed-in user sign out.
- **State.** Riverpod (`lib/providers.dart`), go_router (`lib/app.dart`). Settings
  are loaded before the first frame (`lib/bootstrap.dart`), so there is no flash of
  defaults. The app is locked to portrait.

## Pebble design system

The UI is "Pebble": bright, soft, rounded, one color per action, chunky rounded
type. Spec: [`docs/superpowers/specs/2026-11-18-pebble-ui-design.md`](docs/superpowers/specs/2026-11-18-pebble-ui-design.md);
mockups in `design/directions.html` (tab "A · Pebble"). `lib/theme/tokens.dart` is
the only file allowed to hold raw color values.

| Token | Value |
| --- | --- |
| Background / surface / ink | `#EEF3FF` / `#FFFFFF` / `#12203F` |
| Muted / faint / track | `#5B6B8C` / `#8A97B3` / `#DDE6FB` |
| Use (green) | `#16A36B`, tint `#DDF6EA`, ink `#0C7A50` |
| Give (blue) | `#3B6BFF`, tint `#E3EAFF`, ink `#2A4FD0` |
| Toss (amber) | `#F59E0B`, tint `#FFF0CC`, ink `#9A5B00`; text on amber is dark `#2B1B00`, never white |
| Error | `#D13B2E`, tint `#FCE3E0` |
| Radii | sheet 34, hero 30, large card 26, card 22, pill 999 |
| Layout | page padding 20, minimum tap target 44 |
| Type | Nunito (variable font, `assets/fonts/Nunito-VF.ttf`, SIL OFL), weights 700 to 900 through the `wght` axis, set up in `lib/theme/app_theme.dart` |

Rules of the system: each tier owns one color (Use green, Give blue, Toss amber);
shadows take the hue of the thing they lift; hazardous results say "Don't put it in
the bin" first and play no celebratory motion; motion is sparing and every animation
respects `motionReduced` (`lib/theme/motion.dart`, which honors both the system
setting and Settings > Reduce motion). Each rules category has one emoji shown in a
tilted "medallion"; on Result the medallion shows the user's own photo when there is one.

Widget kit, exported from `lib/widgets/widgets.dart`:

| Group | Widgets |
| --- | --- |
| Structure | `PebbleScaffold`, `PebbleSheet`, `PebbleSectionHeader`, `PebbleFloatingTabBar` (`PebbleTabItem`) |
| Buttons | `PebbleButton` (filled, tonal, outline), `PebbleIconButton`, `PebbleBackButton`, `PebbleGearButton`, `PressScale` |
| Surfaces | `PebbleCard`, `PebbleChip`, `PebbleNotice`, `Medallion` |
| Data | `PebbleProgressBar`, `PebbleRing` (`PebbleRingSegment`), `AnimatedCount`, `DaysBar` |
| Settings rows | `PebbleLeading`, `PebbleSwitchTile`, `PebbleChoiceTile`, `PebbleSegmented`, `PebbleOption`, `PebbleNavTile` |

`lib/widgets/stamp_badge.dart` (`StampBadge`) and the "Legacy names" block in
`tokens.dart` are leftovers from the earlier "Disposition Tag" look; nothing in
`lib/` uses `StampBadge` any more.

## Settings

The gear button opens Settings. Every control applies and saves immediately in
`shared_preferences` on the phone (keys `settings.*`); nothing is sent anywhere. An
unknown or corrupt stored value falls back to that field's default.

| Setting (section) | Default | What it changes |
| --- | --- | --- |
| Identify items with AI (Scanning) | On | Off: the camera never starts, Scan shows "AI scanning is off" with a "Pick from a list" button, and `ScanApi` refuses to send anything, so no photo or item name leaves the phone. |
| Save scan history (Scanning) | On | Off: the on-device scan cache neither reads nor writes (no Recent strip, no offline repeats, hazardous-scanned count is 0 so My impact shows the plain count). |
| Use my location (Location & search) | On | Off: GPS is never touched; the app uses a default centre (Northeastern, Boston) for drop-offs, pantries and listings, and says so in a banner. Overpass and Supabase are still queried around that default point. |
| Search radius (Location & search) | 10 km | 2, 5, 10 or 25 km (shown as 1, 3, 6 or 16 mi in imperial). Radius for the Overpass drop-off search and for nearby listings. |
| Distance and weight (Units) | Imperial | Imperial (mi, lb) or metric (km, kg) on Toss, Give and My impact. |
| Text size (Appearance) | Normal | Small (0.9x), Normal, Large (1.2x), multiplied onto the system text scale. |
| Reduce motion (Appearance) | System | System, On or Off. On/Off override the system setting for every animation. |
| Haptics (Appearance) | On | Light tap on buttons and toggles, firmer tap for hazardous results, success tap on completion. |
| Show demo listings (Content) | On | Shows or hides the seeded sample listings on the Give board (the `demo` tag). |
| Show CO2 estimate (Content) | On | Shows or hides the CO2 figure on My impact (the in-app caption also mentions results, but only My impact reads it). |
| Extra safety reminders (Content) | On | Shows or hides the optional hazard lines on Result and Toss. The "Don't put it in the bin" line always shows. |

Privacy & data (same screen): a card listing what leaves the phone, then
**Clear scan history** (deletes the local scan cache; impact is kept),
**Reset my impact** (erases the local diversion log; cannot be undone) and
**Reset all settings** (back to the defaults above; scans and impact untouched).
About: "About Second Look" (sheet with version) and "Open-source licences".

## Privacy model

<p align="center">
  <img src="docs/assets/privacy.svg" width="900" alt="What leaves your phone: the scan cache, impact log, recent scans, settings and exact position stay on the phone; seven kinds of data are sent to Supabase or the Overpass API only when you use the matching feature.">
</p>

- **Guest first.** Accounts are optional; contacts and advertising are never used. A random UUID
  device id is stored in `shared_preferences` and is what listings and claims use. If you create
  an account, your email and password go only to Supabase Auth (the app stores no password and
  never logs credentials).
- **On the phone only:** the scan cache (sqflite, keyed by image hash), the impact
  log, recent scans, and all settings.

What leaves the phone, and to whom:

| Data | Sent to | When |
| --- | --- | --- |
| Scan photo: 1024 px JPEG, all EXIF stripped on the phone | Supabase `identify` (then the model router). Not stored by the function. | A scan with Identify items with AI on |
| Item name (read by the model from the photo) and days left | Supabase `recipes` | Opening Use for food |
| Location rounded to 3 decimals (about 100 m) | Public Overpass API (OpenStreetMap), a third party | Toss and Give lookups. Distances are computed on the phone from the exact position. |
| Location, for nearby listings | Supabase `nearby_listings` | Opening Give for an object |
| Listing: title, category, location rounded to about 100 m, optional 1024 px EXIF-stripped photo, device id | Supabase `listings` and the public `listing-photos` bucket | "List item". Clients cannot read `device_id`; the photo path is a random UUID. |
| Claim: listing id and device id | Supabase `claim_listing` | Claim |
| Diversion: device id, tier, category id, kg, CO2e | Supabase `diversions` (write-only for clients) | Each completion tap, best effort |

With Use my location off, the fallback centre is used instead of GPS. With Identify
items with AI off, no photo or item name is sent.

## Project structure

```
lib/
  main.dart, bootstrap.dart, app.dart, providers.dart   entry, startup, router + shell, Riverpod wiring
  core/        decision_engine, disposal_rules (RuleBook), models, units, haptics
  data/        scan_api, scan_cache, image_prep (resize + EXIF strip), dropoff_repo,
               listing_repo, diversion_repo, photo_picker, settings_repo
  features/    scan, result (+ category picker), toss, use, give (+ list item),
               impact, settings, about, shared
  theme/       tokens, app_theme, motion
  widgets/     the Pebble kit (see above)
assets/        disposal_rules.json, seed/ (dropoffs, pantries), fonts/Nunito-VF.ttf, icon/
supabase/      migrations/0001..0003, seed.sql, functions/{identify,recipes,_shared}, README.md
test/          mirrors lib/ (core, data, features, widgets, theme, config, tool) + support/ fakes
tool/          eval/ (accuracy harness), make_icon.py + icon/ (sources), sync_rules.sh
docs/          demo-script.md, devpost-writeup.md, submission-checklist.md,
               demo/ (video, see docs/demo/README.md), superpowers/{specs,plans}
design/        directions.html, screens.html (mockups)
```

## Setup

Requirements: Flutter 3.47 or newer (built with 3.47.2; Dart `^3.13.2`; iOS
deployment target 15.0), Deno for the Edge Function tests, and, for the live backend, a
Supabase project plus an OpenAI-compatible model endpoint (we use a hosted 9router).

```sh
flutter pub get
flutter run \
  --dart-define=SUPABASE_URL=https://<PROJECT_REF>.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=<project anon key>
```

| Target | Notes |
| --- | --- |
| iOS simulator | Works for everything except the camera: the simulator has none, so the Scan screen cannot take photos. Use "Not sure? Pick from a list" to reach Result, Toss, Use and Give. Set a simulated location (Features, Location) or leave Use my location off. |
| Real iPhone | Use `flutter run --release -d <device id>` with the two defines. Grant camera and location ("While using"). Open `ios/Runner.xcworkspace` once in Xcode to pick a signing team if signing fails. |
| Android | Configured (manifest, icons) but not tested. |

Without the two `--dart-define` values the app still runs: scans report offline and
send you to the manual picker, Toss works from the seed, and My impact works. If the
Supabase URL is malformed the app still launches in that offline mode. Pass the anon
key on the command line only; it is not stored in the repo, and `.env` is git-ignored.

## Supabase setup

Full steps, the `claim_listing` and `nearby_listings` RPC contracts, curl checks and
notes on what was tested locally are in [`supabase/README.md`](supabase/README.md).
In short:

1. Create a project, then `supabase link --project-ref <ref>` and `supabase db push`.
   Migrations: `0001_init.sql` (PostGIS, `listings` / `claims` / `diversions`, RLS,
   `claim_listing`), `0002_nearby.sql` (`nearby_listings` RPC, public
   `listing-photos` bucket), `0003_privacy.sql` (clients cannot read
   `listings.device_id`; `photo_url` must match an anchored Supabase storage URL).
2. Run `supabase/seed.sql` (25 demo listings near Northeastern).
3. `tool/sync_rules.sh` copies `assets/disposal_rules.json` to
   `supabase/functions/_shared/` so `identify` knows the same category ids. Re-run it
   and redeploy `identify` whenever the rules change.
4. `supabase secrets set ROUTER_BASE_URL=... ROUTER_API_KEY=... ROUTER_MODEL=...`, then
   `supabase functions deploy identify` and `recipes`. Decide the JWT question first
   (legacy anon key, or `--no-verify-jwt`); it is explained in `supabase/README.md`.
5. Set a spend limit on the router key before the repo or app is public. The
   functions have no per-user rate limit.

Accuracy evaluation (photograph about 60 items, run the real function, write
`docs/eval-results.md`) is in [`tool/eval/README.md`](tool/eval/README.md).

## Testing

```sh
flutter analyze
flutter test                      # 633 tests: engine, rules, repos, settings, screens, widgets, eval harness
deno test supabase/functions/     # 46 tests: handlers, validators, JSON extraction, LLM client; no network or keys
```

The Edge Function tests inject a fake model, so they need neither keys nor the
network. Counts are from the last run on this commit and will drift as tests are added.

## Rules data

`assets/disposal_rules.json` is the single source of truth for disposal advice: 43
categories (12 hazardous, 7 food, 24 object). Every category has:

- `id`, `name`, `kind`, an `emoji` (shown in the medallion) and a one-sentence
  `headline` (the Result and Toss answer, at most 60 characters, taken from the rule);
- `hazard` note, long `guidance` paragraph and the official `source` page it came from;
- `osmFilter`, the OSM tag filter for valid drop-offs (empty for 15 categories with
  no drop-off concept), and an optional `nearbyCaveat` for proxy filters;
- `reuseTip` (objects), `kgPerItem` and `co2ePerItem`, and `divertsFromTrash` (false for
  8 categories whose own guidance says household trash, so they count as zero impact).

The model picks an id from this list; it never writes rules text.

## App icon and launch screen

The Pebble icon (white pebble with a camera lens and an amber dot on a blue-to-green
gradient) is generated by `tool/make_icon.py` (needs Pillow):

```sh
python3 -m venv /tmp/icon-venv && /tmp/icon-venv/bin/pip install pillow
/tmp/icon-venv/bin/python tool/make_icon.py
```

It writes the iOS AppIcon set and launch image, the Android launcher icons, and
`assets/icon/icon.png` and `icon_foreground.png`. `tool/icon/*.svg` are the older
vector sources. `dart run flutter_launcher_icons` (a dev dependency) can regenerate
platform icons from `assets/icon/`; if you run it, check
`git diff ios/Runner.xcodeproj/project.pbxproj` and revert the
`ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS` change.

## What is verified and what is not

Verified by automated tests in this repo (no network): the decision engine and impact
math, the rules table (unique ids, guidance, source, positive kg and CO2e, drop-off
filters on hazardous ones), the scan API (cache, thresholds, failure mapping), the
drop-off repository (Overpass parsing, seed fallback, expiry), the settings
repository and its wiring into the data layer, every screen including Settings,
the Pebble widget kit and tokens, local persistence, EXIF stripping, the portrait
lock, and the Edge Function handlers and validators with a fake model.

Not verified by anything in this repo:

- **Live backend end to end.** `supabase/README.md` records a deployed project, but no
  live `identify`, `recipes`, `claim_listing`, listing photo upload or `diversions`
  mirror run is recorded here. PostGIS behavior was only exercised against stand-in
  functions (see `supabase/README.md`).
- **Device camera and the Pebble UI on hardware.** The camera path is covered with a
  fake gateway; no physical-phone run is recorded.
- **Accuracy numbers.** There are no eval results yet: category accuracy, fallback
  rate and latency come from `tool/eval/` and are written to `docs/eval-results.md`
  only from a real run. Nothing in this repo quotes numbers that were not measured.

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
- **Font:** Nunito, under the SIL Open Font License 1.1. The license text is in
  `assets/fonts/` and listed on the app's licenses page.
- Code dependencies keep their own licenses, shown on the same page.

## Known limitations

- **Accounts do not secure claims yet, so identity is still a client claim.** `claim_listing` trusts the
  `device_id` the app sends. Anyone holding the public key can claim as any device id,
  or insert `diversions` rows (that policy is open). There is no rate limiting on the
  tables or on `identify` / `recipes`; the only cap is the spend limit on the router key.
- **The `listing-photos` bucket allows anonymous uploads** (insert-only, 2 MB, jpeg /
  png / webp) and is publicly readable. Nothing moderates what is uploaded.
- **Listings are not private.** A listing stores the location you listed from (or the
  campus fallback when location is off), rounded to about 100 m, and an optional photo.
  Its location is visible to anyone holding the public key, because that is how a
  neighbor finds it. Scan photos are not stored by `identify`.
- **The Give form is minimal.** Title, fixed category, pickup location and an optional
  photo. No description or condition fields.
- **No pickup flow.** "Claim" marks a listing claimed and records which device claimed
  it. The lister is not notified and there is no messaging. Claiming does not count
  toward My impact; listing your own item does.
- **Swap listings are seeded demo data.** The 25 listings near Northeastern come from
  `supabase/seed.sql` and are tagged `demo`. There is no real user base.
- **Your approximate location goes to a public API.** The Overpass lookup sends a
  location rounded to about 100 m to a third-party service. Nearby listings send it to
  Supabase.
- **iOS first.** Android is configured but untested. Portrait only, no dark mode,
  English only.
- **Trash-bound items are not counted as diverted.** When a category's own guidance sends
  the item to household trash (alkaline batteries, dried latex paint, LED bulbs, foam
  packaging, hangers and a few more), Toss shows "Got it", logs nothing and adds no kg
  or CO2e.
- **Manual picks of objects only reach Toss.** The manual picker has no "still works?"
  toggle, so an object chosen by hand is treated as not reusable (food still gets Use).
  Use the camera path for Give on objects.
- **The completion buttons are self-reported.** The app cannot confirm that someone
  actually reached a drop-off, so the numbers count confirmations, not deliveries.
- **CO2e and kg are rough estimates.** Per-item masses and factors are rounded
  order-of-magnitude values, not measurements.
- **Boston only.** Rules text and the seed are Boston-area; OSM drop-offs work anywhere
  but the guidance does not. Dated seed entries expire (the Boston Zero Waste Day entry
  ended 2026-11-21).
- **Drop-off tags are not guarantees.** Some categories use a proxy filter (for example
  any pharmacy); those show a caveat. Always check hours and acceptance with the site.
- **Recognition can be wrong.** The model can mislabel an item; the 0.6 threshold and
  the manual picker are the safety net, and accuracy is unmeasured until the eval is run.
