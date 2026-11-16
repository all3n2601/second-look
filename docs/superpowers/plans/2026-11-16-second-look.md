# Second Look Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Flutter app where one camera scan routes any item to the best action (Use it, Give it, Toss it right), with a measurable impact screen, for Arbiter Hacks V1 Theme Track.

**Architecture:** Pure-Dart decision engine and curated disposal-rules table (rules are data, never LLM output). A Supabase Edge Function proxies a vision LLM and returns a fixed JSON contract. Drop-offs come from OpenStreetMap Overpass with a curated seed fallback. Swap listings live in Supabase/PostGIS. Everything user-facing degrades to a manual category picker rather than guessing.

**Tech Stack:** Flutter (stable), Riverpod, go_router, `camera`, `image`, `geolocator`, `flutter_map` + `latlong2`, `http`, `supabase_flutter`, `sqflite`, `shared_preferences`, `crypto`, `uuid`, `url_launcher`, `mocktail`; Supabase (Postgres + PostGIS, Storage, Edge Functions on Deno); Claude `claude-haiku-5-5` via the Messages API with image input.

**Spec:** `docs/superpowers/specs/2026-11-16-second-look-design.md`

## Global Constraints

- Deadline: Dec 21, 2026, 12:00am EST. Internal target: submitted Dec 18.
- Solo build, free tiers only.
- Target iOS (primary), Android if time allows. No web/desktop.
- Demo city: Boston (Northeastern). Fallback coordinates `42.3398, -71.0892`.
- API keys never in the app binary. The LLM key lives only as a Supabase secret `ANTHROPIC_API_KEY`. The app receives `SUPABASE_URL` and `SUPABASE_ANON_KEY` via `--dart-define`.
- Disposal rules come only from `assets/disposal_rules.json`. The model returns a `category_id`, never rule text.
- LLM output contract (exact): `item_name`, `kind` (`food|object|hazardous|unknown`), `category_id`, `confidence` (0.0–1.0), `condition` (`good|fair|poor|n/a`), `days_left` (int or null), `reusable` (bool).
- Confidence threshold for acting on a scan: `0.6`. Below it, or `unknown`, or an unrecognized `category_id`: show manual picker.
- Seeded swap listings are fake and flagged `is_demo = true`; the writeup says so.
- Drop-off and pantry seed entries must be real places copied from a cited source (`source` URL per entry). Never invent addresses.
- Every task ends with `flutter analyze` clean and `flutter test` green before its commit.
- Visual design follows `design/screens.html` (Disposition Tag): tokens from `lib/theme/tokens.dart`, fonts bundled in `assets/fonts` (never fetched at runtime), tier colors Use `#2F7A52`, Give `#2F5FD0`, Toss `#F2A900`, button and toast copy "Mark done" / "Marked done".
- Never cut: Scan, Result, TOSS detail, Impact. Cut order if behind: Android, then USE-for-objects, then listing creation.

## Schedule (35 days, solo)

| Dates | Tasks | Gate |
|---|---|---|
| Nov 16–22 | 1, 2, 1b, 3 | Decision engine + rules tested |
| Nov 23–29 (Thanksgiving Nov 26) | 4–6 | Real scan returns contract JSON from device; drop-offs resolve |
| Nov 30–Dec 6 | 7–9 | Scan → Result → TOSS works end to end. **Dec 1 checkpoint:** if behind, apply cut order now |
| Dec 7–13 | 10–12 | GIVE, USE, Impact working |
| Dec 14–18 | 13–15 | Eval numbers, demo video, submit Dec 18 |

## Review Focus

Failure modes the spec implies that no feature test would otherwise hit. Each has a pinned test in the owning task.

1. Camera permission denied → manual picker, no crash. (Task 8)
2. Location permission denied or GPS unavailable → fall back to Northeastern coordinates and label results "near Northeastern". (Task 7)
3. Offline or Edge Function slower than 8s → manual picker, plus cached result if the same image hash was seen. (Task 5)
4. LLM returns a `category_id` not in the rules table, or malformed JSON → treated as `unknown`. (Tasks 4, 5)
5. Overpass slow, empty, or malformed → seed fallback; if seed has nothing for the category, show the generic "check your city's waste site" card instead of an empty map. (Task 6)

Also pinned: same device cannot claim the same listing twice (Task 10); a claimed listing disappears from browse (Task 10).

## File Structure

```
second-look/
  assets/
    disposal_rules.json
    seed/dropoffs_boston.json
    seed/pantries_boston.json
  lib/
    main.dart                      # init Supabase, runApp
    app.dart                       # MaterialApp.router, theme, bottom nav shell
    core/
      models.dart                  # ScanResult, ItemKind, Condition, Tier, ActionOption, DropOff, Listing, Diversion
      disposal_rules.dart          # DisposalRule, RuleBook
      decision_engine.dart         # decide(), impactFor()
    data/
      scan_api.dart                # identify() over HTTP, gating, cache
      scan_cache.dart              # sqflite: image hash -> ScanResult, history
      dropoff_repo.dart            # Overpass + seed
      listing_repo.dart            # Supabase listings/claims
      diversion_repo.dart          # sqflite log + best-effort Supabase insert
    providers.dart                 # deviceId, location, repos
    features/
      scan/scan_screen.dart
      scan/camera_gateway.dart
      result/result_screen.dart
      result/category_picker.dart
      toss/toss_screen.dart
      give/give_screen.dart
      use/use_screen.dart
      impact/impact_screen.dart
  supabase/
    migrations/0001_init.sql
    seed.sql
    functions/_shared/disposal_rules.json     # copy, see tool/sync_rules.sh
    functions/identify/{index.ts,validate.ts,validate_test.ts}
    functions/recipes/index.ts
  tool/
    sync_rules.sh
    eval/eval.dart
  test/ (mirrors lib/)
```

