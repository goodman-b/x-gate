# xtrmntr

**A lightweight, zero-subscription, ad-free & slop-free iOS client for X.**

xtrmntr wraps X in a `WKWebView` and cleans the feed where it actually happens: GraphQL JSON interception, WebKit-native content blocking, and on-device-first AI slop filtering. No subscription, no account, no ads — just your timeline, minus the noise.

> Why a web view instead of a VPN / MITM proxy? The official X iOS app enforces code-level TLS pinning plus App Attest, so packet-level filters can't reliably see (or change) its traffic. A `WKWebView` loads X's web app directly, which lets us intercept and rewrite the feed data before it renders.

## Feature Highlights

### Zero Ads & Zero Clutter

- Intercepts `fetch` and `XHR` GraphQL responses on Home / For You, Following, Search, Tweet Detail, Profiles, and Lists.
- Strips promoted posts, recommended follows, and other injected clutter at the JSON layer — before the UI renders them.
- Preserves organic replies, reposts, and pagination cursors, so scrolling and threads keep working normally.

### Native WebKit Filter Lists

- 5 built-in community lists compile into a single `WKContentRuleList` via `WKContentRuleListStore` (two enabled by default):
  - X / Twitter Ads (andrizan) — X-specific promoted & cosmetic rules (~35 rules)
  - Peter Lowe's Ad & Tracker Servers — ~3,600 curated ad & tracking domains
  - OISD Small — ~70k domains, off by default
  - AdGuard Annoyances — popups, banners & web nags, off by default
  - HaGeZi Light — ~104k domains, off by default
- Add any custom AdGuard, hosts-file, or domains list by URL. Compiled rules are capped at 35,000 domains.

### On-Device-First AI Slop Brain

The `Auto` chain falls through in order, using the first engine that can answer:

1. **Apple Intelligence** — on-device `FoundationModels`, zero API keys
2. **BYO Model** — OpenAI, Anthropic (native `/v1/messages`), Gemini (OpenAI-compatible endpoint), or Local / Ollama
3. **Custom Judge** — your own classifier endpoint
4. **JS heuristics** — instant, 0 ms, fully offline fallback

### 1-Tap Post Quick-Block

- A `⊘` button in-feed and a context-aware floating pill.
- **Hide Post**, **Mute `@handle`** for 7 days / 30 days / forever, **tap-to-mute phrase chips**, and **Always Allow** for accounts you trust.

### Selectable Video Quality & 1-Tap Download (v2.5)

- Pick playback quality in Settings — **Max** / **1080p** / **720p** / **480p** / **Auto** (X's adaptive streaming). `Max` pins the sharpest MP4; lower caps save data.
- Tap the in-feed **`↓`** button on any video post to save the highest available MP4 to Photos (or the Share Sheet if Photos access is denied) — one tap, no browser, no watermark.
- `Save Video` is also inside the `PostActionSheet` (via the `⊘` button) for posts where the in-feed button isn't handy.

### Native X Lists Sync, Creation & Timeline Hygiene (`v2.12`)

- **Real X Lists on your X account** — clean, scannable `My Lists` view grouped into `Pinned on X (N/5)` and `All X Lists`, with inline search, 1-tap Pin/Unpin (with real X error & 5-pin-limit feedback), bulk `Select` / delete cleanup, and a dedicated List Detail sheet for managing members (`+ Add @handle` / remove) or opening straight on X.
- **Dedicated `Discover` tab** — search live X by topic, pick accounts with checkboxes, and create a real private X List (or bulk-add into an existing X List of the same name — zero duplicates!) with live progress locking.
- **Prune (`Lists → Prune`)** audits your existing `Home / Following` feed **or any individual X List** using on-device telemetry & heuristics — grouped into **Noisy** / **Watch** / **Clean** with 1-tap **Mute**, **Unfollow**, **Prune** (removes directly from the real X List on X), **VIP**, or **+ List**.

### Floating Island Primary Navigation (`v2.10`)

- A draggable, edge-snapping PiP-style **Floating Island** with haptics, drag-guard (zero accidental clicks while moving it), and remembered screen position across launches.
- Instant 1-tap jump to **`‹ Back`** (long-press → Home), **`🛡️ Live`** (filters & live block counter), **`📋 Lists`** (Follow Lists & Prune), **`✨ AI Brain`**, plus contextual **`⊘`** quick-block and **`↓`** HD video download when viewing a post.

### AI Curated Digest Tab

A topic-driven feed synthesized from your session — your interests, distilled into a digest instead of an endless scroll.

### Privacy-First Local Telemetry & Evaluation

- Local JSONL ring buffer (5,000 events) — nothing leaves the phone unless you say so.
- 1-tap portable `.json` / `.jsonl` export via the iOS Share Sheet.
- Optional ClickHouse or generic HTTP webhook sync. See [docs/TELEMETRY.md](docs/TELEMETRY.md).

## Quickstart

New here? Follow the friend-friendly setup guide: **[docs/SETUP.md](docs/SETUP.md)** — build it yourself with Xcode in about 2 minutes (free Apple ID, $0), or grab an unsigned IPA from GitHub Actions.

## Architecture

```
┌─────────────────────────────────────────────────────────────┐
│  XGate (SwiftUI)                                            │
│                                                             │
│   ┌───────────────┐   ┌────────────────┐   ┌─────────────┐  │
│   │  XWebView     │   │  SlopBrain     │   │  Telemetry  │  │
│   │  WKWebView    │──▶│  Auto chain:   │   │  Store      │  │
│   │               │   │  Apple AI →    │   │  JSONL ring │  │
│   │  x-gate-      │   │  BYO → Judge → │   │  buffer     │  │
│   │  filter.js    │   │  heuristics    │   │  (local)    │  │
│   │  (GraphQL     │   └────────────────┘   └──────┬──────┘  │
│   │   intercept)  │                               │         │
│   └───────┬───────┘                    export / sync        │
│           │  WKContentRuleListStore                      │   │
│           ▼                                              ▼   │
│   ┌───────────────┐                           ClickHouse /    │
│   │ FilterLists   │                           webhook (opt.)  │
│   │ Manager       │                                          │
│   └───────────────┘                                          │
└─────────────────────────────────────────────────────────────┘
          │  https://x.com (web app)
          ▼
        X
```

- **XWebView** loads X's web app and injects `x-gate-filter.js`, which rewrites GraphQL JSON in place.
- **FilterListsManager** fetches community lists, parses them, and compiles blocked domains into one WebKit rule list.
- **SlopBrain** classifies posts through the Auto chain and asks the web layer to hide slop.
- **TelemetryStore** records every decision locally and only syncs when you enable it.

## Running JS Tests

```sh
node --test tests/filter.test.mjs
```

59 JS tests, 0 fail (v2.6.1). No dependencies — Node's built-in test runner only.

## Telemetry & Evaluation

Local-first by default, with portable exports and optional ClickHouse / webhook sync. Full details, DDL, and evaluation queries: **[docs/TELEMETRY.md](docs/TELEMETRY.md)**.

## QA Protocol

Manual test checklist for every release: **[tests/TEST_PROTOCOL.md](tests/TEST_PROTOCOL.md)**.

## License

Shared privately with friends. Use it, tweak it, make it yours.