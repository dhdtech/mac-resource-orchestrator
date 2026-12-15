# Resource Orchestrator — Design Spec

Date: 2026-12-15
Status: Approved direction (UI, brand, CI, updater), pending spec review
Repo: `dhdtech/mac-resource-orchestrator` (public)

## 1. Product

A native macOS menu bar app that shows the machine's CPU and memory aggressors, lets the user
kill, freeze or resume processes instantly, groups processes by real parent/child ancestry, and
runs ordered rules (presets) that act automatically. It is the first step toward resource
orchestration (rules, scheduling, pauses), not a generic process monitor.

### Goals

1. Extremely lightweight: menu bar resident, no Electron/web runtime, Swift + SwiftUI only.
2. One-click force control: kill (SIGTERM → SIGKILL), freeze (SIGSTOP), resume (SIGCONT).
3. Fast takeover: sort by CPU or memory; grouped rows show group totals; expand to individuals.
4. Rule presets: sentence-style presets, ordered, auto-execute when enabled.
5. Auto start at login.
6. Auto-update silently from the public GitHub repo, supporting any version jump.

### Non-goals (v1)

- Custom rule authoring beyond presets.
- Notifications-first approval flow (rules auto-execute when enabled).
- Intel/universal binary (v1 ships arm64, same as the existing desktop app).
- Cloud sync / telemetry.

## 2. Platform & stack

- **Swift 5.9+ / SwiftUI**, macOS 13+ (Ventura). Swift Package Manager executable target
  (`Package.swift`) assembled into a `.app` bundle by `scripts/package.sh` (Info.plist,
  `AppIcon.icns`, menu bar glyph resources, stamped `CFBundleShortVersionString`); CI builds with
  `swift build -c release` on `macos-latest`.
- **App identity**: app name `Resource Orchestrator`; bundle id `io.dhdtech.mac-resource-orchestrator`.
- **Process data**: Mach / `libproc` (`proc_listallpids`, `proc_pidinfo`, `proc_pid_rusage`,
  `host_statistics64`, `sysctl` for load and physical memory). No shelling out to `ps`/`top`.
- **Menu bar**: `MenuBarExtra` + custom `NSPanel` for the popover/pinned panel, so the popover can
  detach into a movable floating panel ("Pin").
- **Sampling**: default every 2 s (configurable 1 s / 2 s / 5 s in General). CPU % is
  whole-machine 0–100% (cores normalized); memory is resident size (GB).
- **Auto start**: `SMAppService.mainApp` login item registered/unregistered by the General toggle.
- **Theme**: follows macOS light/dark automatically (`@Environment(\.colorScheme)`), matching the
  LENS design tokens (section 4). No manual theme switch in the real app.

## 3. Functional design

### 3.1 Main popover (LENS)

- Header: app mark, "Resource Orchestrator", Pin button; two gauges — CPU (ring, cores, load) and
  Memory (ring, used GB / total GB).