---

### Task 1: Scaffold, dependencies, app shell

**Files:**
- Create: Flutter project in `second-look/` (existing `docs/` stays), `lib/main.dart`, `lib/app.dart`
- Modify: `pubspec.yaml`, `ios/Runner/Info.plist`, `android/app/src/main/AndroidManifest.xml`
- Test: `test/app_test.dart` (replace generated `test/widget_test.dart`)

**Interfaces:**
- Produces: `class SecondLookApp extends ConsumerWidget` in `lib/app.dart` with a bottom navigation shell with two tabs labeled `Scan` and `Impact`; `AppRouter` via `go_router` with routes `/scan`, `/impact` (later tasks add `/result`, `/toss`, `/give`, `/use`).

- [ ] **Step 1:** In `second-look/`, run `flutter create --org edu.northeastern.secondlook --project-name second_look --platforms ios,android .` then `git init` and a `.gitignore` entry for `.env`, `*.local.json`.
- [ ] **Step 2:** Add every package listed in Tech Stack to `pubspec.yaml` (`mocktail` under dev_dependencies); declare `assets/` and `assets/seed/` in the flutter section. Run `flutter pub get`.
- [ ] **Step 3:** Add iOS `NSCameraUsageDescription` and `NSLocationWhenInUseUsageDescription` strings; add Android `CAMERA`, `ACCESS_FINE_LOCATION`, `INTERNET` permissions.
- [ ] **Step 4: Write the failing test** in `test/app_test.dart`:

```dart
testWidgets('app shows Scan and Impact tabs', (tester) async {
  await tester.pumpWidget(const ProviderScope(child: SecondLookApp()));
  await tester.pumpAndSettle();
  expect(find.text('Scan'), findsWidgets);
  expect(find.text('Impact'), findsOneWidget);
});
```

- [ ] **Step 5:** Run `flutter test test/app_test.dart`. Expected: FAIL (`SecondLookApp` undefined).
- [ ] **Step 6:** Implement `SecondLookApp` in `lib/app.dart`; placeholder `Scaffold` bodies for each route. `main.dart` calls `Supabase.initialize` using `String.fromEnvironment('SUPABASE_URL')` and `'SUPABASE_ANON_KEY'` only when both are non-empty, so tests and offline runs don't crash.
- [ ] **Step 7:** Run `flutter test` and `flutter analyze`. Expected: PASS, no issues.
- [ ] **Step 8:** `flutter run -d <iOS device or simulator>` and confirm both tabs render. Then commit: `git add -A && git commit -m "chore: scaffold Flutter app and shell"`.

---

### Task 1b: Design system (tokens, theme, fonts, StampBadge)

**Files:**
- Create: `lib/theme/tokens.dart`, `lib/theme/app_theme.dart`, `lib/widgets/stamp_badge.dart`, `assets/fonts/` (Big Shoulders Display and Public Sans, both SIL OFL, from the `google/fonts` GitHub repo)
- Modify: `pubspec.yaml` (declare font families `BigShoulders` and `PublicSans`), `lib/app.dart` (use `buildTheme()`), `lib/features`-level placeholders only if needed to compile
- Test: `test/theme/tokens_test.dart`, `test/widgets/stamp_badge_test.dart`

**Design reference:** `design/screens.html` (open it to see the Disposition Tag language: palette, type scale, stamp, tag shape). The spec and this task win over the HTML if they differ.

**Interfaces:**
- Consumes: `Tier` enum from `lib/core/models.dart` (Task 2). Execute this task after Task 2.
- Produces:
  - `class Tokens` with `static const Color` values: `paper 0xFFE8EBE4`, `paper2 0xFFDAE0D3`, `card 0xFFF5F7F1`, `ink 0xFF1F2A27`, `ink2 0xFF4F5C57`, `use 0xFF2F7A52`, `give 0xFF2F5FD0`, `toss 0xFFF2A900`, `red 0xFFD13B2E`; `static Color tierColor(Tier t)`; `static Color onTier(Tier t)` (ink on toss, white on use/give); `static const String displayFont = 'BigShoulders'; static const String bodyFont = 'PublicSans';`
  - `ThemeData buildTheme()`: Material 3 off or minimal, scaffold background `paper`, text in `ink`, `PublicSans` body (15 default, 13 small, 22 title), pill `FilledButton` style (ink fill, paper text, 48 min height), no default elevation shadows.
  - `enum StampSize { small, large }`; `class StampBadge extends StatefulWidget { const StampBadge({super.key, required Tier tier, StampSize size = StampSize.large, bool animate = true}); }` shows `USE`, `GIVE`, or `TOSS` in `displayFont` weight 900, double border, rotated -3 degrees (about -0.0524 rad). On first build it scales from 1.9 to 1.0 over 300 ms with an ease-out curve while fading in; tapping replays it. If `MediaQuery.disableAnimations` is true or `animate` is false it renders at rest immediately.

- [ ] **Step 1: Write the failing tests:**

