# Codex Provider Switcher

A native macOS menu bar app that switches the model provider of the Codex desktop app between **ChatGPT Subscription**, **Amazon Bedrock Runtime** (cross-region) and **Amazon Bedrock Mantle** (in-region) — in one click, without proxies, without modifying Codex and without signing in to ChatGPT again.

## How it works

- Edits only the **managed keys** in `config.toml` with a format-preserving TOML editor. Comments, MCP servers, plugins, projects and unknown keys stay byte-for-byte intact.
- Remembers per-provider values (`model`, `model_reasoning_effort`, `web_search`, `features.fast_mode`, …) and restores them when you switch back. Keys that were absent are removed again.
- Quits Codex **normally** (never force-kills) and aborts if it does not quit. Relaunches it afterwards and rolls back `config.toml` if the launch fails.
- Takes a backup before each write (latest 20 kept, mode `0600`), detects concurrent modifications (hash check right before writing) and replaces the file atomically.
- Never writes `auth.json`, the keychain or `~/.aws`, and never logs out of ChatGPT.

Managed keys: `model_provider`, `model`, `model_reasoning_effort`, `model_reasoning_summary`, `model_context_window`, `model_auto_compact_token_limit`, `model_catalog_json`, `service_tier`, `features.fast_mode`, `web_search`, plus `[model_providers.<bedrock-id>.aws] profile / region`.

## Download

Every push to `main` (and every pull request) builds a universal (Apple Silicon + Intel) app on GitHub Actions:

1. Open **Actions → Build**, pick a run and download the `CodexProviderSwitcher-<version>` artifact.
2. Unzip it (the artifact contains `CodexProviderSwitcher-<version>.zip`, unzip that too) and move **Codex Provider Switcher.app** to `/Applications`.

Pushing a tag such as `v0.1.0` also publishes the zip on the **Releases** page.

CI builds are ad-hoc signed unless signing secrets are configured, so macOS blocks the first launch. Right-click the app → **Open**, or run:

```bash
xattr -dr com.apple.quarantine "/Applications/Codex Provider Switcher.app"
```

To ship Developer ID signed and notarized builds, add these repository secrets: `MACOS_CERTIFICATE_P12` (base64), `MACOS_CERTIFICATE_PASSWORD`, `MACOS_SIGN_IDENTITY`, and optionally `NOTARY_API_KEY_P8` (base64), `NOTARY_API_KEY_ID`, `NOTARY_API_ISSUER_ID`.

## Requirements

- macOS 14 or later (Apple Silicon / Intel)
- Xcode 16+ (Swift 6)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`
- AWS CLI v2 for Bedrock (credential checks and SSO login)

## Build

```bash
make test      # Unit tests for the core library (Swift Testing)
make run       # Debug build and launch the menu bar app
make build     # Release build (universal; VERSION=… BUILD_NUMBER=… to override)
make zip       # Release build packaged as build/CodexProviderSwitcher-<version>.zip
make icon      # Regenerate the app icon from scripts/generate-app-icon.swift
make dmg       # Create a DMG (set SIGN_IDENTITY / NOTARY_PROFILE to sign and notarize)
make cli       # Build the `cps` command line tool
```

`CodexProviderSwitcher.xcodeproj` is generated from `project.yml` and is not checked in.

## Command line (`cps`)

`cps` shares settings, remembered values and backups with the menu bar app. It is handy for Phase 0 verification and automation.

```bash
cps status              # Current provider, Codex app and authentication state
cps plan chatgpt        # Dry run: show the config.toml diff, change nothing
cps switch runtime      # Switch (--yes skips confirmation, --no-launch does not start Codex)
cps aws-check runtime   # aws sts get-caller-identity for the configured profile
cps aws-models runtime  # OpenAI models available in the region (control plane, no charges)
cps backups             # List backups
cps restore <id>        # Restore a backup
```

Providers: `chatgpt` / `openai`, `runtime` / `amazon-bedrock-runtime`, `mantle` / `amazon-bedrock`.

## Switch sequence

1. Validate the target settings against the current `config.toml`
2. For Bedrock: verify AWS credentials with STS
3. Ask for confirmation (configurable) and quit Codex normally
4. Re-read the latest `config.toml` (Codex may write it on quit)
5. Back up, remember the current provider's values, apply the target's values
6. Validate the TOML and write atomically with a conflict check
7. Relaunch Codex (a crash right after launch is detected) and roll back on failure
8. Verify and notify

Progress is recorded in `transaction.json`. If the app crashes mid-switch, you can restore the backup or keep the current file on the next launch.

## Project layout

```
CodexProviderSwitcher/
├── App/             Entry point and AppState (@Observable)         ← app target (project.yml)
├── Features/        Menu bar panel and Settings (SwiftUI)          ← app target
├── Domain/          Provider, ProviderProfile, SwitchState, …      ┐
├── Services/        ConfigBasedProviderSwitcher (actor),           │
│                    ProviderManager (planning), AWSAuthService,     ├ SwiftPM library
│                    CodexProcessManager, NotificationService        │ CodexProviderSwitcherCore
└── Infrastructure/  TOML parser/editor, config repository,          │
                     backups, ConfigWatcher, SettingsRepository      ┘
CLI/                 cps
Tests/               Swift Testing
docs/                Phase 0 verification checklist
```

App data lives in `~/Library/Application Support/CodexProviderSwitcher/` (`settings.json`, `profiles.json`, `transaction.json`, `backups/`). No credentials are stored there.

### Custom provider icons

The menu bar shows a hand-drawn template icon (a toggle whose knob position indicates the provider; see `MenuBarIcon.swift`). The panel uses SF Symbols by default. To use your own artwork, add images named `provider-openai`, `provider-amazon-bedrock-runtime` or `provider-amazon-bedrock` to `CodexProviderSwitcher/Resources` and regenerate the project.

### Development

`"…/Codex Provider Switcher.app/Contents/MacOS/Codex Provider Switcher" --render-ui /tmp/ui` renders the menu bar panel and every Settings tab offscreen (light and dark) to PNG files and quits, which is useful for reviewing the UI.

## Not implemented yet

- Global keyboard shortcut (F-13)
- Subscription quota and Bedrock cost display (F-14 / F-15)
- UI for multiple profiles per provider (the data model already supports it)
- Writing `~/.codex/.env` (currently read-only, with warnings)
- Restart-free switching through a Codex App Server API (swap in another `ProviderSwitching` implementation)

See [docs/phase0-verification.md](docs/phase0-verification.md) for the open verification items.
