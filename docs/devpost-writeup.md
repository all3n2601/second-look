# Second Look: Devpost submission text

Track: **Theme: Rethinking Waste**. Paste the sections below into the Devpost form.

## Fill in before submitting

Every number that does not exist yet is marked in the text with a placeholder: square brackets around the word PENDING, a colon, and a description of what to fill in and where it comes from. Find them all with
`grep -nE "\[PENDING[:]" docs/devpost-writeup.md`. Replace each marker, then delete this
section from what you paste.

- [ ] **P1** (Theme paragraph, "How we built it"): number of labeled photos. Source: `docs/eval-results.md`, row "Photos".
- [ ] **P2** (Theme paragraph, "How we built it"): top-1 category accuracy. Source: `docs/eval-results.md`, row "Top-1 category accuracy".
- [ ] **P3** (Theme paragraph): accuracy at confidence >= 0.6, the cases the app acts on. Source: `docs/eval-results.md`, row "Accuracy at confidence >= 0.6".
- [ ] **P4** (Theme paragraph, "How we built it"): fallback rate (share sent to the manual picker). Source: `docs/eval-results.md`, row "Fallback rate".
- [ ] **P5** ("How we built it"): mean and p95 identify latency. Source: `docs/eval-results.md`, rows "Mean latency" and "p95 latency".
- [ ] **P6** ("How we built it"): how the 12 hazardous categories did. Source: `docs/eval-results.md`, "Per category" table, rows for the 12 hazardous ids listed in `tool/eval/README.md`.
- [ ] **P7** ("What's next"): the two or three biggest misses and what you changed in response. Source: `docs/eval-results.md`, "Wrong answers" table. Delete the sentence if nothing was changed.
- [ ] **P8** (links): public GitHub repo URL. Source: the repo after you make it public.
- [ ] **P9** (links): demo video URL (YouTube or Vimeo). Source: the upload.
- [ ] **P10** (Theme paragraph, optional): results of any real hand-off test, only if you ran one (for example "I took N photographed items through to a drop-off"). Source: your own notes. If you did not run one, delete the marker and its sentence. Do not estimate.

Not in the text on purpose: user counts, testimonials and adoption claims. None exist.

---

## Tagline

Point your camera at what you are about to throw out. Second Look tells you whether to use it, give it, or toss it right.

## Links

- Code: [PENDING: public GitHub repo URL (P8)]
- Demo video: [PENDING: YouTube or Vimeo URL (P9)]

## What it does

Second Look is a phone app with one loop: **scan, get one answer, act, see the effect.**

You photograph an item. The app identifies its category and picks an action using the
waste hierarchy.

- **Toss it right.** For hazardous and hard-to-dispose items (lithium and lead-acid batteries, CFL bulbs, paint, vapes, sharps, propane, medication, aerosols, mercury thermometers, fire extinguishers, household chemicals) the only offered answer is Toss. The app shows the rule for that category, taken from official sources, and the nearest valid drop-offs on a map with a directions hand-off. Use and Give are deliberately not offered for hazardous items.
- **Use it.** For food with at least 1 day left, Use comes first: an estimate of the days left and a few short recipes. For reusable objects there is a reuse tip where the category has one.
- **Give it.** Food can go to the nearest pantry. A reusable object in good or fair condition can be listed for a neighbor, with the title and category filled in from the scan.

When the model is not sure, the app does not guess: below 0.6 confidence it opens a manual category picker ("Not sure? Pick from a list" is also always available on the Scan screen). Every completion tap ("I dropped it off", "I used it", "I gave it away", or listing your own item) is logged on the phone, and the My impact screen shows "You kept N things out of the trash" with a ring split by tier, items diverted per tier (Used, Given, Tossed right), kilograms kept out of the trash, a CO2 estimate (labelled a rough estimate) and, for hazardous items, "X of Y hazardous items scanned went to a drop-off". Here Y counts distinct scanned images, so manual picks are not scans and retakes can inflate it; the app falls back to a plain count when sent exceeds scanned. It is also self-reported.

The app has a Settings screen (units, search radius, text size, reduce motion, haptics, and privacy switches such as turning the AI scan or location off) and a soft, rounded "Pebble" look built around one color per action: green for Use, blue for Give, amber for Toss.

It combines three ideas that usually live in separate apps (a hard-to-recycle item router, a food-waste app, and a campus move-out swap) into one decision, so waste is the product, not a feature.