```dart
test('tierColor maps use/give/toss to the token colors', ...);
test('onTier text meets 4.5:1 contrast on every tier color', ...);   // compute WCAG ratio in the test
testWidgets('StampBadge shows USE, GIVE, TOSS labels', ...);
testWidgets('StampBadge at rest is rotated about -3 degrees', ...);   // find Transform.rotate, angle within 0.001 of -0.0524
testWidgets('StampBadge renders at full scale immediately when animations are disabled', ...);
testWidgets('StampBadge scales down to 1.0 after 300 ms when animated', ...);
testWidgets('buildTheme uses PublicSans and paper background', ...);
```

- [ ] **Step 2:** Run `flutter test test/theme test/widgets`. Expected: FAIL.
- [ ] **Step 3:** Download the two font families from `https://github.com/google/fonts/tree/main/ofl/bigshouldersdisplay` and `.../ofl/publicsans` into `assets/fonts/`, plus their `OFL.txt` license files. If only variable fonts exist, declare them with explicit weights in `pubspec.yaml` and apply `FontVariation('wght', n)` via `TextStyle.fontVariations`; weights 400/600/700 (Public Sans) and 800/900 (Big Shoulders) must render visibly different.
- [ ] **Step 4:** Implement `Tokens`, `buildTheme`, and `StampBadge`. Wire `buildTheme()` into `SecondLookApp`.
- [ ] **Step 5:** Run `flutter test` and `flutter analyze`. Expected: PASS, no issues.
- [ ] **Step 6:** Commit: `feat: design tokens, theme, and stamp badge`.

---

### Task 2: Models and disposal rules table

**Files:**
- Create: `lib/core/models.dart`, `lib/core/disposal_rules.dart`, `assets/disposal_rules.json`
- Test: `test/core/disposal_rules_test.dart`

**Interfaces:**
- Produces (`models.dart`):
  - `enum ItemKind { food, object, hazardous, unknown }`
  - `enum Condition { good, fair, poor, na }`
  - `enum Tier { use, give, toss }`
  - `class ScanResult { final String itemName; final ItemKind kind; final String categoryId; final double confidence; final Condition condition; final int? daysLeft; final bool reusable; factory ScanResult.fromJson(Map<String, dynamic>); Map<String, dynamic> toJson(); }` (JSON keys exactly as the contract)
  - `class ActionOption { final Tier tier; final String title; final String subtitle; }`
- Produces (`disposal_rules.dart`):
  - `class DisposalRule { final String id; final String name; final ItemKind kind; final String hazard; final String guidance; final String osmFilter; final String? reuseTip; final double kgPerItem; final double co2ePerItem; }`
  - `class RuleBook { static Future<RuleBook> load(AssetBundle bundle); factory RuleBook.fromJson(String json); DisposalRule? byId(String id); List<DisposalRule> get all; }`

- [ ] **Step 1: Write the failing tests:**

```dart
test('rule ids are unique', ...);                         // set length == list length
test('every rule has guidance, positive kg and co2e', ...);
test('every hazardous rule has a non-empty osmFilter', ...);
test('byId returns null for an unknown id', ...);
test('rulebook has at least 15 categories', ...);          // raised to 40 in Task 14
test('ScanResult.fromJson parses the contract', ...);      // days_left null, condition "n/a" -> Condition.na
```

- [ ] **Step 2:** Run `flutter test test/core/disposal_rules_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement models and `RuleBook` in the two files. `osmFilter` is an Overpass tag filter string such as `["amenity"="recycling"]["recycling:batteries"="yes"]`.
- [ ] **Step 4:** Write `assets/disposal_rules.json` with at least these ids: `battery_alkaline`, `battery_lithium`, `battery_lead_acid`, `ewaste_small`, `ewaste_charger_cable`, `bulb_cfl`, `bulb_led`, `paint_latex`, `vape_ecig`, `sharps`, `textile`, `propane_cylinder`, `cooking_oil`, `medication`, `small_appliance`, `food_scraps`, `food_packaged`. Guidance text must be sourced from Boston Public Works or MassDEP pages (put the URL in a `source` field per rule); no placeholder text. Kg values are per-item estimates; CO2e values follow the EPA WARM method and the method is stated in a top-level `method` field.
- [ ] **Step 5:** Run tests. Expected: PASS.
- [ ] **Step 6:** Commit: `feat: models and curated disposal rules`.

---

### Task 3: Decision engine and impact math

**Files:**
- Create: `lib/core/decision_engine.dart`
- Test: `test/core/decision_engine_test.dart`

**Interfaces:**
- Consumes: `ScanResult`, `DisposalRule`, `ActionOption`, `Tier` from Task 2.
- Produces:
  - `const double kMinConfidence = 0.6;`
  - `List<ActionOption> decide(ScanResult scan, DisposalRule? rule);` Pure, no I/O. Empty list means "ask the user to pick a category".
  - `class Impact { final double kg; final double co2eKg; }`
  - `Impact impactFor(Tier tier, DisposalRule rule);` CO2e = `rule.co2ePerItem` × tier factor: use `1.0`, give `0.8`, toss `0.3`. These factors are my estimates; the writeup states them as such.

Rules for `decide`:
- `rule == null`, `kind == unknown`, or `confidence < kMinConfidence` → `[]`.
- `hazardous` → `[toss]` only.
- `food`: `daysLeft == null` → `[use, toss]`; `< 0` → `[toss]`; `0` → `[use, toss]`; `>= 1` → `[use, give, toss]`.
- `object`: `reusable && condition in {good, fair}` → `[use?, give, toss]` where `use` appears first only if `rule.reuseTip != null`; otherwise `[toss]`.

- [ ] **Step 1: Write the failing tests** (build a `ScanResult`/`DisposalRule` fixture helper in the test file):

```dart
test('hazardous yields only toss', ...);
test('food with 3 days left yields use, give, toss in order', ...);
test('food with 0 days left omits give', ...);
test('spoiled food (days_left -1) yields only toss', ...);
test('food with null days_left yields use, toss', ...);
test('reusable object in good condition with reuseTip yields use, give, toss', ...);
test('reusable object without reuseTip yields give, toss', ...);
test('object in poor condition yields only toss', ...);
test('confidence 0.59 yields empty, 0.6 yields actions', ...);
test('unknown kind or null rule yields empty', ...);
test('impactFor applies tier factors 1.0 / 0.8 / 0.3', ...);
```

- [ ] **Step 2:** Run `flutter test test/core/decision_engine_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement `decide` and `impactFor`. Titles and subtitles come from the rule (`reuseTip`, `guidance` first sentence) so the engine stays pure.
- [ ] **Step 4:** Run tests. Expected: PASS.
- [ ] **Step 5:** Commit: `feat: decision engine and impact math`.

