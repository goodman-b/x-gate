# xtrmntr v2.7.0 — Test Protocol

Friend-shareable QA & verification protocol. No private IPs, hostnames, device
names, passcodes, or secrets appear in this document — use placeholders such as
`<YOUR_HOST>`, `<YOUR_TEAM_ID>`, `<YOUR_UDID>`, and `<YOUR_API_KEY>` everywhere.

**Golden rule:** every suite must end with a recorded PASS / FAIL and the exact
command or steps used. A test that was not run is `NOT CHECKED`, never PASS.

---

## Suite 1 — Automated JS Filter & Surface Unit Tests

```sh
node --test tests/filter.test.mjs
```

Requires only Node.js (≥ 18) — no npm install, no network, no external files.
The suite is fully self-contained: all GraphQL fixtures are inline, anonymized
builders in the test file itself.

**Acceptance:** 59 tests, 0 fail. (`# tests 59 / # pass 59 / # fail 0` at time
of writing — the count may grow; the fail count must stay 0.)

Coverage checklist (verify by name in the TAP output):

| Area | What to confirm |
|---|---|
| GraphQL ad stripping | `promoted-*` entryIds, `promotedMetadata`-only ads, `adMetadata`-only ads all dropped; organic tweets kept; `removedCount ≥ 1` |
| SearchTimeline | `sq-I-t-*` clutter and promoted search results dropped; organic result kept; cursors preserved |
| `adaptive.json` | REST search (`/i/2/search/adaptive.json`) filtered the same way as GraphQL; cursors preserved |
| Surface detection | All 7 surfaces: `home_for_you`, `home_following`, `search`, `tweet_detail`, `profile`, `list`, plus fallback page-path detection |
| Slop heuristics | giveaway / promo / ragebait scoring; `hide` vs `collapse` actions; VIP / hidden-id / mute rules honoured |
| XHR / fetch interception | `responseText` / `response` rewriting, `fetch` rewrite, invalid JSON fails open (unfiltered, no throw), cache-poisoning guard |
| Collapsed slop reveal | Collapsed bar expands on tap and posts `userFeedback` with `action = revealed_fp` and the correct `surface` |
| Sibling protection | `items` / `moduleItems` (reply threads) keep organic replies while ad siblings drop |
| Telemetry tagging | `organicBatch` and blocked (`xgate-blocked`) events carry `surface` |
| Video quality / download | `Max` (`highest`) pins best MP4, `1080p` / `720p` / `480p` caps pick the right variant, `Auto` leaves variants + HLS untouched; `videoMediaMap` stores the best MP4 for download even when playback is capped; GIFs and quoted videos harvested |

Failure triage: re-run with `node --test --test-reporter=spec tests/filter.test.mjs`
for readable names; never edit a fixture to hide a filter bug — fix
`App/Resources/x-gate-filter.js`.

---

## Suite 2 — Swift Syntax, Static Hygiene & Privacy Audit

```sh
swiftc -parse App/*.swift        # syntax only; must exit 0, no errors
```

- **Privacy / hygiene gate** (must return zero matches for each pattern):

  ```sh
  grep -rEn '192[.]168[.]|10[.][0-9]+[.]|172[.](1[6-9]|2[0-9]|3[01])[.]|sk-[A-Za-z0-9]{20,}|ghp_[A-Za-z0-9]{20,}|AKIA[0-9A-Z]{16}' App/ tests/ project.yml
  grep -ri 'b[ee]rris' App/ tests/ project.yml README.md
  ```

  Also grep for hard-coded Team IDs / device UDIDs in `project.yml` and
  `App/Info.plist` — signing identity belongs in Xcode / CI secrets, not source.
- **Build:** Xcode → generate from `project.yml` (XcodeGen), build Release for
  `generic/platform=iOS`, or push to `main` and confirm the GitHub Actions
  workflow (`.github/workflows/build-ipa.yml`) produces an unsigned IPA whose
  bundle contains `x-gate-filter.js`.
- **Bundle ID note:** `plumesign sign` has **no** `-b` / `--bundle-id` flag.
  Use `--custom-identifier <BUNDLE_ID>` at sign time, or leave the identifier
  from `project.yml` untouched. Changing the identifier creates a new app
  container (fresh WebKit cookie jar); to preserve an existing login, sign
  with the identifier the device already has. Keychain secrets use a fixed
  service name (`local.xgate`), independent of bundle ID.

---

## Suite 3 — Live iPhone Functional & Edge-Case Verification

Use any test iPhone. Record device model / iOS version in the test log (not in
this file). Log in with a throwaway test account.

