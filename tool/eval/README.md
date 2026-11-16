# Eval harness

Measures how well the real `identify` function recognises household items:
top-1 category accuracy, accuracy at the app's act threshold (confidence 0.6),
the share of photos that would fall back to the manual picker, mean and p95
latency, and every wrong answer. It sends each photo exactly as the app does
(same downscale to 1024 px at JPEG quality 80 with all EXIF stripped, same
headers, same body) and uses the app's 8 second timeout. The app captures at the
camera package's `high` resolution preset and then downscales to 1024 px, so
photograph eval items with the phone's normal camera app at its normal
resolution (do not pre-shrink them); the harness does the same downscale.

No measured numbers exist yet. `docs/eval-results.md` is deliberately not in the
repo: it must only ever hold numbers from a real run.

## Before you run it

1. Deploy the backend by following `supabase/README.md` (create the project,
   `supabase db push`, `tool/sync_rules.sh`, `supabase secrets set
   ANTHROPIC_API_KEY=...`, `supabase functions deploy identify`). Re-run
   `tool/sync_rules.sh` and redeploy `identify` whenever
   `assets/disposal_rules.json` changes, or the function will not know the new
   category ids.
2. `flutter pub get` once (the harness is pure Dart but uses the app's package
   for image prep).
3. Photograph about 60 real items (dorm, kitchen, desk). One item per photo,
   centred, normal room lighting, taken the way a student would scan it. Put the
   JPEGs in `tool/eval/photos/`.

### Minimum coverage

- Every hazardous category, at least one photo each (12): `battery_lithium`,
  `battery_lead_acid`, `bulb_cfl`, `paint_oil`, `vape_ecig`, `sharps`,
  `propane_cylinder`, `medication`, `aerosol_can`, `chemical_household`,
  `fire_extinguisher`, `thermometer_mercury`. Photograph these safely: use an
  empty or new item, never handle a used needle (an unopened syringe pack or an
  empty sharps container is fine), and do not open a mercury thermometer.
- A spread of food: at least one each of `produce_fresh`, `bread_baked`,
  `leftovers_cooked`, `dairy_products`, `meat_fish`, `food_scraps`,
  `food_packaged`.
- A spread of everyday objects: for example `glass_container`, `metal_can`,
  `plastic_container`, `paper_cardboard`, `pizza_box`, `plastic_film`,
  `foam_packaging`, `ceramic_dishware`, `books`, `textile`, `ewaste_small`,
  `ewaste_charger_cable`, `ewaste_large`, `ink_toner`, `battery_alkaline`,
  `bulb_led`, `small_appliance`, `furniture`, `bicycle`, `hangers`.
- Add a few near-duplicates the model may confuse (alkaline vs lithium battery,
  LED vs CFL bulb, pizza box vs cardboard).

The label for each photo is the category id from `assets/disposal_rules.json`
that the app should pick.

## Labels

`tool/eval/labels.json` maps a file name in the photos folder to a category id:

```json
{ "aa_batteries.jpg": "battery_alkaline", "banana_peel.jpg": "produce_fresh" }
```

See `labels.example.json`. The harness refuses to run if a category id is not in
the rules JSON or a labeled photo is missing.

## Run

The anon key comes from the environment only; it is never written to disk or
printed.

```sh
SUPABASE_ANON_KEY=<project anon key> dart run tool/eval/eval.dart \
  --endpoint https://<PROJECT_REF>.supabase.co/functions/v1/identify \
  --photos tool/eval/photos \
  --labels tool/eval/labels.json \
  --out docs/eval-results.md
```

Each photo costs one model call. Other options: `--rules <file>` (default
`assets/disposal_rules.json`) and `--timeout <seconds>` (a whole number above 0,
default 8 like the app; anything else is rejected). Photos run one at a time.
A labeled photo that cannot be read or decoded is recorded as a failed result
(wrong and a fallback) and the run continues; since no request was sent it is
left out of the latency figures. Photo files in the folder with no label are
listed in a note and skipped.

The report is printed and, with `--out`, written as markdown. Commit
`docs/eval-results.md` as measured, weak spots included. Fix the top misses by
adding sourced rules or tightening the prompt, redeploy, and re-run.

## Tests

`flutter test test/tool` covers the metrics (`EvalReport`), the markdown writer,
label validation and the request path with a fake HTTP client.
