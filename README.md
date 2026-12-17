![The Bouncer — 39 Claudes? They're leaving.](brand/bouncer/github/readme-banner-1280x320.png)

# Mac Resource Orchestrator

[![Release](https://img.shields.io/github/v/release/dhdtech/mac-resource-orchestrator)](https://github.com/dhdtech/mac-resource-orchestrator/releases/latest)
[![Platform](https://img.shields.io/badge/macOS%2013%2B-arm64-lightgrey)](https://github.com/dhdtech/mac-resource-orchestrator/releases/latest)

**39 Claudes? They're leaving.**

A tiny native macOS menu bar app that shows what is eating your CPU and memory, and lets you
kill, freeze or resume the aggressors in one click — or let ordered rules do it automatically.

## Features

- **Menu bar popover** — two gauges (CPU ring with cores/load, Memory ring with used/total),
  sort by CPU or Memory, and a pinned floating panel ("Pin") you can keep open.
- **Groups by parent/child ancestry** — real OS ancestry rolls a process tree into one group
  with summed CPU/RAM, a count badge and a share strip; expand to children (first 8, "Show N
  more" for the rest) with aligned columns.
- **Kill, freeze, resume** — Kill sends `SIGTERM`, waits 2 s, then `SIGKILL`; Freeze sends
  `SIGSTOP`; Resume sends `SIGCONT`. Group and single-row actions. System processes, PID 1 and
  other users' processes are shown but locked.
- **Ordered rule presets** — sentence-style rules (`WHEN [target] exceeds [N]% CPU | GB RAM
  for [N] min THEN [Notify | Freeze | Kill]`) that arm on sustained thresholds and execute
  top-to-bottom, first match wins.
- **Auto-update** — checks the public GitHub Releases feed and installs silently.
- **Launch at login** — toggle via `SMAppService`.

## Install

One command — downloads the latest release, installs it to Applications and opens it:

```bash
URL=$(curl -sL https://api.github.com/repos/dhdtech/mac-resource-orchestrator/releases/latest | grep -o 'https://[^"]*arm64\.dmg' | head -1) && curl -L -o /tmp/RO.dmg "$URL" && MNT=$(hdiutil attach /tmp/RO.dmg -nobrowse | grep -o '/Volumes/.*' | head -1) && pkill -x ResourceOrchestrator 2>/dev/null; rm -rf "/Applications/Mac Resource Orchestrator.app" && cp -R "$MNT/Mac Resource Orchestrator.app" /Applications/ && hdiutil detach "$MNT" && open "/Applications/Mac Resource Orchestrator.app" && xattr -dr com.apple.quarantine "/Applications/Mac Resource Orchestrator.app" 2>/dev/null
```

Or manually: download the latest `.dmg` from [Releases](https://github.com/dhdtech/mac-resource-orchestrator/releases/latest), open it and drag **Mac Resource Orchestrator** to Applications.

Requires macOS 13 (Ventura) or later, Apple silicon (arm64).

### Install locally from the command line

```bash
# Option A — download and install the latest published release (signed + notarized)
gh release download --repo dhdtech/mac-resource-orchestrator --pattern '*.dmg' --dir /tmp/ro
hdiutil attach /tmp/ro/ResourceOrchestrator-*-arm64.dmg -nobrowse
cp -R "/Volumes/Mac Resource Orchestrator/Mac Resource Orchestrator.app" /Applications/
hdiutil detach "/Volumes/Mac Resource Orchestrator"
xattr -dr com.apple.quarantine "/Applications/Mac Resource Orchestrator.app" 2>/dev/null || true
open "/Applications/Mac Resource Orchestrator.app"

# Option B — build from this checkout and install (ad-hoc signed, local only)
./scripts/package.sh
rm -rf "/Applications/Mac Resource Orchestrator.app"
cp -R "build/Mac Resource Orchestrator.app" /Applications/
open "/Applications/Mac Resource Orchestrator.app"
```

The app lives in the menu bar (The Bouncer sunglasses icon) — there is no Dock icon. Local builds
(Option B) are not notarized, so prefer Option A unless you are developing.

## Develop on this repo

Requires macOS 13+ and the Swift 5.9+ toolchain. Xcode is optional — a CommandLineTools-only
install works for building, packaging and tests.

```bash
# 1. Build the library + app targets
swift build

# 2. Run the test suite (Swift Testing)
./scripts/test.sh
#    Always use this script. On a CommandLineTools-only machine plain `swift test`
#    exits 0 without executing Swift Testing tests (false green). The script detects
#    the active developer dir and passes the framework flags the tests need.
#    XCTest needs full Xcode; keep new tests in Swift Testing (`import Testing`,
#    `@Test`, `#expect`) so they run everywhere.

# 3. Build the .app bundle (ad-hoc signed locally)
./scripts/package.sh              # version from ./VERSION
./scripts/package.sh 1.2.0 build  # explicit version + output dir

# 4. Rebuild brand assets (only when editing brand/bouncer/svg/*)
cd brand/bouncer && ./build.sh    # then delete .build/ if generated
```

### Project layout

| Path | What lives there |
|---|---|
| `Sources/OrchestratorCore/` | Pure, unit-tested logic: `Models`, `ProcessSampler` (libproc/Mach), `Grouping`, `ProcessController` (kill/freeze/resume), `RulesEngine`, `RulesStore`, `AppSettings`, `LaunchAtLogin`, `Semver`, `UpdateFeed`, `UpdateInstaller`, `UpdateScheduler` |
| `Sources/ResourceOrchestrator/` | AppKit/SwiftUI shell: `ResourceOrchestratorApp` (MenuBarExtra + windows), `AppModel`, `Theme` (LENS tokens), `Views/` (popover, rows, gauges, settings panes, rule cards, about) |
| `Tests/OrchestratorCoreTests/` | Swift Testing tests for core logic |
| `scripts/` | `package.sh` (build `.app`), `test.sh` (reliable test runner), `Info.plist`, `release-notes.md` |
| `brand/bouncer/` | The Bouncer brand kit (SVG masters + generated icons/ads) |
| `mockups/` | The approved HTML mockups (LENS popover + settings) |
| `docs/` | `design-system.md` (LENS tokens + brand), `superpowers/specs/` and `plans/` |
| `.github/workflows/release.yml` | CI: version stamp → sign → notarize → release |

### Release flow (do not push casually)

Pushing to `main` publishes a **public GitHub Release**: CI derives the next version as
`max(newest vX.Y.Z tag + 1 patch, VERSION file)`, builds the arm64 app, signs with Developer ID,
notarizes + staples the DMG, writes `latest.json`, and creates the GitHub Release with the DMG
and `latest.json` attached. Raise `VERSION` in a commit only when you want a minor/major bump.
Required repo secrets: `APPLE_CERTIFICATE_P12`, `APPLE_CERTIFICATE_PASSWORD`, `APPLE_TEAM_ID`,
`APPLE_ID`, `APPLE_APP_PASSWORD`. See `CLAUDE.md` for the full working agreement.

## Auto-update

The app checks the latest GitHub Release on launch (after a short delay) and every 6 hours.
Version comparison is numeric semver, so any newer version — patch, minor or major — installs
in one download and one relaunch (no stepwise upgrades). The update is verified fail-closed
(SHA-256, codesign, bundle id), then a detached helper swaps the app bundle and reopens it.
Rules and settings live on disk so they survive the update; running processes are not touched.

## Design & brand

- Design system (LENS tokens, typography, motion, row grid): [`docs/design-system.md`](docs/design-system.md)
- Brand kit (The Bouncer): [`brand/bouncer/README.md`](brand/bouncer/README.md) · visual sheet: [`brand/bouncer/brand-guide.html`](brand/bouncer/brand-guide.html)

## Credits

Developer: **DHDTech.io LLC** — <https://dhdtech.io> · Contact: <support@dhdtech.io>

The terminal-copy unwrap logic in [`Sources/OrchestratorCore/TerminalCopyRepair.swift`](Sources/OrchestratorCore/TerminalCopyRepair.swift)
is ported from [Despacer](https://github.com/MattSenter/despacer) by Matt Senter, MIT License.

## License

MIT — see [`LICENSE`](LICENSE). © 2026 DHDTech.io LLC. Source: <https://github.com/dhdtech/mac-resource-orchestrator>.