### 3.1 Fresh launch & login

1. Install a fresh build; launch → login screen appears.
2. Standard X login works; Google OAuth popup opens and completes; the popup
   close button returns cleanly to the app (no stuck overlay, no crash).
3. Reload the app: session persists (cookie jar intact).

### 3.2 Home — `For You` feed

1. Scroll `For You`: promoted posts (`promoted-*`) and clutter modules
   (who-to-follow, prompts, trends) are gone.
2. Floating pill counter increments as posts are filtered.
3. Scroll top → bottom → top repeatedly: no broken scroll, no stuck spinners,
   cursors load the next page.

### 3.3 Home — `Following` feed

1. Switch to `Following`: telemetry surface reads `home_following`.
2. Organic posts from followed accounts are preserved; ads still stripped.

### 3.4 Search surface (`SearchTimeline` + `adaptive.json`)

1. Search a noisy query, e.g. `free AI tools` or `giveaway`.
2. Inline promoted search results are stripped; slop is scored and collapsed
   with `surface = search`.
3. Pagination / cursors work — next page loads, no infinite spinner.

### 3.5 TweetDetail & Profile

1. Open a thread: reply threads and `items` / `moduleItems` siblings preserve
   organic replies; only ad siblings drop.
2. Open a profile timeline: organic posts preserved, `surface = profile`.

### 3.6 Post Quick-Block (`⊘`)

1. In-feed `⊘` button and the floating pill's context-aware red `⊘` both open
   `PostActionSheet`.
2. **Hide This Post** → event `manual_fn`. **Mute `@handle`** → `manual_mute`.
3. Tap-to-Mute phrase chip mutes the phrase; **Always Allow** → `allowed_fp`.
4. Verify each action in the local log / telemetry export.

### 3.7 Collapsed Slop → Tap to Reveal

1. Find a collapsed slop bar; tap it → the post expands in place.
2. Confirm a `user_action = revealed_fp` event was logged (local log / export).

### 3.8 On-Device Apple Intelligence & Multi-Provider BYOM

1. **Auto mode** on an Apple Intelligence–capable device: Apple Intelligence
   is preferred; verdicts appear without a network judge.
2. **Auto mode** on a non-Apple-Intelligence device (e.g. an older iPhone):
   falls back cleanly — no crash, no stuck spinner, heuristic / remote judge
   takes over.
3. Test each preset in turn with a valid key: OpenAI, Anthropic, Gemini,
   Local, and a Custom Judge endpoint. Confirm verdicts, latency, and that a
   bad key / unreachable endpoint degrades gracefully.
4. Confirm API keys are stored in the Keychain, not in exported config.

### 3.9 Online & Custom WebKit Filter Lists

1. Toggle built-in lists on: `WKContentRuleList` compiles (3,500+ domains for
   the default list) with 0 errors; trackers/ads disappear.
2. Add a custom URL list → it downloads, parses, and compiles; remove it →
   rules stop applying. An unreachable custom list shows an error, not a crash.

### 3.10 AI Curated Digest Tab

1. Browse for a few minutes, then open the Digest tab and generate a digest
   from session tweets.
2. Open a curated post from the digest → lands on the correct tweet.

### 3.11 Telemetry, Portable Export & Remote Sync

1. Local JSONL accumulates events across Home **and** Search (check counts).
2. Tap **Export JSON** and **Export JSONL** → iOS Share Sheet opens with valid
   files that parse as JSON / JSON-lines.
3. Configure a ClickHouse endpoint (`http://<YOUR_HOST>:8123`) **or** a webhook
   URL → tap **Test** → HTTP 200. Tap **Sync Now** → unsynced count resets to
   `0` and rows appear in `xgate.events`.
4. **Edge cases:**
   - Unreachable telemetry URL: events stay queued, no crash, sync retries.
   - Snippet privacy toggle OFF: exported rows have `snippet == ""`.
   - **Clear Local Log** empties the store and resets counts.
   - Config JSON export → import round-trip restores settings; **Keychain
     secrets are never exported** (grep the exported file for key values).

### 3.12 Curated Topic Follow Lists & Floating Pill `‹ Back` / `Home` Escape (v2.6.1)

1. **Follow Lists:** enter a topic, tap **Discover** — high-signal accounts appear as cards (handle, signal badge, post count) with **Profile** / **+ Add**; **+ Add** files the account into a list (or creates one).
2. **Live feed:** open a list's live feed → a chronological `(from:...)` search of only those accounts, latest first.
3. **Floating pill:** on the Home feed with no popups, `‹ Back` is hidden; navigating to a profile / thread shows `‹ Back`; returning to Home hides it again. **Home** returns to the top-level feed from anywhere, including popups.

