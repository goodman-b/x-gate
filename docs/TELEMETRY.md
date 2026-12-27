# xtrmntr — Telemetry & Evaluation

xtrmntr's telemetry answers one question: *is the slop filter actually good?* — without sending your feed anywhere you don't choose.

## The short version

- **100% local by default.** Every decision is written to a JSONL ring buffer on your phone. No endpoint configured = no network traffic at all.
- **Snippets are optional.** Toggle post snippets OFF anytime for metadata-only metrics.
- **Export anytime.** One tap gives you a portable `.json` or `.jsonl` file via the iOS Share Sheet.
- **Sync only if you want it.** Point it at your own ClickHouse, or any generic HTTP webhook.

Settings live in the app's **Live** tab: *Collect Local Telemetry*, *Include Post Snippets*, endpoint URL, username, password / bearer token (Keychain), and *Auto-Sync Every 15 Events*.

## Local storage

Events are appended one JSON object per line to:

```
Application Support/XGateTelemetry/events.jsonl
```

- **Ring buffer:** keeps at most **5,000 events**. Past 5,500 lines the oldest half is dropped (newest 2,500 kept), so the file stays small forever.
- **Snippets:** post text is truncated to 240 characters. Turn *Include Post Snippets* OFF and snippets are stored as empty strings — you keep handles, surfaces, decisions, scores, and latencies, just no post text.
- **Clear** in the Live tab wipes the local log and the sync watermark.

## Event format

Every event has exactly these 17 fields (the same shape used for local files, ClickHouse rows, and webhook payloads):

| Field | Type | Meaning |
| --- | --- | --- |
| `ts` | string | UTC timestamp, `yyyy-MM-dd HH:mm:ss.SSS` |
| `device` | string | Device model identifier (e.g. `iPhone17,2`) |
| `app_version` | string | App version (and build) |
| `surface` | string | Where it was seen: Home, Search, Tweet Detail, Profile, List, … |
| `tweet_id` | string | Post ID |
| `handle` | string | Author `@handle` |
| `is_blue` | int | 1 if verified (blue check), else 0 |
| `is_reply` | int | 1 if a reply, else 0 |
| `is_repost` | int | 1 if a repost, else 0 |
| `has_media` | int | 1 if the post has media, else 0 |
| `snippet` | string | Up to 240 chars of post text (empty if snippets are off) |
| `decision` | string | One of `ai_slop`, `slop`, `ad`, `clutter`, `organic_pass`, `user_feedback` |
| `engine` | string | e.g. `apple_ai`, `byo_openai`, `byo_anthropic`, `heuristic` |
| `score` | number | Slop score, 0–1 |
| `reason` | string | Why it was flagged / kept |
| `latency_ms` | number | Classification time in milliseconds |
| `user_action` | string | Your feedback: `false_positive`, `false_negative`, … (empty until you tap) |

Example line:

```json
{"ts":"2026-01-15 12:04:31.123","device":"iPhone17,2","app_version":"2.7.0 (29)","surface":"home","tweet_id":"1234567890","handle":"example","is_blue":0,"is_reply":0,"is_repost":0,"has_media":0,"snippet":"...","decision":"ai_slop","engine":"apple_ai","score":0.91,"reason":"engagement_bait","latency_ms":142.0,"user_action":""}
```

## Portable export — zero infrastructure

In the **Live** tab, tap **Export JSON** or **Export JSONL** and use the iOS Share Sheet (AirDrop to your Mac, Save to Files, etc.).

- **`.jsonl`** (`XGate-telemetry.jsonl`) — one event per line, exactly as stored.
- **`.json`** (`XGate-telemetry-dump.json`) — a pretty-printed dump containing `exported_at`, `device`, `app_version`, a `summary` (counts by decision / engine / surface, FP/FN counts, latency stats, search slop rate), and the full `events` array.

Analyze it locally with `jq`:

```sh
# How many events, and how many were flagged as slop?
jq -s 'length' XGate-telemetry.jsonl
jq -s '[.[] | select(.decision == "ai_slop" or .decision == "slop" or .decision == "ad" or .decision == "clutter")] | length' XGate-telemetry.jsonl

# Slop rate by surface (Home vs Search)
jq -r '[.surface, (.decision == "ai_slop" or .decision == "slop" or .decision == "ad" or .decision == "clutter")] | @tsv' XGate-telemetry.jsonl \
  | sort | uniq -c | sort -rn
```

Or with Python, for a quick precision/recall proxy from your taps:

```python
import json

events = [json.loads(line) for line in open("XGate-telemetry.jsonl")]
flagged = [e for e in events if e["decision"] in ("ai_slop", "slop", "ad", "clutter")]
fp = [e for e in flagged if e["user_action"] == "false_positive"]
fn = [e for e in events if e["user_action"] == "false_negative"]

precision = 1 - len(fp) / len(flagged) if flagged else 0.0
print(f"events={len(events)} flagged={len(flagged)} FP={len(fp)} FN={len(fn)}")
print(f"precision proxy: {precision:.1%}")
```

## Optional: ClickHouse sync

