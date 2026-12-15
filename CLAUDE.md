# CLAUDE.md — Mac Resource Orchestrator

## Purpose

Native macOS menu bar app that shows the machine's CPU and memory aggressors, lets the user
kill, freeze or resume processes instantly, groups processes by real parent/child ancestry, and
runs ordered rule presets that act automatically. Swift + SwiftUI only; no Electron/web runtime.
App name: `Mac Resource Orchestrator`; bundle id `io.dhdtech.mac-resource-orchestrator`;
app target: arm64, macOS 13+.

## Commands

```bash
swift build
./scripts/test.sh           # run tests; adds Swift Testing framework flags on CLT-only machines
./scripts/package.sh        # build .app bundle, stamps Info.plist version from VERSION
cd brand/bouncer && ./build.sh  # regenerate brand assets from svg/ masters
```

## Testing note

- XCTest requires Xcode. On Command-Line-Tools-only machines XCTest is unavailable; write tests
  with Swift Testing (`import Testing`, `@Test`, `#expect`) and run them through
  `./scripts/test.sh`. Plain `swift test` builds there but does not execute Swift Testing tests.
- On machines with Xcode, `swift test` / `./scripts/test.sh` both work normally.

## Architecture

- `OrchestratorCore` library target — process sampling (`libproc` / Mach, never shelling out to
  `ps`/`top`), parent/child grouping, sorting, action safety + kill/freeze/resume, rules engine,
  semver + updater verification helpers. Unit-testable and free of AppKit/SwiftUI.
- `ResourceOrchestrator` app target — `MenuBarExtra` + custom `NSPanel` popover/pinned panel,
  LENS UI, Settings, updater, `SMAppService` login item. Depends on `OrchestratorCore`.

## Release rule — never push to `main` without confirming

**Pushing to `main` publishes a public GitHub Release.** `.github/workflows/release.yml` runs on
every push to `main`: it computes the next version, builds, signs, notarizes, packages the DMG
and creates GitHub Release `vX.Y.Z` plus `latest.json` on the public repo. Never `git push`
(especially to `main`) without explicit confirmation from the user.

## Version rule

- `VERSION` holds the current version (starts at `0.1.0`).
- CI computes the release version: `LATEST_TAG` = newest `vX.Y.Z` by `sort -V`; `TAG_NEXT` =
  `LATEST_TAG` + 1 patch (or `VERSION` file + 1 patch when no tag). `VERSION` = max(VERSION file,
  `TAG_NEXT`) by version sort; if tag `v$VERSION` already exists, bump one more patch.
- The computed version is stamped into the build (`MARKETING_VERSION` / `Info.plist`) locally;
  CI does not commit or push a tag itself — `gh release create` creates it.
- Semver comparison in the app is numeric component-by-component; any newer remote version
  (patch, minor or major jump) installs in a single download; pre-release tags (`-`) ignored.

## Required secrets (repo Actions)

`APPLE_CERTIFICATE_P12`, `APPLE_CERTIFICATE_PASSWORD`, `APPLE_TEAM_ID`, `APPLE_ID`,
`APPLE_APP_PASSWORD`. Values live in the org/existing repo secret store, never in this repo.

## Design contracts

- **LENS tokens**: `docs/design-system.md` (light + dark, WCAG AA verified). Implement as a
  SwiftUI `Theme` / asset catalog color sets; follow macOS light/dark automatically, no manual
  theme switch in the real app.
- **Bouncer brand**: `brand/bouncer/README.md` and `brand/bouncer/brand-guide.html`. The brand
  assets are locked — **never redraw the character**, recolor the suit away from indigo, or edit
  rasters by hand (`svg/` masters + `./build.sh` only). Menu bar uses `bouncer-template-18` as a
  template image; app icon uses `app-icon/AppIcon.icns`.

## Safety rules

- Never target PID ≤ 1, kernel processes, Apple-signed system processes, or processes not owned
  by the current user (shown but actions disabled with a lock indicator).
- Kill flow: `SIGTERM` → wait 2 s → if still alive `SIGKILL`. Freeze: `SIGSTOP`; resume:
  `SIGCONT`. Failures (EPERM/ESRCH) surface as a toast, never silently.
- The auto-updater is **fail-closed**: verify SHA-256 against `latest.json`, codesign (deep,
  strict, Team ID/designated requirement match), bundle id match, single `.app` in the DMG,
  refusal on translocated bundle or non-writable parent; on any failure before the swap, leave
  the old app untouched.