### 3.13 Video Quality Picker & 1-Tap Download (`↓`)

1. **Picker:** Settings → **Video Playback & Downloads** shows all five
   options — **Max** / **1080p** / **720p** / **480p** / **Auto**. Selecting
   each highlights it and shows its description (e.g. `Max` = sharpest MP4,
   `480p` = data saver, `Auto` = X adaptive streaming). Reload the app:
   the choice persists.
2. **Playback caps:** with `720p` (or `480p`) selected, video posts play at
   that cap; with `Max`, the sharpest available MP4 plays; with `Auto`,
   X's adaptive HLS playback is left untouched. Confirm no broken players
   or stuck spinners on any setting.
3. **In-feed `↓` button:** on a video post, the **`↓`** button appears in
   the feed (toggle: **In-Feed Download Button (↓)**). Tap it → toast
   `Downloading … video…`, then **`Saved … video to Photos`** and the file
   is in the Photos app. Deny Photos access → toast
   `Photos access denied — choose Share` and the iOS Share Sheet opens.
4. **`Save Video` in `PostActionSheet`:** open a video post's `⊘` sheet →
   **`Save Video (<quality>)`** appears; tapping it downloads and saves to
   Photos with the same toast (or Share Sheet fallback as above).
5. **Edge cases:** posts with no video show no `↓` / `Save Video`; a failed
   download shows an error toast (`Download failed: …`) and no crash.

---

## Suite 4 — Local Evaluation SQL Queries (ClickHouse)

Table: `xgate.events` (columns from `TelemetryEvent`:
`ts, device, app_version, surface, tweet_id, handle, is_blue, is_reply,
is_repost, has_media, snippet, decision, engine, score, reason, latency_ms,
user_action`). Replace `<YOUR_HOST>` with your server; run via the HTTP
interface on port `8123` or the native client.

```sql
-- 1. Overall volume by surface and decision
SELECT surface, decision, count() AS n
FROM xgate.events GROUP BY surface, decision ORDER BY surface, n DESC;

-- 2. Precision / recall proxy: blocked posts later revealed (FP) vs missed slop (FN)
SELECT
  countIf(decision IN ('ai_slop', 'slop', 'ad', 'clutter')) AS blocked,
  countIf(user_action = 'revealed_fp') AS false_positives,
  countIf(user_action = 'manual_fn') AS false_negatives,
  round(100.0 * false_positives / greatest(blocked, 1), 2) AS fp_rate_pct
FROM xgate.events;

-- 3. FP / FN rate by engine and surface
SELECT engine, surface,
  count() AS n,
  round(100.0 * countIf(user_action = 'revealed_fp') / greatest(countIf(decision IN ('ai_slop', 'slop', 'ad', 'clutter')), 1), 2) AS fp_pct,
  round(100.0 * countIf(user_action = 'manual_fn') / greatest(count(), 1), 2) AS fn_pct
FROM xgate.events GROUP BY engine, surface ORDER BY engine, surface;

-- 4. Home vs Search slop rate
SELECT
  countIf(surface LIKE 'home%') AS home_events,
  countIf(surface = 'search') AS search_events,
  round(100.0 * countIf(surface LIKE 'home%' AND decision IN ('ai_slop', 'slop', 'ad', 'clutter')) / greatest(home_events, 1), 2) AS home_slop_pct,
  round(100.0 * countIf(surface = 'search' AND decision IN ('ai_slop', 'slop', 'ad', 'clutter')) / greatest(search_events, 1), 2) AS search_slop_pct
FROM xgate.events;

-- 5. Apple Intelligence latency p50 / p95 (and all-engine comparison)
SELECT engine,
  quantile(0.5)(latency_ms) AS p50_ms,
  quantile(0.95)(latency_ms) AS p95_ms,
  avg(latency_ms) AS avg_ms,
  count() AS n
FROM xgate.events WHERE latency_ms > 0
GROUP BY engine ORDER BY n DESC;
```

Pass criteria (tune thresholds per release): FP rate < 10% on Home, Search
slop rate visibly above Home, Apple Intelligence p95 within the budget agreed
for the release, and no surface with 0 events after a full Suite 3 pass.

---

## Sign-off

| Suite | Result | Date | Tester |
|---|---|---|---|
| 1 — JS unit tests | | | |
| 2 — Swift / hygiene / build | | | |
| 3 — Live iPhone | | | |
| 4 — Evaluation SQL | | | |