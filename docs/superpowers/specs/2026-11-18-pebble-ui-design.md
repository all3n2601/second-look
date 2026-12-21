# Second Look: Pebble UI redesign

Status: implemented in commit f0d6962 (Pebble UI, plus a full Settings screen that this spec did not cover: `lib/features/settings/`, `lib/data/settings_repo.dart`). The current design tokens, widget kit and settings are documented in `README.md`. Legacy `StampBadge` and the old token names it uses are still in the tree but unused.

Date: 2026-11-18. Supersedes the "Disposition Tag" visual language in `design/screens.html`. The product spec (`2026-11-16-second-look-design.md`) is unchanged: this is a new look and new words, not new features.

## Intent and why

The first build follows the approved "Disposition Tag" design (sage paper, stamps, hazard tape, condensed type). Looked at on a real device it reads as flat, empty and technical, and the builder-facing wording ("92% sure", "CO₂e avoided", "Mark done") assumes the user already knows recycling rules. The people who will use this are not technical, so the app has to feel friendly, obvious and modern in the first five seconds, and it has to be the thing a judge remembers in a two-minute demo.

The user looked at three directions (`design/directions.html`: Pebble, Clean, Lens) and picked **Pebble**: bright, soft, rounded, one colour per action, chunky rounded type.

## Goals

- A visual language that looks modern and friendly to a non-technical person and needs no explanation.
- Every screen answers one question in plain words, with one obvious next button.
- Hazardous items still feel serious (see anti-goals).
- Same six screens plus the list-item form, category picker and about sheet, all restyled consistently.
- Wording a non-technical person understands, with the numbers kept honest (estimates stay labelled).

## Non-goals

