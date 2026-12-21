# Submission checklist (remaining human steps)

Everything below needs you: an account, a phone, a key, or a public action. The code,
tests and docs are done; none of these steps has been run.

**Dates.** Target submission: **Dec 18, 2026**. Hard deadline: **Dec 21, 2026,
12:00am EST** (that is the end of Dec 20 on the US East Coast; do not plan to use
Dec 21). Today is Nov 16, so there is room, but the eval and the video both depend on
the live backend: do step 1 first.

Rough schedule that leaves slack: backend by Nov 20, device run and eval by Nov 28,
video by Dec 10, submission by Dec 18.

## 0. Tools

```sh
brew install deno supabase/tap/supabase
flutter doctor        # a connected iPhone (or Android phone) with developer mode on
```

You need: a Supabase account, a model-router base URL and API key (9router), and a phone with a cable.

## 1. Deploy the backend

Full details and the "what was and was not tested locally" notes are in
`supabase/README.md`. In order, from the repo root:

1. Create a project at https://supabase.com/dashboard. Note the project ref, the anon
   key (Project Settings, API) and the DB password.
2. Link and apply the schema:
   ```sh
   supabase login
   supabase link --project-ref <PROJECT_REF>
   tool/sync_rules.sh                 # copy the rules table next to the functions
   supabase db push                   # migrations 0001_init, 0002_nearby and 0003_privacy
   ```
   Optional, recommended before `supabase db push`: pin the listing photo URL pattern to
   your project. In `supabase/migrations/0003_privacy.sql` replace `[a-z0-9]{20}` with
   your exact project ref (the part of `https://<ref>.supabase.co` before the first dot).
   Without that edit the pattern still allows any `*.supabase.co` project's bucket.
3. Seed the 25 demo listings: open the dashboard SQL editor and run
   `supabase/seed.sql` (or `psql "<DB connection string>" -f supabase/seed.sql`).
4. Set the model key yourself (never paste it into a file or a chat) and deploy both
   functions:
   ```sh
   supabase secrets set ROUTER_BASE_URL=<https://your-router/v1> ROUTER_API_KEY=<your key> ROUTER_MODEL=cc/claude-haiku-4-5-20251001
   supabase functions deploy identify
   supabase functions deploy recipes
   ```
   **Choose how the app's key will pass the gateway first.** Functions deploy with
   JWT verification on, and a project created now may only show `sb_publishable_...`
   keys, which are not JWTs: every call returns `401` and every scan shows "Can't reach
   the scanner right now". Either (a) use the project's legacy anon JWT key (dashboard,
   Project Settings, API Keys, "Legacy anon, service_role API keys"; starts with `eyJ`;
   never the `service_role` key) as `SUPABASE_ANON_KEY`, or (b) deploy both functions
   with `supabase functions deploy <name> --no-verify-jwt` as a conscious choice (the
   key is public anyway; the real protection is the input caps and the router spend
   cap in step 8b). Details in `supabase/README.md`.
   The `recipes` function was tuned after `supabase/README.md` was first written
   (limits, `max_tokens` 1000, `days_left` 0 to 365), so deploy the current version.
5. `curl` checks (the commands are in `supabase/README.md`, "Verify live"):
   - `identify` with a small JPEG of AA batteries: HTTP 200, `"category_id":"battery_alkaline"`,
     `"confidence"` 0.6 or higher.
   - `identify` with a 2 MB body: `413`.
   - A `401` (`Invalid JWT`) means the key is not a JWT or JWT verification is on:
     see the key choice above.
   - `recipes` with `{"item_name":"bananas","days_left":2}`: 200 and 2 to 3 recipes.
     Also: GET gives `405`, `{"item_name":""}` gives `400`, `days_left: 400` gives `400`,
     a body over 4 KB gives `413`.
   - `supabase functions logs identify` / `recipes` if you only ever see `unknown` or
     empty lists.
6. SQL checks from the same README ("Verify live (after `supabase db push`)"): the demo
   rows come back from `nearby_listings`, and `claim_listing` closes one. Real PostGIS
   and Storage behavior is untested so far, so look at any error here carefully.

## 2. Run on a real device

```sh
flutter pub get
flutter devices
flutter run --release -d <DEVICE_ID> \
  --dart-define=SUPABASE_URL=https://<PROJECT_REF>.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=<project anon key>
```