---

### Task 4: Supabase backend and `identify` function

**Files:**
- Create: `supabase/migrations/0001_init.sql`, `supabase/seed.sql`, `supabase/functions/identify/index.ts`, `supabase/functions/identify/validate.ts`, `tool/sync_rules.sh`
- Test: `supabase/functions/identify/validate_test.ts`

**Interfaces:**
- Produces (`validate.ts`): `export function validateScan(raw: unknown, knownIds: Set<string>): ScanContract | null` — returns `null` for malformed JSON shape, out-of-range confidence, or a `category_id` not in `knownIds` and not `"unknown"`.
- Produces (HTTP): `POST /functions/v1/identify` with body `{ image_base64: string, mime: "image/jpeg" }` → `200` with the contract JSON, or `200` with `kind: "unknown", confidence: 0` when validation fails (never a 5xx for model weirdness). Rejects bodies over 1.5 MB with `413`.
- Produces (SQL): tables `listings(id uuid pk, device_id text, title text, photo_url text, category_id text, lat double precision, lng double precision, status text default 'open', is_demo boolean default false, created_at timestamptz default now())`, `claims(id uuid pk, listing_id uuid references listings, device_id text, created_at timestamptz default now(), unique(listing_id, device_id))`, `diversions(id uuid pk, device_id text, tier text, category_id text, kg double precision, co2e_kg double precision, created_at timestamptz default now())`; PostGIS index on listings location; RLS enabled with: select on listings where `status = 'open'`; insert on all three; no update/delete from clients except a `claim_listing(listing_id uuid, device_id text)` RPC that inserts the claim and sets `status = 'claimed'` atomically.

- [ ] **Step 1:** Write `tool/sync_rules.sh` copying `assets/disposal_rules.json` to `supabase/functions/_shared/disposal_rules.json`. Run it.
- [ ] **Step 2: Write the failing tests** in `validate_test.ts` (Deno):

```ts
Deno.test("accepts a valid contract", ...);
Deno.test("rejects category_id not in known ids", ...);   // Review Focus 4
Deno.test("rejects confidence 1.2 and -0.1", ...);
Deno.test("rejects missing fields and non-object input", ...);
Deno.test("accepts category_id 'unknown' with kind 'unknown'", ...);
```

- [ ] **Step 3:** Run `deno test supabase/functions/identify/validate_test.ts`. Expected: FAIL.
- [ ] **Step 4:** Implement `validateScan`, then `index.ts`: loads the shared rules, builds a prompt that lists every valid `category_id` and demands JSON-only output matching the contract, calls Claude (`claude-haiku-5-5`) with the image, parses and validates, returns the safe-unknown response on any failure. Read `ANTHROPIC_API_KEY` from `Deno.env`.
- [ ] **Step 5:** Run tests. Expected: PASS.
- [ ] **Step 6:** Write migration and `seed.sql` (about 25 demo listings around Northeastern, each `is_demo = true`, titles/categories plausible for dorm move-out, no real people). Create the Supabase project, run `supabase db push`, `supabase secrets set ANTHROPIC_API_KEY=...`, `supabase functions deploy identify`.
- [ ] **Step 7: Verify live:** `curl` the deployed function with a photo of AA batteries. Expected: JSON with `category_id: "battery_alkaline"` and `confidence >= 0.6`. Also curl with a 2 MB body. Expected: `413`.
- [ ] **Step 8:** Commit: `feat: supabase schema, identify function, seed`.

---

### Task 5: ScanApi client, cache, gating

**Files:**
- Create: `lib/data/scan_api.dart`, `lib/data/scan_cache.dart`
- Test: `test/data/scan_api_test.dart`

**Interfaces:**
- Consumes: `ScanResult` (Task 2), `RuleBook` (Task 2).
- Produces:
  - `class ScanOutcome { final ScanResult? result; final ScanFailure? failure; }` with `enum ScanFailure { offline, timeout, unrecognized }`. `result` non-null means usable (known category, confidence ≥ 0.6).
  - `class ScanApi { ScanApi({required http.Client client, required Uri endpoint, required String anonKey, required RuleBook rules, required ScanCache cache, Duration timeout = const Duration(seconds: 8)}); Future<ScanOutcome> identify(Uint8List jpegBytes); }`. Downscales to max edge 1024px at JPEG quality 80 before hashing and sending; cache key is the sha256 of the downscaled bytes.
  - `class ScanCache { Future<ScanResult?> get(String hash); Future<void> put(String hash, ScanResult r); Future<List<ScanResult>> recent({int limit = 10}); Future<int> hazardousScanCount(); }` backed by sqflite (`hazardousScanCount` counts stored scans with `kind == hazardous`; Task 12 uses it as the denominator of the success metric).

