# Demo video script (2:30)

Target length 2:30, hard limit 3:00 (Devpost asks for 2 to 3 minutes). Screen
capture from a real phone. Narration is roughly 300 words, so read it at a calm pace.

The numbers in the 1:55 segment do not exist yet. Say them only after
`docs/eval-results.md` has been produced by a real run (see
`docs/submission-checklist.md`). Until then the lines carry bracketed placeholders (the word PENDING and a colon, in square brackets).

## Items to have on hand

| For | Item | Why |
| --- | --- | --- |
| Toss | A rechargeable lithium-ion battery (camera battery, power bank cell, e-bike pack) | Category `battery_lithium`, hazardous: Toss only, with drop-offs |
| Use / Give (food) | A ripe banana with some brown spots (or bread, or leftovers in a container) | Food kind: Use first, then Give, then Toss |
| Give (object) | A hoodie or jacket in good condition (a working kettle also works) | Reusable object in good shape: the Give row appears |
| Backup | A second item of each kind, and a plain unlabeled object (mug) | Retakes, and to show "we do not guess" if there is time |

Shoot items against a plain surface in normal room light, one item, centered.

## Timeline

### 0:00-0:20 The problem (title card or the Scan screen idle)

> "People throw out batteries, bulbs, paint and old electronics because nobody knows
> the rule. A lithium battery crushed in the trash can start a fire.
> Second Look puts the right answer one scan away: use it, give it, or toss it right."

On screen: the Scan screen with the camera live. No clicks yet.

### 0:20-0:55 Lithium battery, Toss with drop-offs

> "I point the camera at a rechargeable battery and tap scan. The model only says what
> it is. It never writes the rule. For a hazardous item the answer is one thing:
> Toss. No Use, no Give. The guidance comes from a curated table sourced from
> MassDEP and the City of Boston: tape the terminals, keep it out of trash and
> recycling. Below that, the nearest valid drop-offs on a map, from OpenStreetMap,
> with a built-in Boston list as backup. One tap hands off to Maps for directions.
> After I drop it off I tap I dropped it off, which takes me back to the camera."

Taps: shutter, Result (the answer card is amber and says "Don't put it in the bin"), tap
through to Toss, scroll to the map and drop-off list, hover a finger over Directions
without launching Maps, tap I dropped it off (the app returns to the Scan screen; it
does not go back to Result, so the same item cannot be logged twice).

### 0:55-1:30 Food, Use and Give

> "Different item, different answer. A ripe banana. Food with a day or more left gets Use first,
> with an estimate of the days left, then Give, then Toss. Use shows quick recipes for what
> I have. Give finds the nearest food pantry. Waste hierarchy: eat it, then share
> it, and only then throw it out. I'll mark it used."

Taps: shutter, Result shows the green Use it answer card with Give it and Toss it right
as quieter cards below. Open Give briefly (nearest pantry), Back, open Use (recipes),
tap I used it (the app then returns to the Scan screen). Tap I used it only once for the
banana, so it is not counted twice.

### 1:30-1:55 A reusable object, list it

> "Now a hoodie in good shape. Because it is reusable, Give is on the table. These
> nearby listings are demo data I seeded around campus; there is no real user base
> yet. I'll list an item: the title is filled in, the category is fixed so
> listings match, the photo is optional. Listing it counts as one item given."

Taps: shutter, open Give, show the nearby demo listings (they carry a "demo" tag),
tap List yours, then List item (the app saves it, shows "Listed" and returns to the Scan
screen). Say "list an item", not "claim". Claiming a listing is not
counted in Impact and the lister is not notified; do not demonstrate it.

### 1:55-2:20 Impact and the eval numbers

> "My impact. Three items, one in each tier, with kilograms kept out of the trash and a
> CO2e figure that is labelled an estimate, because it is. The number I care about
> is the share of scanned hazardous items that actually went to a drop-off: one of
> one here, counted over distinct scans and self-reported with the "I dropped it off" button. On a labeled set of
> [PENDING: photo count from docs/eval-results.md] real photos, the scan picked the
> right category [PENDING: top-1 accuracy], and [PENDING: fallback rate] of
> scans fell back to the manual picker instead of guessing."

On screen: the My impact tab (the headline "You kept 3 things out of the trash", the
three-colour ring, the three tier tiles, the kg and CO2e card, and the hazardous line
with its thin progress bar).
Optionally cut to `docs/eval-results.md` rendered for two seconds.