## Theme paragraph: Rethinking Waste

**The specific problem.** Hard-to-dispose household items (batteries, e-waste, paint, light bulbs, vapes, sharps) end up in the trash because people do not know the rule or where to take them, and the cost of a wrong guess is high: MassDEP notes that lithium-ion and nickel-cadmium batteries "can cause fires" when compressed in the trash (https://www.mass.gov/info-details/safely-manage-household-hazardous-products, the same page cited by the lithium battery rule in our table). Rules differ by item and by city, and the answer is rarely on the item. Second Look removes that decision: scan the item, get the disposal rule for its category from a curated, sourced table, and get the nearest valid drop-off. **How we measure whether it worked.** Primary metric: of the hazardous items scanned, the share confirmed sent to a valid drop-off (the app counts each "I dropped it off" on a Toss and shows "X of Y hazardous items scanned went to a drop-off"). This is self-reported, not verified delivery, and Y is a soft denominator: it counts distinct scanned images, so manual picks are not scans and retakes can inflate it, and the app falls back to a plain count when sent exceeds scanned. No real-world study has been run [PENDING: add one sentence only if a real hand-off test was done, otherwise delete this marker (P10)]. Secondary metrics: kilograms kept out of the trash and CO2e avoided, both estimates built from per-category factors in the rules table; and scan accuracy from a labeled evaluation set, which is the quality gate on whether the loop is trustworthy: on [PENDING: photo count (P1)] photographed household items, the correct category was returned [PENDING: top-1 accuracy (P2)] of the time, [PENDING: accuracy at confidence >= 0.6 (P3)] at the confidence level where the app acts, and [PENDING: fallback rate (P4)] of scans fell back to the manual picker. Swap listings in the demo are seeded sample data, and CO2e values are rough estimates.

## How we built it

**App.** Flutter (Dart), Riverpod for state, go_router for navigation, the `camera` package for the scan, `flutter_map` with OpenStreetMap tiles for maps, sqflite for the on-device history and impact log, shared_preferences for settings. The UI is a small in-repo design system ("Pebble": color tokens, the bundled Nunito font under the SIL OFL, and a kit of more than twenty widgets in `lib/widgets`), with emoji medallions per category and motion that respects the reduce-motion setting. iOS is the primary test target; Android is configured but was not the focus, and there is no dark mode.

**Backend.** Supabase: two Edge Functions (Deno/TypeScript), Postgres with PostGIS for nearby listings (with Row Level Security and a `claim_listing` function as the only way to claim), and Storage for listing photos. The vision model is called only from the `identify` Edge Function, through an OpenAI-compatible router (a hosted 9router; the default model is a Claude Haiku model, set by the `ROUTER_MODEL` secret), so the router URL and key live as server-side secrets and never ship in the app. A second function, `recipes`, produces short recipes for food.

**The key design decision: curated rules, not LLM rules.** The anti-goal of this project is an assistant that confidently invents disposal advice ("batteries can go in the trash"). So the model is only allowed to do one thing: pick a category id from a fixed list of 43 categories. All disposal guidance comes from `assets/disposal_rules.json`, written from official pages (City of Boston and Cambridge, MassDEP, EPA, Recycle Smart MA) with the source URL recorded on every rule, plus an OSM tag filter for what counts as a valid drop-off and per-item kg and CO2e factors. The Edge Function validates the model's reply against that table: an unknown category id is rejected, and a category whose kind (food, object, hazardous) disagrees with the table is rejected. A failure or low confidence becomes "unknown", which sends the user to a picker instead of an answer. Another city is another JSON file.

**The decision engine** is pure Dart with no I/O and is unit-tested: hazardous means Toss only; food with at least 1 day left means Use, then Give, then Toss (0 or unknown days left offers Use and Toss only; past its date is Toss only); a reusable object in good or fair condition means Give; otherwise Toss. Robustness choices: images are downscaled to 1024 px before upload; results are cached locally by image hash (this helps when the same image is scanned again; a new photo of the same item is a different image, so it rarely hits); Overpass (OpenStreetMap) is tried first for drop-offs with a bundled, sourced Boston seed as fallback (25 drop-offs and 10 pantries); and the impact log is local-first, so Impact works with no network.

**Security and abuse.** The model is told to ignore instructions inside images; the recipe function treats the item name (which came from a model reading a photo) as untrusted data; request sizes are capped (413 over the cap); and the app has no way to write rules or run model output.

**Privacy.** Guest by default; an email account is optional (Supabase Auth, nothing else is collected). The app creates a random device id on first launch and stores it locally. All EXIF metadata, including GPS, is stripped on the phone from scan photos and listing photos before they leave it, and photos are shrunk to 1024 px. The `identify` function does not store the scan image. Settings let the user turn "Identify items with AI" off (the app then never takes or sends a photo and goes straight to the list), turn "Use my location" off (a default Boston centre is used instead of GPS), stop saving scan history, clear it, and reset their impact; a card in Settings lists exactly what leaves the phone. One honest caveat: a listing you create stores the location you listed from (or the campus fallback if location is off) and the photo in a public bucket, because that is how a neighbor finds it. The listing location is rounded to about 100 m (3 decimals) before it is saved, the device id is not readable by clients and is not in the photo path, and listing locations are visible to anyone holding the app's public key. Drop-off lookup sends your approximate location (rounded to about 100 m) to the public Overpass API (OpenStreetMap), which is a third-party service outside our control.

**Evidence.** 572 Flutter tests and 46 Deno tests pass on this commit. They cover the decision engine, rules table, scan API (cache, thresholds, failure mapping), drop-off repository (Overpass parsing, seed fallback, expiry), the settings repository and how each setting changes behavior, the screens including Settings, the Pebble widgets and tokens, EXIF stripping and the Edge Function handlers and validators (the latter with a fake model and no network). An evaluation harness (`tool/eval/`) sends labeled photos through the real function exactly as the app does and reports accuracy, fallback rate and latency. On [PENDING: photo count (P1)] labeled photos it measured [PENDING: top-1 accuracy (P2)] top-1 category accuracy, a [PENDING: fallback rate (P4)] fallback rate and [PENDING: mean and p95 latency (P5)] identify latency. On the 12 hazardous categories: [PENDING: result from the per-category table for the 12 hazardous ids (P6)].

**Challenges.** Keeping the model from becoming the source of truth (hence the validation layer and kind-consistency check); making Toss work on poor venue wifi (seed fallback, local-first log); getting honest numbers instead of impressive ones (the eval protocol calls for near-duplicates such as alkaline versus lithium batteries and LED versus CFL bulbs, and the results file is committed as measured, weak spots included).

**Limitations, stated plainly.** Accounts are optional and not yet tied to claims, so `claim_listing` still trusts the device id the app sends, and the photo bucket accepts anonymous uploads (size and type limited, not moderated). There is no pickup or contact flow: "Claim" marks a listing claimed, and the lister is not notified. The Give form has only a title, a fixed category, a pickup location and an optional photo (no description or condition fields). Swap listings in the demo are seeded sample data (25 listings near Northeastern, tagged demo), and there is no real user base. The completion buttons are self-reported. kg and CO2e are rough estimates. Rules and the seed are Boston-area. The app is iOS first, portrait only, English only, with no dark mode. Items whose own guidance sends them to household trash (alkaline batteries, dried latex paint, LED bulbs, foam packaging and a few more) are not counted as diverted: Toss on them shows "Got it", logs nothing and adds no kilograms or CO2e. Some categories use a proxy drop-off filter (for example any pharmacy), and those show a caveat.

## What's next

- A pickup and contact flow so a claim actually reaches the lister, and clean-up of old listings.
- Verified confirmations for Toss (for example a drop-off partner or a QR scan) so the primary metric stops depending on self-report.
- More cities: copy the rules file, replace the sources and the seed. The decision engine does not change.
- A hybrid on-device pre-filter to cut latency and work offline for common items.
- Use the eval misses to add sourced rules and tighten the prompt: [PENDING: the two or three biggest misses from the "Wrong answers" table and what changed, or delete this bullet (P7)].
- A real pilot, for example a campus move-out week, to measure the primary metric with real people instead of a demo.

## Built with

Flutter, Dart, Riverpod, go_router, Supabase (Edge Functions, Postgres, PostGIS, Storage), Deno, OpenStreetMap and the Overpass API, flutter_map, sqflite, shared_preferences, Nunito, a Claude Haiku vision model through a server-side router proxy.

## Data and licenses

OpenStreetMap data © OpenStreetMap contributors (ODbL). Font: Nunito (SIL Open Font License 1.1). Disposal guidance is paraphrased from the City of Boston, City of Cambridge, MassDEP, EPA and Recycle Smart MA pages cited on each rule.