- [ ] **Step 1: Write the failing tests** (fake `http.Client` via `mocktail`, in-memory cache fake):

```dart
test('valid known-category response yields a result', ...);
test('confidence below 0.6 yields failure unrecognized', ...);
test('category_id not in rulebook yields unrecognized', ...);   // Review Focus 4
test('malformed JSON yields unrecognized', ...);
test('timeout yields failure timeout when no cache entry', ...);  // Review Focus 3
test('socket error yields offline when no cache entry', ...);
test('same image after a failure returns cached result without network', ...);
test('request body contains downscaled image under 1.5MB', ...);
```

- [ ] **Step 2:** Run `flutter test test/data/scan_api_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement. Order inside `identify`: downscale → hash → cache hit returns immediately → network with timeout → parse and gate → write cache only on usable results.
- [ ] **Step 4:** Run tests. Expected: PASS.
- [ ] **Step 5:** Commit: `feat: scan api with cache and gating`.

---

### Task 6: Drop-off repository

**Files:**
- Create: `lib/data/dropoff_repo.dart`, `assets/seed/dropoffs_boston.json`, `assets/seed/pantries_boston.json`
- Test: `test/data/dropoff_repo_test.dart`, `test/fixtures/overpass_batteries.json`

**Interfaces:**
- Consumes: `DisposalRule` (Task 2).
- Produces:
  - `class DropOff { final String name; final double lat; final double lng; final String? address; final double distanceMeters; final String source; }` in `models.dart`.
  - `const String kPantryKey = 'food_pantry';`
  - `String buildOverpassQuery(String osmFilter, double lat, double lng, int radiusMeters);`
  - `List<DropOff> parseOverpass(String json, double fromLat, double fromLng);` sorted by distance, drops elements without coordinates.
  - `class DropOffRepo { DropOffRepo({required http.Client client, required RuleBook rules, required Future<String> Function(String assetPath) loadAsset}); Future<List<DropOff>> nearest(String key, double lat, double lng, {int limit = 5}); }` where `key` is a rule id or `kPantryKey`. Tries Overpass with a 4s timeout and 5 km radius; on timeout, error, malformed body, or zero results, falls back to the seed filtered by key. Returns `[]` only when both are empty.
- Seed schema: `{ "name", "lat", "lng", "address", "categories": [ids], "source": url }`. Collect about 30 real Boston-area entries from the city hazardous-waste page, retailer take-back pages (battery, e-waste, bulb), and local food pantries. Each must carry its real `source` URL.

- [ ] **Step 1: Write the failing tests:**

```dart
test('buildOverpassQuery embeds filter, radius, and coordinates', ...);
test('parseOverpass sorts nearest first and skips elements without lat/lon', ...);
test('nearest uses Overpass results when available', ...);
test('falls back to seed on timeout', ...);                  // Review Focus 5
test('falls back to seed on malformed JSON', ...);
test('falls back to seed on empty Overpass result', ...);
test('returns empty list when seed has nothing for the key', ...);
test('pantry key returns pantries only', ...);
```

- [ ] **Step 2:** Run `flutter test test/data/dropoff_repo_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement. Use `http.post` to `https://overpass-api.de/api/interpreter` with `data=` form body; haversine for distance.
- [ ] **Step 4:** Build the two seed files. Run a unit test that every seed entry has a non-empty `source` and coordinates inside the Boston bounding box.
- [ ] **Step 5:** Run tests. Expected: PASS.
- [ ] **Step 6:** Commit: `feat: dropoff repository with seed fallback`.

---

### Task 7: Providers (device id, location, wiring)

**Files:**
- Create: `lib/providers.dart`
- Test: `test/providers_test.dart`

**Interfaces:**
- Produces:
  - `const LatLng kFallbackLocation = LatLng(42.3398, -71.0892);`
  - `class UserLocation { final LatLng point; final bool isFallback; }`
  - `final deviceIdProvider = FutureProvider<String>` — uuid persisted in `shared_preferences`, stable across restarts.
  - `final locationProvider = FutureProvider<UserLocation>` — uses `geolocator`; permission denied, services off, or error → `UserLocation(kFallbackLocation, isFallback: true)`.
  - Providers for `ruleBookProvider`, `scanApiProvider`, `dropOffRepoProvider`, `listingRepoProvider`, `diversionRepoProvider` (the last two are created in Tasks 10 and 12; stub as `UnimplementedError` here).
  - `abstract class LocationGateway { Future<LatLng?> current(); }` so tests inject fakes.

- [ ] **Step 1: Write the failing tests:**

```dart
test('deviceId is generated once and reused', ...);
test('location denied falls back to Northeastern and flags isFallback', ...);   // Review Focus 2
test('location error falls back and flags isFallback', ...);
test('location granted returns the real point with isFallback false', ...);
```