If you run ClickHouse, syncing is one URL away. The app detects a ClickHouse endpoint by `:8123`, a `query=` parameter, or `clickhouse` in the URL, then sends rows as `application/x-ndjson` with `X-ClickHouse-User` / `X-ClickHouse-Key` headers. If your URL has no `query=` parameter, the app appends `INSERT INTO xgate.events FORMAT JSONEachRow` itself.

### 1. Create the database, table, and a least-privilege user

```sql
CREATE DATABASE IF NOT EXISTS xgate;

CREATE TABLE IF NOT EXISTS xgate.events
(
    ts           DateTime64(3),
    device       String,
    app_version  String,
    surface      String,
    tweet_id     String,
    handle       String,
    is_blue      UInt8,
    is_reply     UInt8,
    is_repost    UInt8,
    has_media    UInt8,
    snippet      String,
    decision     String,
    engine       String,
    score        Float64,
    reason       String,
    latency_ms   Float64,
    user_action  String
)
ENGINE = MergeTree
ORDER BY ts;

CREATE USER IF NOT EXISTS 'xgate_writer' IDENTIFIED WITH plaintext_password BY 'YOUR_PASSWORD';
GRANT INSERT, SELECT ON xgate.* TO xgate_writer;
```

### 2. Enter it in the app

In the **Live** tab → *Remote Sync & Options*:

- **Endpoint URL:** `http://your-clickhouse-host:8123`
- **Username:** `xgate_writer`
- **Password / Bearer Token:** `YOUR_PASSWORD` (stored in the Keychain)

Tap **Test** (hits `GET /ping`) and **Sync Now**. With *Auto-Sync Every 15 Events* on, it syncs automatically once 15 unsynced events accumulate.

### 3. Evaluation queries

```sql
-- Precision / recall proxy from your taps (false_positive / false_negative)
SELECT
    countIf(decision IN ('ai_slop', 'slop', 'ad', 'clutter')) AS flagged,
    countIf(decision IN ('ai_slop', 'slop', 'ad', 'clutter') AND user_action = 'false_positive') AS false_positives,
    countIf(user_action = 'false_negative') AS false_negatives,
    1 - countIf(decision IN ('ai_slop', 'slop', 'ad', 'clutter') AND user_action = 'false_positive')
        / nullIf(countIf(decision IN ('ai_slop', 'slop', 'ad', 'clutter')), 0) AS precision_proxy,
    countIf(user_action IN ('false_positive', 'false_negative')) AS labelled
FROM xgate.events;
```

```sql
-- FP / FN by engine and surface
SELECT engine, surface,
       count() AS events,
       countIf(user_action = 'false_positive') AS fp,
       countIf(user_action = 'false_negative') AS fn
FROM xgate.events
GROUP BY engine, surface
ORDER BY events DESC;
```

```sql
-- Home vs Search slop rate
SELECT
    multiIf(lower(surface) LIKE '%search%', 'search',
            lower(surface) LIKE '%home%', 'home', 'other') AS bucket,
    count() AS events,
    countIf(decision IN ('ai_slop', 'slop', 'ad', 'clutter')) AS slop,
    round(100.0 * countIf(decision IN ('ai_slop', 'slop', 'ad', 'clutter')) / count(), 1) AS slop_pct
FROM xgate.events
GROUP BY bucket
ORDER BY events DESC;
```

```sql
-- AI latency: p50 / p95 (overall and for Apple Intelligence)
SELECT engine,
       count() AS n,
       round(quantile(0.5)(latency_ms), 1) AS p50_ms,
       round(quantile(0.95)(latency_ms), 1) AS p95_ms,
       round(avg(latency_ms), 1) AS avg_ms
FROM xgate.events
WHERE latency_ms > 0
GROUP BY engine
ORDER BY n DESC;
```

## Optional: generic HTTP webhook

Any endpoint that accepts JSON works. The app sends:

- **Method:** `POST`
- **Content-Type:** `application/json`
- **Header:** `Authorization: Bearer <secret>` (only if you set a password / token)
- **Body:**

```json
{
  "events": [
    {
      "ts": "2026-01-15 12:04:31.123",
      "device": "iPhone17,2",
      "app_version": "2.7.0 (29)",
      "surface": "home",
      "tweet_id": "1234567890",
      "handle": "example",
      "is_blue": 0,
      "is_reply": 0,
      "is_repost": 0,
      "has_media": 0,
      "snippet": "...",
      "decision": "ai_slop",
      "engine": "apple_ai",
      "score": 0.91,
      "reason": "engagement_bait",
      "latency_ms": 142.0,
      "user_action": ""
    }
  ]
}
```

Enter your webhook URL (e.g. `https://your-server.example/ingest`) and secret in the **Live** tab, then use **Test** (sends a `HEAD` request) and **Sync Now** — or turn on auto-sync.

## Privacy notes

- Telemetry is **off the network until you configure an endpoint** — the local file is the whole story by default.
- The sync password / bearer token lives in the iOS Keychain, never in exported settings.
- Turn snippets off and your exports are pure metadata: who, where, what decision, how fast — no post text.