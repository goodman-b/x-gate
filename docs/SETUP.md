# xtrmntr — Setup

Two ways to get xtrmntr on your iPhone. Option A is the simplest if you have a Mac; Option B needs no Mac at all once the build is made.

---

## Option A: Build & Install with Xcode on a Mac (Free $0 Apple ID — ~2 minutes)

### 1. Prerequisites

- A Mac with **Xcode 16+** (Xcode 26+ recommended for Apple Intelligence features)
- XcodeGen: `brew install xcodegen`
- An iPhone with **Developer Mode** enabled (`Settings → Privacy & Security → Developer Mode`)

> Runtime note: builds cleanly on Xcode 16+ / 26+ / 27+.
> On-device Apple Intelligence requires iPhone 15 Pro+ on iOS 26+.

### 2. Clone and generate the project

```sh
git clone https://github.com/goodman-b/xtrmntr.git
cd xtrmntr
xcodegen generate
open XGate.xcodeproj
```

### 3. Use your own Bundle ID

The checked-in `project.yml` uses a placeholder bundle ID. Give yours a unique one before building — change `PRODUCT_BUNDLE_IDENTIFIER` (and `bundleIdPrefix`, if you like) to something like:

```yaml
PRODUCT_BUNDLE_IDENTIFIER: com.yourname.xgate
```

After editing `project.yml`, re-run `xcodegen generate` before building. …or just set it in Xcode under **Signing & Capabilities** for the `XGate` target. A unique Bundle ID is required if you ever install the app more than one way.

### 4. Sign with your Apple ID and Run

1. In Xcode, select the **XGate** target → **Signing & Capabilities**.
2. Pick your free Apple ID under **Team** (a Personal Team is fine).
3. Plug in your iPhone, select it as the run destination, and hit **Run** (`⌘R`).

### 5. Trust the developer certificate

The first launch may say the developer is untrusted. On your iPhone:

`Settings → General → VPN & Device Management` → trust your Apple ID's certificate.

### A note on the 7-day free re-sign

- **Free Personal Team ($0):** the app expires after **7 days** and needs a quick re-Run from Xcode (or a sideloading tool) to refresh it.
- **Paid Apple Developer Program ($99/year):** builds last a year and can be shared via TestFlight.
- **AltStore / SideStore:** refresh free builds automatically in the background — handy if you don't want to re-run Xcode every week.

---

## Option B: Build an Unsigned IPA via GitHub Actions

No Mac? Let GitHub build it for you.

1. Push to `main` (or run the workflow manually from the **Actions** tab). The workflow at [`.github/workflows/build-ipa.yml`](../.github/workflows/build-ipa.yml) builds an unsigned Release IPA and uploads it as the **`xtrmntr-unsigned-ipa`** artifact.
2. Download `xtrmntr-unsigned.ipa` from the workflow run.
3. Sideload it with one of:
   - **SideStore** (recommended for automatic refreshes)
   - **AltStore**
   - **PlumeImpactor**

Follow that tool's signing instructions with your own Apple ID — the IPA is unsigned on purpose, so your sideloading tool signs it for your device.

---

## Configuring AI Engines

Open the **AI Brain** tab in the app.

### Default: `Auto` — Apple Intelligence, zero keys

`Auto` tries Apple Intelligence first, on-device via `FoundationModels`. It works with **no API keys at all** on iPhone 15 Pro / 16+ running iOS 26+ (with Apple Intelligence enabled in Settings). If Apple Intelligence isn't available, `Auto` falls through to your BYO Model, then your Custom Judge, then instant JS heuristics.

### Optional: Bring Your Own Model (BYO)

Pick a 1-tap preset, paste your key, done:

| Preset | Endpoint | Default model |
| --- | --- | --- |
| **OpenAI** | `https://api.openai.com/v1` | `gpt-4.1-mini` |
| **Anthropic** | `https://api.anthropic.com/v1` (native `/v1/messages`) | `claude-3-5-haiku-latest` |
| **Gemini** | `https://generativelanguage.googleapis.com/v1beta/openai` (OpenAI-compatible) | `gemini-2.5-flash` |
| **Local / Ollama** | `http://localhost:11434/v1` (or your server's URL) | `llama3.2` |

All API keys are stored in the **iOS Keychain** and never exported with your settings.

### Optional: Custom Judge

Point the Custom Judge field at your own classifier endpoint (any HTTP service that answers with a slop verdict). It's used by `Auto` after Apple Intelligence / BYO, or on its own in the dedicated mode.

---

## Tips

- **Google Sign-In works** inside the built-in OAuth popup — sign into X with Google right in the app.
- **Settings export/import is secret-free:** exporting or importing settings JSON never includes Keychain secrets (BYO API key, telemetry password). You'll re-enter those on the new device.
- **Local models:** for Ollama on another machine on your network, use that machine's address, e.g. `http://your-server-host:11434/v1`.