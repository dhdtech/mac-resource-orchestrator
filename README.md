![The Bouncer — 39 Claudes? They're leaving.](brand/bouncer/github/readme-banner-1280x320.png)

# Resource Orchestrator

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

1. Download the latest `.dmg` from [Releases](https://github.com/dhdtech/mac-resource-orchestrator/releases/latest).
2. Open the DMG and drag **Resource Orchestrator** to Applications.

Requires macOS 13 (Ventura) or later, Apple silicon (arm64).

## Build from source

```bash
swift build
swift test
./scripts/package.sh
```

Requires Swift 5.9+ and macOS 13+.

## Auto-update

The app checks the latest GitHub Release on launch (after a short delay) and every 6 hours.
Version comparison is numeric semver, so any newer version — patch, minor or major — installs
in one download and one relaunch (no stepwise upgrades). The update is verified fail-closed
(SHA-256, codesign, bundle id), then a detached helper swaps the app bundle and reopens it.
Rules and settings live on disk so they survive the update; running processes are not touched.

## Design & brand

- Design system (LENS tokens, typography, motion, row grid): [`docs/design-system.md`](docs/design-system.md)
- Brand kit (The Bouncer): [`brand/bouncer/README.md`](brand/bouncer/README.md) · visual sheet: [`brand/bouncer/brand-guide.html`](brand/bouncer/brand-guide.html)

## License

MIT — see [`LICENSE`](LICENSE).