- [ ] **Step 2:** Run `flutter test test/providers_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement providers; `LocationGateway` default implementation wraps `Geolocator`.
- [ ] **Step 4:** Run tests. Expected: PASS.
- [ ] **Step 5:** Commit: `feat: providers for device id and location`.

---

### Task 8: Scan and Result screens

**Files:**
- Create: `lib/features/scan/camera_gateway.dart`, `lib/features/scan/scan_screen.dart`, `lib/features/result/result_screen.dart`
- Modify: `lib/app.dart` (routes `/result`)
- Test: `test/features/scan_screen_test.dart`, `test/features/result_screen_test.dart`

**Interfaces:**
- Consumes: `ScanApi.identify` (Task 5), `decide` (Task 3), `RuleBook` (Task 2).
- Produces:
  - `abstract class CameraGateway { Future<bool> init(); Widget preview(); Future<Uint8List> capture(); void dispose(); }` (`init` returns `false` when permission is denied or no camera).
  - `ScanScreen`: shows preview and shutter; while identifying shows a progress state; on `ScanOutcome.result` navigates to `/result` passing the `ScanResult`; on failure navigates to `/result` with no result and the failure so the picker opens (Task 13).
  - `ResultScreen({required ScanResult scan})`: item tag (name, confidence), then the first `ActionOption` from `decide` as a tall block in its tier color with a `StampBadge` (hazard-stripe left edge when `kind == hazardous`), and the remaining options as slim rows, in order, each tappable to `/toss`, `/give`, `/use`. Layout and copy follow `design/screens.html` (Result screens). Hazardous results show the note "Use and Give aren't offered for hazardous items."

- [ ] **Step 1: Write the failing tests** (fake `CameraGateway`, fake `ScanApi`):

```dart
testWidgets('camera permission denied shows manual picker entry, not a crash', ...);  // Review Focus 1
testWidgets('tapping shutter shows progress then navigates to result', ...);
testWidgets('result shows USE block then GIVE and TOSS rows in order for fresh food', ...);
testWidgets('hazardous result shows only the TOSS block and the explanatory note', ...);
testWidgets('tapping the TOSS block navigates to /toss with the rule id', ...);
```

- [ ] **Step 2:** Run `flutter test test/features`. Expected: FAIL.
- [ ] **Step 3:** Implement the gateway (wraps the `camera` package) and both screens.
- [ ] **Step 4:** Run tests. Expected: PASS.
- [ ] **Step 5: Verify on device:** with `--dart-define` values from Task 4, scan AA batteries and a banana. Expected: Result screen shows TOSS-only for batteries and USE/GIVE/TOSS for the banana within about 3s.
- [ ] **Step 6:** Commit: `feat: scan and result screens`.

---

### Task 9: TOSS detail screen

**Files:**
- Create: `lib/features/toss/toss_screen.dart`
- Modify: `lib/app.dart` (route `/toss`)
- Test: `test/features/toss_screen_test.dart`

**Interfaces:**
- Consumes: `DropOffRepo.nearest(key, lat, lng)` (Task 6), `locationProvider` (Task 7), `DisposalRule` (Task 2).
- Produces: `TossScreen({required String ruleId})` with: hazard line, guidance text, the rule's `nearbyCaveat` (when non-null) as a one-line note above the list, `flutter_map` with markers for up to 5 drop-offs, a list with distance and a "Directions" button that opens Apple/Google Maps via `url_launcher`, and a "Mark done" button (wired to the diversion log in Task 12; until then a callback parameter `onDone`).
- When `isFallback` is true, a header reads "Showing places near Northeastern". When the repo returns `[]`, show a card "No drop-off found. Check your city's waste site" linking to the rule's `source`.

- [ ] **Step 1: Write the failing tests** (fake repo, fake location):

```dart
testWidgets('shows guidance and up to 5 drop-offs sorted nearest first', ...);
testWidgets('fallback location shows the near-Northeastern header', ...);   // Review Focus 2
testWidgets('empty drop-off list shows the check-your-city card, not an empty map', ...);  // Review Focus 5
testWidgets('directions button launches a maps url with the drop-off coordinates', ...);
```

- [ ] **Step 2:** Run `flutter test test/features/toss_screen_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement. Map tiles use the OSM tile URL with a proper `userAgentPackageName`.
- [ ] **Step 4:** Run tests. Expected: PASS.
- [ ] **Step 5:** Commit: `feat: toss detail screen`.

---

### Task 10: Listings and GIVE screen

**Files:**
- Create: `lib/data/listing_repo.dart`, `lib/features/give/give_screen.dart`
- Modify: `lib/providers.dart` (`listingRepoProvider`), `lib/app.dart` (route `/give`), `lib/core/models.dart` (`Listing`)
- Test: `test/data/listing_repo_test.dart`, `test/features/give_screen_test.dart`

**Interfaces:**
- Produces:
  - `class Listing { final String id; final String title; final String? photoUrl; final String categoryId; final double lat; final double lng; final bool isDemo; }`
  - `abstract class ListingStore` (thin seam over Supabase for testing) and `class ListingRepo { Future<List<Listing>> nearby({required String categoryId, required double lat, required double lng, double radiusMeters = 3000}); Future<String> create({required String deviceId, required String title, required String categoryId, required double lat, required double lng, Uint8List? photo}); Future<ClaimResult> claim({required String listingId, required String deviceId}); }` with `enum ClaimResult { claimed, alreadyClaimed }`.
- `GiveScreen({required ScanResult scan})`: for `kind == food` shows nearest pantry (from `DropOffRepo` with `kPantryKey`); for objects shows "N similar items listed nearby" (open listings of the same category), the browse list with a Claim button, and a "List it" form (title prefilled from `itemName`, category fixed, optional photo).
- Demo listings render with a small "demo" tag.