- No new features, no data-model, decision-engine, backend or API change.
- No dark mode. No onboarding flow (my call: the Scan screen's subtitle carries the explanation).
- No Android-specific polish beyond what Flutter gives by default; iOS stays the primary device.
- No illustration commissions, no network-loaded assets or fonts.

## Anti-goals (a failure even if it technically works)

- A playful look that makes a hazard (batteries, paint, bulbs) feel casual. Hazard results must say "don't put it in the bin" first, with no celebratory motion.
- Decoration that hides the answer or the primary button.
- Disposal wording that drifts from the curated rules. The short headline must come from the rule text, not be invented (see Copy).
- Making the existing tests meaningless by loosening assertions instead of updating them.

## Constraints

- Flutter only; fonts must be bundled (no `google_fonts` network fetch). Free, OFL-licensed fonts, with licence text kept beside the files and registered as today (`registerFontLicenses`).
- The existing providers, router (`buildRouter`) and test seams stay; tests are updated to the new copy, not removed.
- Deadline: internal target Dec 18, submission Dec 21. This work competes with the user's own steps in `docs/submission-checklist.md`, so it must be shippable screen by screen.

## Approaches considered

1. **Re-token and restyle in place (chosen).** Build a small new design layer (tokens, theme, a few shared widgets), then restyle each screen's existing widgets and fix its layout. Keeps the tested logic and providers; the work is mostly view code. Trade-off: screens still need real layout changes (empty space, text walls), so it is a rewrite of view code, not a colour swap.
2. **Theme-only swap.** Change colours, fonts, radii in `tokens.dart` / `app_theme.dart` and leave layouts alone. Cheapest, but it leaves the empty halves of Impact/Use/Give and the Toss text wall, which are the main things that look bad. Rejected.
3. **Rebuild the screens from scratch.** Cleanest result, but throws away tested behaviour (camera release, Scan reset flow, Mark done logging) for no gain. Rejected.

The visual direction was chosen from three options by the user: Pebble over Clean (Apple-like, safest, least personality) and Lens (dark, camera-first, biggest rebuild).

## The design (what Pebble means here)

Reference mockup: the "A · Pebble" tab of `design/directions.html`.

**Colour.**
- Background `#EEF3FF` (cool pale blue); surface `#FFFFFF`; ink `#12203F`; muted ink `#5B6B8C`; faint `#8A97B3`.
- Use `#16A36B` (tint `#DDF6EA`, ink `#0C7A50`); Give `#3B6BFF` (tint `#E3EAFF`, ink `#2A4FD0`); Toss `#F59E0B` (tint `#FFF0CC`, ink `#9A5B00`); error `#D13B2E`.
- The hazardous/toss result uses the amber fill with dark ink text (never white on amber).

**Type.** One family, **Nunito** (variable, OFL), weights 600 to 900. Headlines 800 to 900, 27 to 30 pt; body 700 at 15 pt; no all-caps labels. Replaces BigShoulders and PublicSans (their font files and licence entries are removed).

**Shape and depth.** Large radii: 34 for sheets and the viewfinder, 30 for hero cards, 22 to 26 for list cards, full pills for buttons and the floating tab bar. Soft coloured shadows (the shadow takes the hue of the thing it lifts). No hairline borders, no hazard tape, no stamps.

**Icons and pictures.** Each rule category gets one emoji shown in a rounded "medallion" tile (tilted about 6 degrees). When a scan has a photo, the Result medallion shows the user's own photo instead. Emoji is my call: it is free, friendly and renders well on iOS; the list lives with the rules data (`assets/disposal_rules.json` gains an `emoji` field, mirrored to `supabase/functions/_shared/` by `tool/sync_rules.sh`).

**Navigation.** Two floating pill tabs: Scan and My impact. Full-screen routes (Result, Toss, Give, Use) keep a round white back button.

### Screens

1. **Scan.** Headline "What are you about to throw out?", subtitle "Point at it. We'll tell you the best thing to do." Camera preview inside a large rounded card with white corner brackets, a round shutter overlapping the card's bottom edge, and a text link "Not sure? Pick from a list". Camera-off state is a friendly card with a single "Open Settings" button and the same list link.
2. **Result.** Back button, tilted medallion, item name, a soft chip ("We're pretty sure" / "Best guess"), then the answer card in the winning tier's colour with a one-sentence headline and one button. Non-winning tiers appear as quiet cards ("Give it: Not for batteries") with the reason. For food the answer card is Use (green) with the days-left bar; for a reusable object Give (blue); hazardous is always Toss (amber).
3. **Toss ("Where to take it").** Map on top (OSM tiles via `flutter_map`, rounded pins with the item's emoji), a white bottom sheet with the nearest drop-off, walking time and distance, one "Directions" button, a "Good to know" tip, an "Also nearby" row and "I dropped it off". The long guidance text is shown as its first sentence in the tip, with the rest behind "More details".
4. **Give.** Nearby listings as large cards (emoji tile, title, distance, "demo" tag for seeded rows) each with a blue "Claim" pill, and a pinned "List yours" button. Empty state is an invitation to list the first one.
5. **Use.** Green answer card (item, days left, bar), then the recipe cards (title and steps) or the plain tip when none; pinned "I used it".
6. **My impact.** Headline "You kept N things out of the trash", a conic ring in the three tier colours with N in the middle, three tier tiles (used / given / tossed right), and a white card with the kg figure and the CO₂ estimate. Empty state invites the first scan.

### Copy (the plain-language rule)

Name things by what the person does, in sentence case: "Use it / Give it / Toss it right" for the three actions; "Scan" and "My impact" for tabs. Confidence shows as words ("We're pretty sure" at 0.85 and above, "Best guess" below; low confidence still opens the picker as today), never as a percentage. Completion buttons say what happened: "I dropped it off", "I used it", "I gave it away", and the confirmation repeats the same words. Errors say what failed and what to do, without apologising. CO₂ is "CO₂ saved (rough estimate)"; a plain comparison ("about an 80 km drive") is shown only if it uses a cited factor (my call: EPA average passenger car, about 0.25 kg CO₂ per km; verify before use, otherwise drop the comparison). The existing accessibility and tests that match on visible strings are updated alongside.

### Motion (sparing)

Shutter press feedback; the answer card eases in once on Result; the Impact ring and number animate once on open; a quick check mark when an action is confirmed (not on hazardous items, which just confirm). All motion respects the reduce-motion setting.

## Calls made after review (all mine, open to correction)

1. **Not every Toss has a drop-off.** The rules data already splits this: 28 rules have a drop-off search (`osmFilter`), 15 do not (blue-bin recycling or trash, e.g. glass, cans, pizza box, alkaline batteries), and 8 of those have `divertsFromTrash: false`. The Toss screen therefore has three layouts, chosen from the rule, exactly as the current code does:
   - *Drop-off* (non-empty `osmFilter`): map, nearest places, "Directions", button "I dropped it off".
   - *At home* (empty `osmFilter`, `divertsFromTrash` true): no map; a card saying how to sort it at home, button "I sorted it".
   - *Trash is fine* (`divertsFromTrash` false): no map, calm card "This one can go in the trash", no completion celebration, and it is not counted as diverted (unchanged).
   The words "Don't put it in the bin" appear only for rules of kind `hazardous`.
2. **Headlines come from a new `headline` field on each rule.** `guidance` is a long, source-attributed paragraph and `hazard` is a fragment, so neither works as a one-sentence answer. Add `headline` (at most 60 characters, plain words) and `emoji` to all 43 rules in `assets/disposal_rules.json`, mirrored to `supabase/functions/_shared/` by `tool/sync_rules.sh`. Each headline is written only from that rule's own `guidance`, adds no new facts, and a test checks every rule has both fields. I will list the 43 headlines in the build ledger for the user to skim; they are the one piece of new wording that matters for correctness.
3. **The hazardous success metric stays.** Impact keeps "9 of 11 hazardous items went to a drop-off" as a white card with a thin progress bar under the kg/CO₂ card, because the writeup and demo script call it the primary metric. `impactMetricLine` and its tests stay.
4. **Submission docs are in scope for wording only.** I update stale phrases in `docs/demo-script.md` and `docs/devpost-writeup.md` ("stamp", "Mark done", Impact contents). Screenshots, the video and `submission-checklist.md` ordering stay the user's.
5. **No walking time.** The data has only straight-line distance and the spec rules out routing, so the sheet shows distance only ("0.7 mi"), not minutes. The mockup's "14 min walk" is dropped.
6. **App icon and launch screen are in scope** (small): regenerate the icon on the Pebble palette so the home screen matches the app.

## Parts decided by the user

- Direction: Pebble (user, 2026-11-18). Everything above about palette, type, shapes, emoji and copy is my proposal inside that direction, open to correction when they read this.

## Left to the builder

- Exact Nunito file and weights bundled; exact shadow values and spring curves.
- The emoji chosen for each of the 43 categories.
- Widget structure for the shared design layer (suggested: `Pebble*` widgets in `lib/widgets/`, replacing `StampBadge`, `DaysBar` restyled).
- Which tests are rewritten versus re-pointed at new keys, provided behaviour coverage does not drop.

## Success

- On a real iPhone, a person who has never seen the app can scan an item and say what to do with it, without help.
- All six screens visually match the Pebble mockup's palette, type and shape language; no screen has an empty half.
- `flutter analyze` and `flutter test` are green, and the Deno tests still pass after the rules file gains `emoji`.