Walk the whole loop once on a throwaway install: scan a lithium battery (Toss, drop-offs,
Mark done), a banana (Use and Give, Mark done on Use), a reusable object (Give, List
yours); then open Impact and the About page (info icon, top right of Impact). Check
the camera permission prompt, the location prompt, the listing photo picker, and the
dark nav bar under the camera. Fix anything rough you find. Also check the app icon and
that the home-screen name reads "Second Look".

If `flutter run` fails on iOS signing, open `ios/Runner.xcworkspace` in Xcode once and
pick your team.

## 3. Photograph about 60 items and run the eval

Follow `tool/eval/README.md` ("Before you run it" and "Minimum coverage"): about 60
JPEGs in `tool/eval/photos/` (the folder is git-ignored on purpose: raw photos carry
GPS and device EXIF), covering the 12 hazardous categories, a spread of food and
everyday objects, and a few near-duplicates. Write `tool/eval/labels.json` (see
`labels.example.json`; the harness checks every id against the rules). Then:

```sh
SUPABASE_ANON_KEY=<project anon key> dart run tool/eval/eval.dart \
  --endpoint https://<PROJECT_REF>.supabase.co/functions/v1/identify \
  --photos tool/eval/photos \
  --labels tool/eval/labels.json \
  --out docs/eval-results.md
```

Each photo costs one model call. The run prints a note for photos that have no label.
Photograph hazardous items safely: use new or empty items, never a used needle, and do
not open a mercury thermometer.

## 4. Commit `docs/eval-results.md` as measured

Do not edit the numbers. Commit the file and, if you like, `tool/eval/labels.json`
(not the photos). If the top misses are cheap to fix (a sourced rule, a prompt line),
fix them, run `tool/sync_rules.sh`, redeploy `identify`, re-run the eval and commit the
newer results. Keep the weak spots in the file.

## 5. Fill in the writeup (twice: now, and again after step 9)

Fill P1 to P7 and P10 now. P8 (repo URL) and P9 (video URL) do not exist until steps 9
and 7, so come back to the writeup after step 9, fill them, and run the check below
again. Open `docs/devpost-writeup.md`. The "Fill in before submitting" list at the top names
every `[PENDING: ...]` marker and where its value comes from:

| Marker | Value | Source |
| --- | --- | --- |
| P1 | number of labeled photos | `docs/eval-results.md`, Photos |
| P2 | top-1 category accuracy | `docs/eval-results.md` |
| P3 | accuracy at confidence >= 0.6 | `docs/eval-results.md` |
| P4 | fallback rate | `docs/eval-results.md` |
| P5 | mean and p95 latency | `docs/eval-results.md` |
| P6 | the 12 hazardous categories | `docs/eval-results.md`, Per category |
| P7 | biggest misses and what changed | `docs/eval-results.md`, Wrong answers |
| P8 | public repo URL | after step 9 |
| P9 | demo video URL | after step 7 |
| P10 | real hand-off test, optional | your own notes; delete if none |

Also fill the three placeholders in the 1:55 narration of `docs/demo-script.md`.

Check nothing is left (the file's own instructions no longer contain the literal
marker text, so only real markers match):

```sh
grep -nE "\[PENDING[:]" docs/demo-script.md docs/devpost-writeup.md
```

It must print nothing. Then delete the "Fill in before submitting" section from the text
you paste into Devpost.

## 6. Rehearse and record the video

`docs/demo-script.md` has the 2:30 timeline, narration, items, pre-flight checklist and
the airplane-mode rehearsal. Rehearse once on venue-quality network and once in airplane
mode. Record from a real device on a fresh install so Impact starts empty. Length: 2 to 3
minutes, 3:00 maximum.

## 7. Upload the video

Upload to YouTube (unlisted or public) or Vimeo. Open it in a private window to check
it plays without logging in. Paste the URL into the writeup (P9).

## 8. Secrets scan before the repo goes public