- [ ] **Step 1: Write the failing tests:**

```dart
test('nearby returns only open listings within radius, nearest first', ...);
test('claiming the same listing twice from one device returns alreadyClaimed', ...);
test('a claimed listing no longer appears in nearby', ...);
test('create inserts a listing with the device id and category', ...);
testWidgets('object GIVE shows similar-item count and browse list', ...);
testWidgets('food GIVE shows nearest pantry instead of listings', ...);
testWidgets('demo listings show the demo tag', ...);
```

- [ ] **Step 2:** Run `flutter test test/data/listing_repo_test.dart test/features/give_screen_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement. `nearby` uses a Supabase RPC or `ST_DWithin` view over the PostGIS index (add the RPC to a new migration `0002_nearby.sql`). `claim` calls the `claim_listing` RPC from Task 4 and maps a unique-violation to `alreadyClaimed`.
- [ ] **Step 4:** Apply migration; verify live that a claim flips `status` and the listing disappears from `nearby`.
- [ ] **Step 5:** Run tests. Expected: PASS.
- [ ] **Step 6:** Commit: `feat: listings and give screen`.

---

### Task 11: USE screen and `recipes` function

**Files:**
- Create: `lib/features/use/use_screen.dart`, `supabase/functions/recipes/index.ts`
- Modify: `lib/app.dart` (route `/use`), `lib/data/scan_api.dart` (add `recipes`)
- Test: `test/features/use_screen_test.dart`, `test/data/recipes_test.dart`

**Interfaces:**
- Produces:
  - `POST /functions/v1/recipes` with `{ item_name: string, days_left: int|null }` → `{ recipes: [{ title: string, steps: string[] }] }`, 2 to 3 items, short steps; on any failure returns `{ recipes: [] }`.
  - `Future<List<Recipe>> ScanApi.recipes(String itemName, int? daysLeft)` and `class Recipe { final String title; final List<String> steps; }`.
- `UseScreen({required ScanResult scan})`: food shows "N days left" (or "Use today" at 0) and the recipes (loading and empty states handled); objects show `rule.reuseTip`.

- [ ] **Step 1: Write the failing tests:**

```dart
test('recipes parses a valid response into at most 3 Recipe objects', ...);
test('recipes returns empty list on error or malformed body', ...);
testWidgets('food shows days left and recipes', ...);
testWidgets('days_left 0 shows "Use today"', ...);
testWidgets('recipes failure shows a plain tip instead of an error', ...);
testWidgets('object shows the rule reuse tip', ...);
```

- [ ] **Step 2:** Run `flutter test test/features/use_screen_test.dart test/data/recipes_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement the function (same model as `identify`, JSON-only prompt, validate shape server-side) and the client method and screen.
- [ ] **Step 4:** Deploy: `supabase functions deploy recipes`. Verify with curl for `item_name: "bananas"`. Expected: 2 to 3 recipes.
- [ ] **Step 5:** Run tests. Expected: PASS.
- [ ] **Step 6:** Commit: `feat: use screen with recipes`.

---

### Task 12: Diversion log and Impact screen

**Files:**
- Create: `lib/data/diversion_repo.dart`, `lib/features/impact/impact_screen.dart`
- Modify: `lib/providers.dart` (`diversionRepoProvider`), `lib/features/toss/toss_screen.dart`, `give_screen.dart`, `use_screen.dart` (wire "Mark done" to `log`)
- Test: `test/data/diversion_repo_test.dart`, `test/features/impact_screen_test.dart`

**Interfaces:**
- Consumes: `impactFor` (Task 3), `deviceIdProvider` (Task 7).
- Produces:
  - `class DiversionSummary { final Map<Tier, int> itemsByTier; final double kg; final double co2eKg; final int total; final int hazardousScanned; }` (`hazardousScanned` comes from `ScanCache.hazardousScanCount()`; the metric line is `itemsByTier[Tier.toss]` of `hazardousScanned`)
  - `class DiversionRepo { Future<void> log({required Tier tier, required DisposalRule rule}); Future<DiversionSummary> summary(); }`. Writes to local sqflite first (source of truth for the screen), then a best-effort Supabase insert into `diversions` that never throws to the caller.
- `ImpactScreen`: totals per tier, kg, CO2e, and a plain line "X of Y scanned hard-to-dispose items sent to a valid drop-off" (the Theme success metric). Empty state when nothing logged yet.
- Design call: the spec had `diversions` in Supabase as the screen's source; the plan makes local the source of truth so the demo works offline, and Supabase is a mirror for the writeup's aggregate numbers.

- [ ] **Step 1: Write the failing tests:**

```dart
test('log then summary reflects tier counts, kg, and co2e using tier factors', ...);
test('log succeeds locally even when the Supabase insert throws', ...);
test('summary on empty log returns zeros', ...);
testWidgets('impact screen shows per-tier counts and the success-metric line', ...);
testWidgets('impact screen empty state', ...);
testWidgets('tapping Mark done on TOSS logs a toss diversion', ...);
```

