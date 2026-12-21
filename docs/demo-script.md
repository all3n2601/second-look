# Demo video script (2:30)

Target length 2:30, hard limit 3:00 (Devpost asks for 2 to 3 minutes). Screen
capture from a real phone (the iOS simulator has no camera, so it cannot show the scan beats).
For the recorded video see `docs/demo/README.md`. Narration is roughly 300 words, so read it at a calm pace.

The numbers in the 1:55 segment do not exist yet. Say them only after
`docs/eval-results.md` has been produced by a real run (see
`docs/submission-checklist.md`). Until then the lines carry bracketed placeholders (the word PENDING and a colon, in square brackets).

## Items to have on hand

| For | Item | Why |
| --- | --- | --- |
| Toss | A rechargeable lithium-ion battery (camera battery, power bank cell, e-bike pack) | Category `battery_lithium`, hazardous: Toss only, with drop-offs |
| Use / Give (food) | A ripe banana with some brown spots (or bread, or leftovers in a container) | Food kind: Use first, then Give, then Toss |
| Give (object) | A hoodie or jacket in good condition (a working kettle also works) | Reusable object in good shape: the "Give it" option appears (category `textile` has demo listings; so do `small_appliance` and `ewaste_charger_cable`) |
| Backup | A second item of each kind, and a plain unlabeled object (mug) | Retakes, and to show "we do not guess" if there is time. Also the manual path: "Not sure? Pick from a list" |

Shoot items against a plain surface in normal room light, one item, centered.

## Timeline

Screen names and button labels below are the ones in the current build (Pebble UI).

### 0:00-0:20 The problem (title card or the Scan screen idle)

> "People throw out batteries, bulbs, paint and old electronics because nobody knows
> the rule. A lithium battery crushed in the trash can start a fire.
> Second Look puts the right answer one scan away: use it, give it, or toss it right."

On screen: the Scan tab with the camera live ("What are you about to throw out?",
"Point at it. We'll tell you the best thing to do."). No taps yet.

### 0:20-0:55 Lithium battery, Toss with drop-offs

> "I point the camera at a rechargeable battery and tap the shutter. The model only says
> what it is. It never writes the rule. For a hazardous item the answer is one thing:
> Toss. No Use, no Give. The guidance comes from a curated table sourced from
> MassDEP and the City of Boston: tape the terminals, keep it out of trash and
> recycling. Below that, the nearest valid drop-offs on a map, from OpenStreetMap,
> with a built-in Boston list as backup. One tap hands off to Maps for directions.
> After I drop it off I tap I dropped it off, which takes me back to the camera."

Taps: shutter (the screen shows "Taking a look..."). Result: the item name, the chip
"We're pretty sure", and an amber card that reads "Toss it right", "Don't put it in the
bin" and the one-line headline, with the button "See drop-offs". There is no Use or Give
card. Tap "See drop-offs". On Toss, show the map, the hazard card, the "Nearest drop-off"
card, scroll to "Also nearby" and "Good to know", hover a finger over "Directions"
without launching Maps, then tap "I dropped it off" (a toast confirms, and the app
returns to the Scan tab; it does not go back to Result, so the same item cannot be
logged twice).

### 0:55-1:30 Food, Use and Give

> "Different item, different answer. A ripe banana. Food with a day or more left gets Use first,
> with an estimate of the days left, then Give, then Toss. Use shows quick recipes for what
> I have. Give finds the nearest food pantry. Waste hierarchy: eat it, then share
> it, and only then throw it out. I'll mark it used."

Taps: shutter. Result shows a green card ("Use it", the days left such as "2 days left"
and a bar) with the button "See how", and "Give it" and "Toss it right" as quieter cards
below. Tap the "Give it" card to show "Nearest food pantry" with "Directions" (the pinned
button there is "I gave it away"; do not tap it for the banana), go Back, tap "See how"
to open Use ("Ways to use it up" with recipe cards), then tap "I used it" (a toast reads
"Logged: I used it" and the app returns to the Scan tab). Tap "I used it" only once for
the banana, so it is not counted twice.

