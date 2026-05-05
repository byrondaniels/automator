# Automatowl

Automatowl is a local-first macOS workflow recorder for finding repetitive computer work worth automating.

> Record boring work. Get a private automation plan. Nothing leaves your computer.

## Requirements

- macOS 14 or newer
- Xcode Command Line Tools with Swift Package Manager
- Optional: Chromium-based browser for the local browser extension bridge
- Optional: Ollama for local LLM analysis
- Optional: Apple Development or Developer ID signing certificate for more stable macOS permissions

Install command line tools if needed:

```sh
xcode-select --install
```

## Quick Start

From the repo root:

```sh
swift build
./scripts/build-app.sh
open /Applications/Automatowl.app
```

In the app, click **Record**, perform a repetitive task, then click **Stop**. The app analyzes the session locally and shows replay, evidence, source/target inference, automation score, recipes, and safe test options.

## macOS Permissions

For best capture quality, grant these permissions to `/Applications/Automatowl.app`:

- Accessibility
- Screen & System Audio Recording
- Input Monitoring

Use the in-app **Options -> Request Permissions** button, or open System Settings manually. After changing permissions, quit and reopen Automatowl.

Prefer running the packaged app from `/Applications`. Running with `swift run Automatowl` can create unstable or duplicate privacy entries because macOS sees a different executable identity.

## Useful Commands

```sh
# Fast compile check
swift build

# Build and install /Applications/Automatowl.app
./scripts/build-app.sh

# Non-interactive health check
./scripts/smoke-test.sh

# Inspect installed app signing
./scripts/signing-status.sh

# Development-only run; permissions may not stick
swift run Automatowl
```

## Stable Signing

By default, `scripts/build-app.sh` ad-hoc signs the app. That is fine for local dogfooding, but macOS may occasionally create duplicate Privacy & Security entries after rebuilds.

If you have a local Apple signing identity:

```sh
SIGN_IDENTITY="Apple Development: Your Name (...)" ./scripts/build-app.sh
./scripts/signing-status.sh
```

## Local Data

All app data stays on the machine.

Primary storage:

```text
~/Library/Application Support/Automatowl/
```

Important files/folders:

```text
sessions/                    Recorded sessions and screenshots
automation-backlog.json       Backlog items
automation-recipes.json       Editable automation recipes
opportunity-workspaces.json   Opportunity workspace state
test-runs.json                Local test results
Automatowl.sqlite             SQLite catalog/migration foundation
```

Generated drafts, sandboxes, handoff bundles, runbooks, and sanitized share bundles are written inside each session folder.

## Optional Browser Extension

The unpacked browser extension lives in:

```text
BrowserExtension/
```

Load it in a Chromium browser with Developer Mode enabled. It sends local page, URL, click, and form metadata to:

```text
http://127.0.0.1:17777
```

Automatowl only stores browser events while recording is active.

## Optional Local LLM

Automatowl can use Ollama for a second local analysis pass. Enable **Options -> Local LLM** in the app. The app can check/setup Ollama at a basic level, and no hosted model is required.

Default model/settings are stored in app settings and can be changed from the UI.

## Project Layout

```text
Sources/Automator/        SwiftUI app, recorder engine, analysis, stores
BrowserExtension/         Optional local browser bridge
Assets/                   App icon assets
scripts/build-app.sh      Builds and installs the macOS app bundle
scripts/smoke-test.sh     Build/signing sanity check
scripts/signing-status.sh Prints installed app signing status
docs/TODO.md              Product and engineering roadmap
```

## Safety Notes

- Deep Logging is off by default. When enabled, raw clipboard text and typed keystrokes may be stored locally.
- Real Run is intentionally locked inside Automatowl. Use Dry Run, Sandbox Run, and generated runbooks before executing anything externally.
- Sanitized share bundles redact screenshots, OCR snippets, raw clipboard text, keystrokes, browser text, file paths, derived workflow evidence, LLM responses, and draft bodies.

## Troubleshooting

- **Permissions keep reappearing:** remove old `Automator`/`Automatowl` entries from System Settings, rebuild/install with `./scripts/build-app.sh`, open `/Applications/Automatowl.app`, then grant permissions again.
- **Screen/OCR evidence is missing:** confirm Screen & System Audio Recording permission and restart the app.
- **Keyboard/mouse metadata is missing:** confirm Input Monitoring and Accessibility permissions.
- **Browser evidence is sparse:** load the optional extension and ensure recording is active.
- **Build fails after local changes:** run `swift build` first, then `./scripts/smoke-test.sh`.

## Roadmap

See [docs/TODO.md](docs/TODO.md).