- Controls: sort segmented control `CPU ↓` / `Memory`; process/group count.
- Armed-rule strip: shows the highest-priority armed rule currently relevant.
- Process list:
  - Rows use one shared 4-column grid: `name (1fr) · CPU 46px · RAM 56px · actions 80px`, 8px gaps,
    micro-labels `CPU` / `RAM`. The same grid applies to group rows, single-process rows and
    expanded child rows; child indent is 50px so CPU/RAM/actions align vertically across all rows.
  - Group rows: tile, name (ellipsis), count badge, share strip (members' share of group CPU),
    group CPU/RAM totals, freeze-all + "Kill all" (groups with children only are expandable, with a
    chevron and `aria`/accessibility equivalents; expand via click/Enter/Space).
  - Single-process rows: tile, name, pid, CPU, RAM, freeze + kill.
  - Child rows: 50px indent with connector, name + pid, CPU, RAM, freeze + kill. A group shows its
    first 8 children (sorted by the active sort key) and a "Show N more" button that reveals the
    rest.
  - No duplicate count text ("39 processes" removed; badge carries the count).
  - Zero overflow in all states: longest plausible names ellipsize; `100%`, `12.8GB`, 3-digit counts
    fit their columns; `overflow-x: hidden` on the list.
- Row states: hover, focus-visible ring, pressed. Reduced motion respected.

### 3.2 Actions & safety

- **Kill**: send SIGTERM, wait 2 s, if still alive send SIGKILL. Group kill applies to all member
  PIDs (children expanded by parent/child tree). Confirmation is not asked (one-click, fast).
- **Freeze**: SIGSTOP; frozen processes are marked in the list and can be resumed (SIGCONT) from
  the row or group action.
- **Safety**: never target PID 1, kernel processes, or Apple-signed system processes; processes not
  owned by the current user are shown but kill/freeze is disabled with a lock indicator. Kill/freeze
  failures (EPERM/ESRCH) are reported via toast, not silent.
- Each action shows a short toast ("SIGTERM → claude pid 48211 · escalate to SIGKILL in 2s").

### 3.3 Grouping

- Processes are grouped by real OS parent/child ancestry: a root ancestor (a process whose parent is
  outside the user's session/system or PID 1/launchd) defines a group (e.g. the Claude parent with
  its 39 spawned children). Group totals = sum of CPU and RSS of all descendants.
- Orphan processes become single-process rows. Group ordering uses group totals; children ordering
  uses the active sort key.

### 3.4 Rules (Settings → Rules)

- Presets only (no free-form builder in v1). Each preset card:
  - Priority order: drag handle + number, ▲▼ buttons (keyboard accessible), auto-renumbering.
    Rules execute top to bottom; **first match wins** — when a higher rule acts on a process, lower
    rules skip that process in that evaluation cycle.
  - Header: icon, title, status line ("Claude is 62.4% — 1m 42s of 3m over threshold" /
    "idle" / "Off"), enable switch, move buttons, arming rail whose fill shows sustained-time
    progress toward the rule's duration.
  - Sentence builder: `WHEN [target] exceeds [N] % CPU | GB RAM for [N] min` / `THEN [Notify |
    Freeze | Kill]`. Targets: a process group (Claude, node, …) or Any process.
  - Conditions are sustained: the threshold must hold continuously for the duration; any dip below
    resets the timer.
  - Actions when armed: Notify (macOS notification), Freeze (SIGSTOP on matching group/process),
    Kill (SIGTERM→SIGKILL flow above).
  - "Add preset" opens a preset library (3+ templates) with Add buttons.
- Built-in presets in v1:
  1. Pause runaway Claude agents — Claude group > 50% CPU for 3 min → Freeze.
  2. Kill runaway node servers — node group > 70% CPU for 5 min → Kill.
  3. Flag memory hogs — Any process > 4 GB RAM for 2 min → Notify.
  4. Kill idle browsers — Google Chrome > 30% CPU for 10 min → Kill.
- Rules persist in Application Support (`rules.json`), with the ordered array as the source of truth.
- Safety note is always visible: Kill sends SIGTERM then SIGKILL after 2s; system processes, PID 1
  and protected apps are never targeted.

### 3.5 Settings → General

- Launch at login (toggle, `SMAppService.mainApp`).
- Menu bar shows: CPU + RAM / CPU / RAM / Icon only.
- Sample interval: Every 1s / 2s / 5s.
- Pin opens a floating panel (toggle).
- Notify when a rule acts (toggle).
- About pane: version, build, character note.

## 4. Design system (LENS + The Bouncer)

All tokens verified WCAG AA in both themes; documented in the repo at `docs/design-system.md` and
implemented as a SwiftUI `Theme` / asset catalog color sets.

### 4.1 LENS tokens

| Token | Light | Dark |
|---|---|---|
| Background (panel) | `rgba(250,250,252,.86)` | `rgba(30,31,35,.84)` |
| Card | `#FFFFFF` | `#232428` |
| Ink / Ink-2 / Muted | `#1C1C1E` / `#48484A` / `#636366` | `#F4F4F6` / `#B8B8BE` / `#A0A0A6` |
| Line / strong | `rgba(60,60,67,.14)` / `.22` | `rgba(255,255,255,.1)` / `.18` |
| Tint | `rgba(118,118,128,.08)` | `rgba(255,255,255,.08)` |
| Blue / blue-ink | `#0A84FF` / `#0057C2` | `#5FA8FF` / `#5FA8FF` |
| Green / green-ink | `#30B15A` / `#1F7A43` | `#4CC472` / `#4CC472` |
| Red / red-ink | `#FF3B30` / `#C81E1E` | `#FF6961` / `#FF8A80` |
| CPU stat / hot | `#C2410C` / `#C81E1E` | `#FDBA74` / `#FF7A6E` |
| RAM stat | `#52525B` | `#9A9AA1` |
| Rule armed | bg `rgba(48,177,90,.12)` / ink `#1F6B3A` | rgba(76,196,114,.16) / `#8EDCA6` |
| Focus | `#0A6EDB` | `#5FA8FF` |

Typography: system SF Pro (Display 700 for titles, Text 500–600 for rows, SF Mono for numbers/labels).
Radii: panel 18, cards 13, controls 7–9, switches 11. Motion: 120–180 ms ease; pulse 2 s;
`reduceMotion` disables all.

### 4.2 Brand — The Bouncer

- Mascot: indigo suited doorman, sunglasses, red bow tie, gold badge and hand, tossing an orange
  process cube. Tagline: **"39 Claudes? They're leaving."**
- Brand kit lives at `brand/bouncer/` (SVG masters, `build.sh`, `AppIcon.icns` + iconset, 18pt
  menu bar template/color @1x/@2x/@3x, horizontal lockup, GitHub avatar 1024, social preview
  1280×640, README banner 1280×320, ads 1080 square / 1080×1920 story / 1200×628 wide,
  `brand-guide.html`, `README.md` with palette and clear-space rules).
- Menu bar uses `bouncer-template-18` as a template image (auto light/dark tint); app icon uses
  `AppIcon.icns` (Dock + desktop).
- Palette: suit `#6366F1` (gradient `#8B95FF → #6366F1 → #4338CA`), ink navy `#0A0F1C`, bow tie
  `#FF5A4F/#DC2626`, process orange `#F97316`, badge gold `#FBBF24`, focus blue `#818CF8`.

## 5. Repository plan

Create **public** repo `dhdtech/mac-resource-orchestrator` with `gh repo create
dhdtech/mac-resource-orchestrator --public`, push the initial commit to `main`. Contents:

```
.github/workflows/release.yml     CI: version, build, sign, notarize, release
.gitignore
CLAUDE.md                         repo guide: commands, architecture, release rule, safety,
                                  design system pointers, never-push-without-confirming
LICENSE                           MIT
README.md                         product pitch, The Bouncer banner, feature list, install,
                                  build-from-source, auto-update behaviour, badges
docs/
  design-system.md                LENS tokens + The Bouncer kit usage
  superpowers/specs/…             this spec
  superpowers/plans/…             implementation plan
brand/bouncer/…                   the locked brand kit (moved from mockups work)
mockups/                          direction-b-lens.html, settings-lens.html, logo-concepts.html
scripts/
  build.sh / package.sh           build .app + DMG
  AppIcon.icns wiring
  release-notes template
Sources/ResourceOrchestrator/     Swift sources (App, MenuBar, ProcessSampler, Grouping, Actions,
                                  RulesEngine, Updater, Settings, Theme)
ResourceOrchestrator.xcodeproj/   project file
Tests/                            unit tests (grouping, semver, rule ordering, updater verification)
```

- The working directory `/Volumes/2tb/github-archive/repos/dhdtech/mac-resource-orchestrator` is
  initialized as the repo (`git init -b main`, remote `origin` to the created GitHub repo).
- `CLAUDE.md` must state: push to `main` publishes a public release (never push without confirming);
  version derivation rule; where secrets live; build/test commands; the LENS + Bouncer contracts.

## 6. CI — Release workflow

File `.github/workflows/release.yml`, triggered on `push` to `main` and `workflow_dispatch`,
`permissions: contents: write`, `concurrency: group release-main, cancel-in-progress: false`,
`runs-on: macos-latest`. Mirrors the proven pipeline in `dhdtech.io-desktop-app`, adapted to Swift:

1. **Checkout** (`fetch-depth: 0`).
2. **Compute and stamp release version** (same algorithm as the existing repo):
   - `LATEST_TAG = newest vX.Y.Z by sort -V`; `TAG_NEXT = LATEST_TAG + 1 patch` (or repo `VERSION`
     file + 1 patch when no tag).
   - `VERSION = max(VERSION file, TAG_NEXT)` by version sort; if tag `v$VERSION` already exists,
     bump one more patch.
   - Write `VERSION` into the build settings (`MARKETING_VERSION` / `Info.plist`) locally; no commit,
     no tag push from this step.
3. **Import Developer ID certificate** into a temporary keychain from secrets
   `APPLE_CERTIFICATE_P12` (base64), `APPLE_CERTIFICATE_PASSWORD` (identical secret names to the
   existing repo; configured on this repo).
4. **Build**: `xcodebuild -project … -configuration Release -derivedDataPath build ARCHS=arm64
   CODE_SIGN_IDENTITY="Developer ID Application" DEVELOPMENT_TEAM=$APPLE_TEAM_ID
   OTHER_CODE_SIGN_FLAGS="--timestamp --options runtime"` (hardened runtime; app sandbox off —
   needed for libproc and killing other processes).
5. **Package**: app → staged folder with Applications symlink → signed DMG
   (`hdiutil create`), SHA-256 computed.
6. **Notarize + staple**: `xcrun notarytool submit … --wait` with `APPLE_ID`,
   `APPLE_APP_PASSWORD`, `APPLE_TEAM_ID`; `xcrun stapler staple` + `validate`.
7. **Write `latest.json`** (same schema as existing repo, plus minimum macOS):
   `{ "version", "tag", "url", "sha256", "size", "releasedAt", "minOS": "13.0" }`.
8. **Create GitHub Release** `v$VERSION` targeting `main` with DMG + `latest.json` assets
   (`gh release create`); guard against an existing tag (skip creating duplicate release).
9. **Cleanup keychain** (`if: always()`).

Secrets required on the repo: `APPLE_CERTIFICATE_P12`, `APPLE_CERTIFICATE_PASSWORD`,
`APPLE_TEAM_ID`, `APPLE_ID`, `APPLE_APP_PASSWORD` (values copied from the existing repo/org).
Every successful push to `main` therefore produces a new, higher version and a public release.

## 7. Auto-updater (in-app)

- **Feed**: public GitHub Releases. Check
  `https://api.github.com/repos/dhdtech/mac-resource-orchestrator/releases/latest` (Accept:
  `application/vnd.github+json`); read the `latest.json` release asset for `version`, `url`, `sha256`
  (fallback: release tag + DMG asset URL if the asset is missing).
- **When**: on app launch (after a short delay) and every 6 hours while running; no user prompt,
  failures are logged and retried next cycle.
- **Version comparison**: numeric semver compare, component by component
  (major, minor, patch; missing = 0). Any newer remote version triggers an update exactly like a
  patch bump — 1.0.1→1.0.2, 1.0.1→1.2.0 and 1.0.1→2.0.0 all work in a single download; there is no
  stepwise chain. Pre-release tags (containing `-`) are ignored.
- **Download & verify (fail closed)**:
  1. Download DMG to a temp dir; verify SHA-256 equals `latest.json.sha256`.
  2. Attach read-only with `hdiutil attach -nobrowse -readonly -plist`; parse mount point.
  3. Exactly one `.app` in the image.
  4. `codesign --verify --deep --strict` the candidate app; Team ID / signing identity must match
     the running app (`SecStaticCodeCheckValidity` + designated requirement / Team ID check).
  5. `CFBundleIdentifier` of candidate equals the running bundle id.
  6. Refuse if running bundle is translocated (`AppTranslocation`) or its parent dir isn't writable.
- **Install (same approach as `dhdtech.io-desktop-app/src/main/app-updater.ts`)**:
  - Write a detached `/bin/sh` helper; paths arrive only via environment variables.
  - Helper waits (bounded) for the current PID to exit, copies candidate app to
    `<target>.updating` with `ditto`, removes the old bundle, moves staging into place, detaches
    the DMG, and opens the new app.
  - On any failure before the swap: detach, keep old app untouched, reopen old app if the copy
    failed, log reason, retry next cycle.
- App quits itself right after spawning the helper. Rules/settings are on disk so state survives;
  running processes (e.g. user's Claude sessions) are not touched by the update.

## 8. Testing

- Unit tests: grouping by parent/child ancestry and group totals; semver comparison including
  1.0.1→1.0.2 / 1.2.0 / 2.0.0; rule evaluation order (first match wins, sustained threshold timer
  resets on dip); kill escalation (SIGTERM → 2 s → SIGKILL); updater verification failures leave
  the bundle untouched; path safety.
- Manual verification: real app on macOS in light/dark, launch at login toggle, pin panel, kill and
  freeze real processes, rules arming and firing, one full CI release and an update from the
  previous release.

## 9. Milestones (implementation plan order)

1. Repo scaffold + docs (CLAUDE.md, README, design-system.md, brand kit moved in, LICENSE).
2. Swift app skeleton: menu bar, panel/popover+pin, theme tokens, LENS UI with mock data.
3. Process sampler + grouping + sorting + actions (kill/freeze/resume, safety guards).
4. Rules engine + presets UI + ordering + persistence.
5. Settings (launch at login, menu bar readout, interval, notifications).
6. Unit tests for grouping, semver, rules, updater helpers.
7. `release.yml` + signing/notarization + GitHub Release; create public repo and push.
8. Updater (GitHub Releases feed, verification, detached swap) + end-to-end upgrade test.
9. Final verification against the mockups in light and dark themes.