### 1:30-1:55 A reusable object, list it

> "Now a hoodie in good shape. Because it is reusable, Give is on the table. These
> nearby listings are demo data I seeded around campus; there is no real user base
> yet. I'll list an item: the title is filled in, the category is fixed so
> listings match, the photo is optional. Listing it counts as one item given."

Taps: shutter. Result: for clothing the green "Use it" card shows the reuse tip first,
with "Give it" and "Toss it right" below, so tap the "Give it" card (not the green button).
On Give, show the nearby listings (they carry a "demo" tag), tap "List yours", then
"List item" (the app saves, shows "Listed" and returns to the Scan tab). Say "list an
item", not "claim". Claiming a listing is not counted in My impact and the lister is
not notified; do not demonstrate it. (An object whose category has no `reuseTip` in
`assets/disposal_rules.json` opens with the blue "Give it" card instead; 14 of the 24
object categories have a tip.)

### 1:55-2:20 Impact and the eval numbers

> "My impact. Three items, one in each tier, with kilograms kept out of the trash and a
> CO2 figure that is labelled a rough estimate, because it is. The number I care about
> is the share of scanned hazardous items that actually went to a drop-off: one of
> one here, counted over distinct scans and self-reported with the I dropped it off button. On a labeled set of
> [PENDING: photo count from docs/eval-results.md] real photos, the scan picked the
> right category [PENDING: top-1 accuracy], and [PENDING: fallback rate] of
> scans fell back to the manual picker instead of guessing."

On screen: the My impact tab (the headline "You kept 3 things out of the trash", the
three-colour ring with 3 in the middle, the Used, Given and Tossed right tiles, the
"kept out of the trash" and "CO2 saved (rough estimate)" card, and the hazardous line
"1 of 1 hazardous items scanned went to a drop-off" with its thin progress bar).
Optionally cut to `docs/eval-results.md` rendered for two seconds.

### 2:20-2:30 What is next

> "Next: a pickup and contact flow, verified drop-off confirmations, and more cities.
> The rules are a JSON file, so another city is a data change."

On screen: the Scan screen again, or the title card with the repo link.

Optional 10 second insert if you have room (not in the 2:30 plan): open the gear on the
Scan tab to show Settings, scroll to "Privacy & data" and the "What leaves your phone"
card, and say "no account needed, the photo is shrunk and stripped of location, and with the
AI switch off nothing leaves the phone".

## Expected My impact after the run

Starting from a fresh install and following the steps above exactly: total 3
(Toss 1, Use 1, Give 1) and the line "1 of 1 hazardous items scanned went to a
drop-off". If you retake scans on the same install, every extra hazardous scan raises
the "scanned" figure ("1 of 2 ..."), so the fraction no longer reads 1 of 1. That is
honest, but decide before you record whether you want it in the video.

## Pre-flight checklist

Do this the day before and again right before recording.

- [ ] Backend deployed and healthy: both `curl` checks in `supabase/README.md`
      (identify returns `battery_alkaline` for AA batteries with confidence 0.6 or
      higher; recipes returns 2 to 3 recipes). Send one throwaway `curl` a minute
      before recording so the functions are warm.
- [ ] Settings are at their defaults: open the gear on the Scan tab, or run Settings, "Privacy & data", "Reset all settings". Check "Identify items with AI", "Use my location", "Save scan history" and "Show demo listings" are on. (Reset all settings does not touch scans or impact.)
- [ ] Build the app with the real defines onto the phone:
      `flutter run --release --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...`
      (release mode avoids the debug banner and jank).
- [ ] **Fresh install so My impact starts empty.** Delete the app from the phone, then
      install again (or use Settings, "Reset my impact" and "Clear scan history", which
      also resets the hazardous "scanned" count). Do not pre-scan the items on this install: scans of hazardous
      items count toward the "scanned" figure even if you do not tap the completion button.
      Rehearse on a different install or before the final reinstall.
