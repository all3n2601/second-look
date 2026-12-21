# Second Look — Design

Status: implemented. The visual language described here was replaced by the Pebble redesign (see `2026-11-18-pebble-ui-design.md`); where this spec and the code differ, the code and `README.md` are authoritative.

Working name. Flutter app for Arbiter Hacks V1, **Theme Track: Rethinking Waste**.
Deadline: Dec 21, 2026, 12:00am EST (35 days from 2026-11-16). Solo build.

## Intent

Point the camera at anything you're about to throw out. The app decides the best action using the waste hierarchy: **Use it → Give it → Toss it right.** One scan, one answer. Combines three ideas: hard-to-recycle item router (TOSS), food-waste app (USE/GIVE for food), campus move-out swap (GIVE for objects).

## Why this shape

Theme rubric: Waste impact 35%, Technical 25%, Feasibility 20%, Demo clarity 20%. "Theme must be central, not bolted on." A single decision loop keeps waste central and demos in 2 minutes. Three separate features would read as three half-built apps.

## Goals

- Real camera scan → real decision in the demo, on a real device.
- TOSS step is the deepest: item → disposal category → rules → nearest valid drop-off.
- USE and GIVE are thin but real: food expiry estimate + recipe + nearest pantry; object listing + claim between users.
- Measurable outcome: items diverted per tier (USE/GIVE/TOSS), with kg and CO2e estimates. This is the metric for the required Theme paragraph.
- Submission-ready: public repo, 2–3 min demo video, writeup, Theme paragraph.

## Non-goals

- No real user base; swap listings are seeded for the demo and the writeup says so.
- No accounts/auth beyond anonymous device identity.
- No national coverage. Demo city: Boston (Northeastern).
- No custom-trained model.
- No web or desktop build. Target iOS (primary test device) and Android if time allows.

## Anti-goals (failure even if it technically works)

- LLM invents disposal rules (hallucinated "put batteries in the trash"). Rules must come from a curated table, not the model.
- Three features all shallow and buggy. A polished TOSS flow beats a broken three-way flow.
- Scan feels slow or flaky on demo day.

## Constraints

- Solo, ~5 weeks, Flutter (user's call).
- API keys must not ship in the app binary.
- Free tiers only.
- Demo must work on weak venue/video wifi: cache last results, seeded fallbacks.

## Approaches considered

**Item identification**
1. On-device model (TFLite / ML Kit). Offline, fast. But the taxonomy of weird items (vapes, paint, CFL bulbs) isn't covered by stock models, and training one is out of budget.
2. **Vision LLM via a thin proxy (chosen).** Handles the long tail; returns structured JSON mapped into our category taxonomy. Trades latency and network dependence for coverage. Mitigation: downscale image before upload, cache by image hash, offline fallback to manual category picker.
3. Hybrid (ML Kit labels + LLM fallback). Better latency, more moving parts. Deferred as stretch.

**Backend**
1. Firebase. Fine, but geo queries are awkward.
2. **Supabase (chosen).** Postgres + PostGIS for "nearby listings", Storage for images, Edge Function as the LLM proxy so the key stays server-side. `supabase_flutter` is first-class.
3. No backend, local only. Can't do swap or key safety.

**Drop-off / pantry data**
1. Earth911 API. Better data, but keyed/paid.
2. **OpenStreetMap Overpass + hand-curated Boston seed (chosen).** Free, no key. OSM tags `amenity=recycling` with `recycling:*` subtags, plus food banks via `social_facility=food_bank`. Seed JSON guarantees the demo works if Overpass is slow.

## Decisions

These are my calls, made because "build it in Flutter" handed me the how. Veto any of them.

- **State management:** Riverpod.
- **Routing:** go_router.
- **Local storage:** drift or sqflite for scan history and cached results (builder's choice; pick the simpler).
- **Camera:** `camera` package + `image` for downscale/compress.
- **Location/maps:** `geolocator`; map view with `flutter_map` + OSM tiles (no key).
- **Vision LLM:** called only from the Supabase Edge Function. Model choice (Claude vs Gemini) is the builder's call, based on cost and structured-output reliability. Output schema is fixed (see below).
- **Disposal knowledge:** curated `disposal_rules.json`, ~40 categories (batteries by chemistry, paint, e-waste, CFL/LED bulbs, vapes, sharps, textiles, propane, small appliances, etc.), each with: hazard, Boston-specific guidance, OSM tag filter for valid drop-offs, kg and CO2e factors. The LLM picks a category ID; it never writes rules.
- **Decision engine:** pure Dart, no I/O, unit-testable. Input: scan result + context. Output: ordered list of USE / GIVE / TOSS actions. Rules: food with days_left ≥ 1 → USE first; usable object with open listings nearby → GIVE; hazardous → TOSS only, USE and GIVE suppressed.

### LLM output contract

```json
{
  "item_name": "AA batteries",
  "kind": "food | object | hazardous | unknown",
  "category_id": "battery_alkaline",
  "confidence": 0.0,
  "condition": "good | fair | poor | n/a",
  "days_left": null,
  "reusable": false
}
```

Low confidence or `unknown` → manual category picker. Never guess silently.

### Data (Supabase)

- `listings(id, device_id, title, photo_url, category_id, lat, lng, status, created_at)` with PostGIS index.
- `claims(id, listing_id, device_id, created_at)`.
- `diversions(id, device_id, tier, category_id, kg, co2e_kg, created_at)` — feeds the impact screen.
- Seed script inserts ~25 listings around Northeastern.

## Screens

1. **Scan** — camera, shutter, history strip.
2. **Result** — item, confidence, three ranked action cards (USE / GIVE / TOSS), each one tap to act.
3. **TOSS detail** — rules text + map of nearest valid drop-offs + directions handoff.
4. **GIVE** — nearby listings for this category, or "list it" (photo, title, auto-filled category).
5. **USE** — food: days left, 2–3 recipes; objects: repair/reuse tip.
6. **Impact** — items diverted by tier, kg, CO2e, and a stamp sheet of what was done. This is the demo's closing shot.

## Success measure (for the Theme paragraph)

Primary: share of scanned hard-to-dispose items routed to a valid drop-off instead of trash, measured via in-app "Mark done" confirmations. Secondary: kg and CO2e diverted. Targeted problem: hard-to-recycle items (batteries, e-waste, paint, bulbs) that people put in trash because they don't know the rule.

Pre-submission evidence: run a labeled test set of ~60 photos of real items; report category accuracy and the confidence-gated fallback rate.

## Feasibility story

Public data (OSM), free-tier backend, rules table is data not code so another city is a JSON file, LLM call is the only paid-ish dependency and is cached.

## Left to the builder

- Exact package versions, folder layout, theming/branding.
- Drift vs sqflite.
- Which LLM and prompt wording, provided the output contract and the "rules never come from the model" constraint hold.
- Final app name.

## Scope-cut order if time runs short

1. Drop Android.
2. Drop USE for objects (keep food).
3. Drop listing creation; keep browse + claim over seeded data.
4. Never cut: Scan, Result, TOSS detail, Impact.

## Submission checklist

Public repo, README with setup, 2–3 min demo video (YouTube/Vimeo), writeup (what / how / next), Theme paragraph, submitted before Dec 21 12:00am EST.