- [ ] **Step 2:** Run `flutter test test/data/diversion_repo_test.dart test/features/impact_screen_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement repo and screen; replace the Task 9 `onDone` callback with a real `log` call.
- [ ] **Step 4:** Run tests. Expected: PASS.
- [ ] **Step 5:** Commit: `feat: diversion log and impact screen`.

---

### Task 13: Manual picker, offline path, history strip

**Files:**
- Create: `lib/features/result/category_picker.dart`
- Modify: `lib/features/result/result_screen.dart`, `lib/features/scan/scan_screen.dart`
- Test: `test/features/category_picker_test.dart`, additions to `test/features/result_screen_test.dart` and `scan_screen_test.dart`

**Interfaces:**
- Consumes: `ScanFailure` (Task 5), `RuleBook.all` (Task 2), `ScanCache.recent` (Task 5).
- Produces:
  - `CategoryPicker({required List<DisposalRule> rules, required void Function(DisposalRule) onPick})` with a search field and a list grouped by `kind`.
  - Result screen with no usable scan shows a message keyed to `ScanFailure` ("You're offline", "That took too long", "Couldn't tell what this is") above the picker. Picking builds a `ScanResult` with `confidence: 1.0`, `condition: good`, `reusable: false`, `daysLeft: null` from the rule and continues into the normal result cards.
  - `ScanScreen` shows a strip of the last 10 successful scans; tapping one reopens its Result.

- [ ] **Step 1: Write the failing tests:**

```dart
testWidgets('picker filters rules by search text', ...);
testWidgets('offline failure shows offline message and picker', ...);       // Review Focus 3
testWidgets('unrecognized failure shows the could-not-tell message', ...);  // Review Focus 4
testWidgets('picking a rule shows its action cards', ...);
testWidgets('history strip lists recent scans and tapping reopens result', ...);
```

- [ ] **Step 2:** Run `flutter test test/features`. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run tests. Expected: PASS.
- [ ] **Step 5: Verify on device in airplane mode:** scan an item not scanned before. Expected: offline message plus picker; rescanning a previously scanned item returns instantly from cache.
- [ ] **Step 6:** Commit: `feat: manual picker, offline path, history`.

---

### Task 14: Eval harness and rule coverage

**Files:**
- Create: `tool/eval/eval.dart`, `tool/eval/photos/` (about 60 labeled photos), `tool/eval/labels.json`, `docs/eval-results.md`
- Modify: `assets/disposal_rules.json` (grow to 40+ categories), `supabase/functions/_shared/disposal_rules.json` (via `tool/sync_rules.sh`), `test/core/disposal_rules_test.dart` (raise minimum to 40)
- Test: `test/core/disposal_rules_test.dart`

**Interfaces:**
- Consumes: deployed `identify` function, `RuleBook`.
- Produces: `dart run tool/eval/eval.dart` prints and writes to `docs/eval-results.md`: top-1 category accuracy, accuracy at confidence ≥ 0.6, fallback rate (share sent to the picker), mean latency, and the confusion list of wrong answers.

- [ ] **Step 1:** Photograph about 60 real items you can actually find (dorm, kitchen, desk), covering every hazardous category and a spread of food and objects. Write `labels.json` as `{ "file.jpg": "category_id" }`.
- [ ] **Step 2:** Change the minimum-categories test to 40. Run it. Expected: FAIL.
- [ ] **Step 3:** Implement `eval.dart` (sends each photo through the real `identify` endpoint, compares to the label).
- [ ] **Step 4:** Run the eval. Add rules (sourced, with `source` URLs) for the top misses and any label with no rule until the minimum-40 test passes; run `tool/sync_rules.sh` and redeploy `identify`.
- [ ] **Step 5:** Re-run the eval and the test suite. Expected: tests PASS; record final numbers in `docs/eval-results.md` exactly as measured, including the weak spots.
- [ ] **Step 6:** Commit: `feat: eval harness and expanded rules`.

---

### Task 15: Polish, demo, submission

**Files:**
- Create: `README.md`, `docs/demo-script.md`, `docs/devpost-writeup.md`
- Modify: UI theme/branding, app icon, any rough edges found during a full device run

**Interfaces:**
- Consumes: everything. Produces the Devpost submission.

- [ ] **Step 1:** Run the full flow on a real device on a throwaway account/data: scan battery → TOSS → Mark done; scan banana → USE → GIVE pantry; scan a reusable object → GIVE → claim; Impact screen updates. Fix every rough edge (spacing, empty states, loading states, copy).
- [ ] **Step 2:** Write `docs/demo-script.md`: a 2:30 timeline (problem 0:00–0:20, battery TOSS 0:20–0:55, banana USE/GIVE 0:55–1:30, swap 1:30–1:55, Impact and eval numbers 1:55–2:20, what's next 2:20–2:30). Rehearse once on the venue-quality network you expect; also rehearse once in airplane mode to confirm the fallback story.
- [ ] **Step 3:** Record and upload the video (YouTube or Vimeo, 3:00 max). Capture the screen from a real device.
- [ ] **Step 4:** Write `README.md` (setup, `--dart-define` flags, Supabase setup, how to run tests and the eval) and `docs/devpost-writeup.md` containing: what it does, how it was built, what's next, and the Theme paragraph. The Theme paragraph names the targeted problem (hard-to-recycle items put in trash) and the metric from Task 12, quotes the eval numbers from Task 14, and states that swap listings are seeded demo data.
- [ ] **Step 5:** Make the repo public (confirm no secrets: `git log -p | grep -i -E "sk-|anthropic|service_role"` returns nothing). Push.
- [ ] **Step 6:** Submit on Devpost (General vs Theme: choose Theme) with repo link, video link, writeup. Target Dec 18; hard limit Dec 21 12:00am EST.
- [ ] **Step 7:** Commit: `docs: readme, demo script, writeup`.