### 2:20-2:30 What is next

> "Next: a pickup and contact flow, verified drop-off confirmations, and more cities.
> The rules are a JSON file, so another city is a data change."

On screen: the Scan screen again, or the title card with the repo link.

## Expected Impact after the run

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
- [ ] Build the app with the real defines onto the phone:
      `flutter run --release --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...`
      (release mode avoids the debug banner and jank).
- [ ] **Fresh install so Impact starts empty.** Delete the app from the phone, then
      install again. Do not pre-scan the items on this install: scans of hazardous
      items count toward the "scanned" figure even if you do not tap the completion button.
      Rehearse on a different install or before the final reinstall.
- [ ] Location permission: grant "While using" once, before recording, so no system
      dialog appears on camera. Confirm the location is reasonable (Boston/Northeastern);
      if the phone is elsewhere, the app uses real GPS and the seed lists are Boston-only.
      The listing screen's "Pickup near" reads "Northeastern campus" when it falls back.
- [ ] Camera permission: grant it before recording. To show the denied state (optional),
      do it in a separate take.
- [ ] Network: record on Wi-Fi you trust. Check the listings (demo rows from
      `supabase/seed.sql`) load on the Give screen for a textile or appliance scan.
- [ ] Do Not Disturb on, notifications off, battery above 50 percent, screen brightness
      up, screen recording permission and microphone checked.
- [ ] Items laid out in order of use, good light, plain background.
- [ ] Seed freshness: the Boston Zero Waste Day entry in `assets/seed/dropoffs_boston.json`
      expires 2026-11-21 and disappears after that; the retailer entries do not expire,
      so a lithium battery still shows drop-offs.

### Offline rehearsal (airplane mode)

Rehearse once so you can tell the fallback story with confidence. This is a separate
rehearsal on a throwaway install, not part of the recording unless you want it.

1. Turn on airplane mode (leave location services on; GPS works without data).
2. Scan the battery. Expected: the result screen says you are offline and shows the
   category picker; no crash. Pick the lithium battery category: Toss opens with
   the rule and the bundled seed drop-offs. The map tiles will be blank (tiles need the
   network) but the list and Directions stay. I dropped it off still logs (local-first).
3. Turn airplane mode off and rescan: the normal path works.
4. Note: the app also keeps scan results locally by image hash, but a live camera frame
   is never byte-identical, so a repeat scan generally needs the network. Do not promise
   offline scanning in the narration; the story is "no dead end".

## If scanning misbehaves on camera

| Symptom | What to do |
| --- | --- |
| Slow scan (over about 5 s) | Keep talking over the "Identifying" state; it is real. The app waits up to 8 s, then offers the picker. Retake if it times out. |
| Wrong category | Retake with the item closer and better lit. If it is still wrong and you are short on time, use "pick from the list" and say "when it is not sure, it asks; it never guesses". |
| Low confidence or "couldn't tell what that is" | Same: the picker is the intended safety net. For food and hazardous items the picker gives the right flow (Use or Toss). |
| Give is missing on the food result (only Use and Toss show) | The model returned 0 or no days left. The engine offers Give only with at least 1 day left. Retake with a fresher item (a banana with some green on it, bread from today). |
| Object scan does not offer Give (model said not reusable or poor condition) | Retake with a clearly good item (a clean hoodie, a kettle). The picker cannot substitute here: picking an object by hand is treated as not reusable, so only Toss is offered. If Give still will not appear, record the swap segment from an earlier successful scan opened from the recent-scans strip on the Scan screen, or cut the segment and extend Impact. |
| Backend down | Switch to airplane mode deliberately and make the "no dead end" offline path the story for that segment. |
| Drop-offs empty | Live OpenStreetMap results depend on local mapping, and the bundled seed only covers Boston. Away from Boston the list can be empty (the app then shows a card linking to the city waste page). Record near Northeastern, or accept the empty-state story. |
| Camera black or frozen | Leave and re-enter the Scan tab (the camera restarts). Fully close and reopen the app if needed. |

Record in sections if that is easier: each segment is independent as long as you keep
the same install, so the Impact numbers add up. Re-recording a segment after tapping a completion button
(I dropped it off, I used it, I gave it away) adds to Impact; reinstall and redo from the start if you need the exact expected
totals above.