- [ ] Location permission: grant "While using" once, before recording, so no system
      dialog appears on camera. Confirm the location is reasonable (Boston/Northeastern);
      if the phone is elsewhere, the app uses real GPS and the seed lists are Boston-only.
      The list-item form's "Pickup near" reads "Northeastern campus" when it falls back, and Toss and Give show "Showing places near Northeastern. Location is off."
- [ ] Camera permission: grant it before recording. To show the denied state (optional),
      do it in a separate take.
- [ ] Network: record on Wi-Fi you trust. Check the listings (demo rows from
      `supabase/seed.sql`) load on the Give screen for a textile or appliance scan.
      Demo listings only show while Settings, "Show demo listings" is on.
- [ ] Do Not Disturb on, notifications off, battery above 50 percent, screen brightness
      up, screen recording permission and microphone checked.
- [ ] Items laid out in order of use, good light, plain background.
- [ ] Seed freshness: the Boston Zero Waste Day entry in `assets/seed/dropoffs_boston.json`
      expired on 2026-11-21 and no longer appears in the seed fallback; the retailer
      entries do not expire, so a lithium battery still shows drop-offs. Live Overpass
      results may add others.

### Offline rehearsal (airplane mode)

Rehearse once so you can tell the fallback story with confidence. This is a separate
rehearsal on a throwaway install, not part of the recording unless you want it.

1. Turn on airplane mode (leave location services on; GPS works without data).
2. Scan the battery. Expected: the "What is it?" screen shows the banner "Can't reach the
   scanner right now. Pick what it is instead." above the category picker; no crash. Pick the lithium battery category: Toss opens with
   the rule and the bundled seed drop-offs. The map tiles will be blank (tiles need the
   network) but the list and Directions stay. I dropped it off still logs (local-first).
3. Turn airplane mode off and rescan: the normal path works.
4. Note: the app also keeps scan results locally by image hash, but a live camera frame
   is never byte-identical, so a repeat scan generally needs the network. Do not promise
   offline scanning in the narration; the story is "no dead end".

## If scanning misbehaves on camera

| Symptom | What to do |
| --- | --- |
| Slow scan (over about 5 s) | Keep talking over the "Taking a look..." state; it is real. The app waits up to 8 s, then shows "That took too long. Try again, or pick what it is from the list." Retake if it times out. |
| Wrong category | Retake with the item closer and better lit. If it is still wrong and you are short on time, use "Not sure? Pick from a list" and say "when it is not sure, it asks; it never guesses". |
| Low confidence or "couldn't tell what that is" | Same: the "We couldn't tell what that is. Pick what it is from the list." banner and the picker are the intended safety net. For food and hazardous items the picker gives the right flow (Use or Toss). |
| Give is missing on the food result (only Use and Toss show) | The model returned 0 or no days left. The engine offers Give only with at least 1 day left. Retake with a fresher item (a banana with some green on it, bread from today). |
| Object scan does not offer Give (model said not reusable or poor condition) | Retake with a clearly good item (a clean hoodie, a kettle). The picker cannot substitute here: picking an object by hand is treated as not reusable, so only Toss is offered. If Give still will not appear, record the swap segment from an earlier successful scan opened from the "Recent" strip on the Scan screen, or cut the segment and extend My impact. |
| Backend down | Switch to airplane mode deliberately and make the "no dead end" offline path the story for that segment. |
| Drop-offs empty | Live OpenStreetMap results depend on local mapping, and the bundled seed only covers Boston. Away from Boston the list can be empty (the app then shows "No drop-off found nearby" with an "Open city waste site" button). Record near Northeastern, or accept the empty-state story. |
| Camera black or frozen | Leave and re-enter the Scan tab (the camera restarts). Fully close and reopen the app if needed. If the screen says "Camera is off", camera permission was denied: tap "Open Settings" (the iOS app settings) and allow it. If it says "AI scanning is off", turn "Identify items with AI" back on in the app's Settings. |

Record in sections if that is easier: each segment is independent as long as you keep
the same install, so the My impact numbers add up. Re-recording a segment after tapping a completion button
(I dropped it off, I used it, I gave it away) adds to My impact; reinstall and redo from the start if you need the exact expected
totals above.