```sh
# 1. The scan from the original plan. It returns hits, but every one should be a
#    harmless mention: the variable name ANTHROPIC_API_KEY, api.anthropic.com, the
#    anthropic-version header, "Anthropic key" in docs, and Co-Authored-By trailers.
git log -p | grep -iE "sk-|anthropic|service_role|eyJ" | sort | uniq -c | sort -rn | less

# 2. The strict version: real key shapes. This MUST print nothing.
git log -p | grep -nE "sk-ant-[A-Za-z0-9_-]{16,}|sk-[A-Za-z0-9]{20,}|eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}"

# 3. Only documentation lines may mention service_role (the plan's Step 5 and this
#    file); no line may contain an actual key. Then .env and friends must be ignored.
git log -p | grep -n "service_role" 
git check-ignore -v .env .superpowers build tool/eval/photos/x.jpg
git ls-files | grep -iE "\.env|\.pem|\.jks|key\.properties|secret"
```

When this was last run (before this checklist and the other submission docs were
committed), check 1 printed 75 lines, all benign (variable names, URLs, doc text and 36
co-author lines), check 2 printed nothing, check 3 printed only the plan's Step 5 line,
`git check-ignore` confirmed `.env`, `.superpowers`, `build` and the eval photos are
ignored, and the last `git ls-files` command printed nothing. Re-run after
your own commits (especially after committing `docs/eval-results.md`: it contains the
project host name, which is not a secret, and no key). The Supabase anon key is a public
client key by design, but still do not commit it; it is passed with `--dart-define`.

## 8b. **Set a spend or rate limit on the model-router key (before making the repo public)**

**In your 9router dashboard (or the upstream provider console), cap what the key used
by the functions can spend or how fast it can be called.** `identify` and `recipes` have
no per-user rate limit, so anyone holding the app's public client key (which is in the
app, and in the repo if you ever commit it) can burn through that quota; the cap is the
only protection. Do this before step 9.

## 9. Make the repo public and push

**Your decision: confirm before doing this.** Pushing and making the repository public
are outward-facing and hard to take back (the whole git history becomes visible), so only
do it after the step 8 scan is clean and you are happy with what the history contains.

The repo is local only so far (no remote).

```sh
git remote add origin git@github.com:<you>/second-look.git     # create the empty repo first
git push -u origin feat/second-look
```

Merge to `main` (or set the default branch) as you prefer, then switch the repository to
Public in GitHub (Settings, Danger Zone). Open it in a private window and check the
README renders. Paste the URL into the writeup (P8).

## 10. Submit on Devpost

**Your decision: confirm before doing this.** Submitting publishes the entry under your
name and is the step that counts for judging; only press submit when the writeup has no
markers left and the repo and video links work in a private window.

On the Devpost page for Arbiter Hacks V1: choose **Theme** (not General), then provide
the public repo link, the video link, and paste the writeup sections from
`docs/devpost-writeup.md` (what it does, how we built it, what's next, and the Theme
paragraph). The Theme paragraph states the targeted waste problem and how success is
measured. Submit by **Dec 18**; absolute limit **Dec 21, 12:00am EST**. Re-open the
submission after saving and confirm it shows as submitted, not draft.

## Open decisions (yours)

- **`battery_alkaline` and `paint_latex` are kind `object`, not `hazardous`.** They get
  the object flow (Toss, plus Give when the model marks the item reusable and in good
  condition), not the Toss-only flow that the 12 hazardous categories get. That is a
  data call, not a bug: decide whether the local guidance justifies treating them as
  hazardous. If you change a kind, edit `assets/disposal_rules.json`, run
  `tool/sync_rules.sh`, redeploy `identify` (it checks the model's kind against the
  rules), update any tests that name the kind, and re-run the eval. Note the live
  check in `supabase/README.md` expects AA batteries to come back as `battery_alkaline`.
- **Seed expiry.** The Boston Zero Waste Day entry expires 2026-11-21, so it disappears
  from the Toss list after that; the retailer drop-offs remain. Add or refresh dated
  entries before recording if you want a dated event on screen.
- **App icon.** The icon is generated from `assets/icon/icon.png` (art in
  `tool/icon/*.svg`); replace those files and run `dart run flutter_launcher_icons` if
  you want a different mark. Check it once on a device. After running the generator,
  `git diff ios/Runner.xcodeproj/project.pbxproj`: version 0.14.4 of the tool rewrites
  `ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS` from `YES` to `AppIcon`;
  revert that hunk.
