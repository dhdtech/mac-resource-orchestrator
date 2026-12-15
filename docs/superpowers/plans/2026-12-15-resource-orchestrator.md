# Resource Orchestrator Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship a native SwiftUI macOS menu bar app (`dhdtech/mac-resource-orchestrator`) that lists CPU/memory aggressors grouped by parent/child tree, kills/freezes processes, runs ordered rule presets, auto-updates from public GitHub Releases, and is released on every push to `main` via signed, notarized CI.

**Architecture:** SwiftPM package with a pure library target `OrchestratorCore` (sampling, grouping, process control, rules engine, semver, updater logic — all unit-tested) and an executable SwiftUI target `ResourceOrchestrator` (MenuBarExtra, LENS UI, AppModel). `scripts/package.sh` assembles the signed-ready `.app` bundle with Info.plist, `AppIcon.icns` and menu bar glyphs. GitHub Actions builds, signs with Developer ID, notarizes, staples, and publishes a GitHub Release with DMG + `latest.json`. The in-app updater polls the public repo's latest release and installs any newer semver in one shot via a detached helper.

**Tech Stack:** Swift 5.9+, SwiftUI + AppKit, ServiceManagement (`SMAppService`), Darwin `libproc`/Mach, SwiftPM (`swift build` / `swift test`), bash packaging, GitHub Actions on `macos-latest`, `codesign`, `notarytool`, `stapler`, `hdiutil`, `ditto`, `gh`.

## Global Constraints

- macOS deployment target: 13.0 (Ventura). Architecture: arm64.
- App name `Resource Orchestrator`; bundle id `io.dhdtech.mac-resource-orchestrator`; executable `ResourceOrchestrator`; `LSUIElement = true` (menu bar app, no Dock icon).
- Public repo coordinate: `dhdtech/mac-resource-orchestrator`; default branch `main`.
- CPU percentage is whole-machine 0–100% (per-core normalized by core count). Memory is resident GB.
- Default sample interval 2 s (options 1 s / 2 s / 5 s).
- Kill = SIGTERM, wait 2 s, SIGKILL if still alive. Freeze = SIGSTOP. Resume = SIGCONT.
- Never kill/freeze PID ≤ 1, non-current-user processes, or kernel processes.
- Rules run top to bottom, first matching rule wins per process in a cycle; conditions are sustained (dip resets timer).
- Version rule (same as the existing desktop repo): every push to `main` releases; version = max(newest `vX.Y.Z` tag + 1 patch, `VERSION` file); never reuse an existing tag. Minor/major only when `VERSION` is raised in a commit.
- Updater checks `https://api.github.com/repos/dhdtech/mac-resource-orchestrator/releases/latest` on launch and every 6 h; numeric semver compare (any jump in one step); ignore pre-release tags (containing `-`); fail closed on hash/signature/bundle-id/mount mismatch.
- Secrets names (same as existing repo): `APPLE_CERTIFICATE_P12`, `APPLE_CERTIFICATE_PASSWORD`, `APPLE_TEAM_ID`, `APPLE_ID`, `APPLE_APP_PASSWORD`.
- Never push to `main` without explicit user confirmation — pushing publishes a public release.
- The brand kit is already at `brand/bouncer/` and mockups at `mockups/`; never edit generated PNGs by hand — edit `brand/bouncer/svg/*` and run `brand/bouncer/build.sh`.

---

### Task 1: Repository scaffold, docs, brand & design system

**Files:**
- Create: `.gitignore`, `LICENSE`, `CLAUDE.md`, `README.md`, `docs/design-system.md`, `VERSION`
- Keep: `brand/bouncer/**`, `mockups/**`, `docs/superpowers/specs/2026-12-15-resource-orchestrator-design.md`
- Create git repo: `git init -b main`

**Interfaces:**
- Consumes: existing `brand/bouncer/` assets, `mockups/` HTML files.
- Produces: repo docs and `VERSION` file (`0.1.0`) read by `scripts/package.sh` and CI.

- [ ] **Step 1: Initialize the git repository**

```bash
cd /Volumes/2tb/github-archive/repos/dhdtech/mac-resource-orchestrator
git init -b main
```

- [ ] **Step 2: Write `.gitignore`, `LICENSE` (MIT, copyright "dhdtech"), `VERSION` (`0.1.0`)**

`.gitignore`:
```
.build/
.swiftpm/
build/
.superpowers/
*.xcodeproj
.DS_Store
.Package.resolved
```
`VERSION`: `0.1.0`

- [ ] **Step 3: Write `CLAUDE.md`** with: repo purpose; commands (`swift build`, `swift test`, `./scripts/package.sh`, `./scripts/release-local.sh`); architecture (OrchestratorCore lib vs app target); **pushing to `main` publishes a public GitHub Release — never push without confirming**; version rule; required secrets; design contracts (LENS tokens in `docs/design-system.md`, Bouncer brand in `brand/bouncer/README.md`, brand must not be redrawn); safety rules (never target PID ≤ 1 / other users / kernel; kill is SIGTERM→2s→SIGKILL); updater is fail-closed.

- [ ] **Step 4: Write `README.md`** with: banner `brand/bouncer/github/readme-banner-1280x320.png`, pitch ("39 Claudes? They're leaving."), feature list (menu bar popover, groups by parent/child, kill/freeze, ordered rule presets, auto-update, launch at login), install (download DMG from Releases, drag to Applications), build from source, auto-update explanation (checks latest release, any version jump, silent install + relaunch), link to `docs/design-system.md` and `brand/bouncer/brand-guide.html`.

- [ ] **Step 5: Write `docs/design-system.md`** with the LENS token table (both themes, extracted verbatim from spec §4.1), typography (SF Pro Display/Text, SF Mono for numbers), radii (panel 18, cards 13, controls 7–9, switch 11), motion (120–180 ms, pulse 2 s, reduceMotion disables), row grid spec (`name 1fr · CPU 46 · RAM 56 · actions 80`, gaps 8, child indent 50) and the Bouncer brand summary + pointer to `brand/bouncer/README.md`.

- [ ] **Step 6: Commit**

```bash
git add -A
git commit -m "chore: scaffold repo with docs, design system, brand kit and mockups"
```

---

### Task 2: Swift package skeleton, theme tokens, packaging script

**Files:**
- Create: `Package.swift`, `Sources/OrchestratorCore/Placeholder.swift`, `Sources/ResourceOrchestrator/ResourceOrchestratorApp.swift`, `Sources/ResourceOrchestrator/Theme.swift`, `Sources/ResourceOrchestrator/MenuBarGlyph.swift`, `scripts/package.sh`, `scripts/Info.plist`, `Tests/OrchestratorCoreTests/PlaceholderTests.swift`

**Interfaces:**
- Consumes: `VERSION`, `brand/bouncer/app-icon/AppIcon.icns`, `brand/bouncer/menubar/bouncer-template-18@2x.png`.
- Produces: `Package.swift` targets `OrchestratorCore` (library) and `ResourceOrchestrator` (executable); `Theme` colors; `scripts/package.sh <version> <outdir>` producing `Resource Orchestrator.app`.

- [ ] **Step 1: Write `Package.swift`**

```swift
// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ResourceOrchestrator",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "OrchestratorCore", targets: ["OrchestratorCore"]),
        .executable(name: "ResourceOrchestrator", targets: ["ResourceOrchestrator"])
    ],
    targets: [
        .target(name: "OrchestratorCore", path: "Sources/OrchestratorCore"),
        .executableTarget(
            name: "ResourceOrchestrator",
            dependencies: ["OrchestratorCore"],
            path: "Sources/ResourceOrchestrator"
        ),
        .testTarget(
            name: "OrchestratorCoreTests",
            dependencies: ["OrchestratorCore"],
            path: "Tests/OrchestratorCoreTests"
        )
    ]
)
```

- [ ] **Step 2: Create placeholder core file + placeholder test, run tests**

`Sources/OrchestratorCore/Placeholder.swift`:
```swift
public enum OrchestratorVersion { public static let current = "0.1.0" }
```
`Tests/OrchestratorCoreTests/PlaceholderTests.swift`:
```swift
import XCTest
@testable import OrchestratorCore

final class PlaceholderTests: XCTestCase {
    func testPlaceholder() { XCTAssertEqual(OrchestratorVersion.current, "0.1.0") }
}
```
Run: `swift test` → PASS.

- [ ] **Step 3: Write `Theme.swift`** (dynamic light/dark colors via `NSColor` provider; hex helper)

```swift
import SwiftUI
import AppKit

public enum Theme {
    static func color(light: UInt32, dark: UInt32, alpha: CGFloat = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light, alpha: alpha)
        })
    }
    public static let panel = color(light: 0xFAFAFC, dark: 0x1E1F23, alpha: 0.96)
    public static let card = color(light: 0xFFFFFF, dark: 0x232428)
    public static let ink = color(light: 0x1C1C1E, dark: 0xF4F4F6)
    public static let ink2 = color(light: 0x48484A, dark: 0xB8B8BE)
    public static let muted = color(light: 0x636366, dark: 0xA0A0A6)
    public static let line = color(light: 0x3C4347, dark: 0xFFFFFF, alpha: 0.14)
    public static let tint = color(light: 0x767680, dark: 0xFFFFFF, alpha: 0.08)
    public static let blue = color(light: 0x0A84FF, dark: 0x5FA8FF)
    public static let blueInk = color(light: 0x0057C2, dark: 0x5FA8FF)
    public static let green = color(light: 0x30B15A, dark: 0x4CC472)
    public static let greenInk = color(light: 0x1F7A43, dark: 0x4CC472)
    public static let red = color(light: 0xFF3B30, dark: 0xFF6961)
    public static let redInk = color(light: 0xC81E1E, dark: 0xFF8A80)
    public static let cpuStat = color(light: 0xC2410C, dark: 0xFDBA74)
    public static let cpuHot = color(light: 0xC81E1E, dark: 0xFF7A6E)
    public static let ramStat = color(light: 0x52525B, dark: 0x9A9AA1)
    public static let ruleInk = color(light: 0x1F6B3A, dark: 0x8EDCA6)
    public static let ruleBg = color(light: 0x30B15A, dark: 0x4CC472, alpha: 0.14)
    public static let focus = color(light: 0x0A6EDB, dark: 0x5FA8FF)
    public static let switchOff = color(light: 0x787880, dark: 0xFFFFFF, alpha: 0.32)
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
}
```
Note: hex with alpha fractions in `Theme.line/tint/switchOff` — replace those three with explicit `alpha` values via the same helper (pass `alpha: 0.14` etc.) as written.

- [ ] **Step 4: Write `MenuBarGlyph.swift` and placeholder app entry**

```swift
import AppKit

enum MenuBarGlyph {
    static func image() -> NSImage {
        if let url = Bundle.main.url(forResource: "bouncer-template-18@2x", withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            img.size = NSSize(width: 18, height: 18)
            img.isTemplate = true
            return img
        }
        let fallback = NSImage(systemSymbolName: "eyeglasses", accessibilityDescription: "Resource Orchestrator")
            ?? NSImage()
        fallback.isTemplate = true
        return fallback
    }
}
```
`ResourceOrchestratorApp.swift`:
```swift
import SwiftUI

@main
struct ResourceOrchestratorApp: App {
    var body: some Scene {
        MenuBarExtra {
            Text("Resource Orchestrator")
                .font(.system(size: 13))
                .padding(20)
        } label: {
            Image(nsImage: MenuBarGlyph.image())
        }
        .menuBarExtraStyle(.window)
    }
}
```

- [ ] **Step 5: Write `scripts/Info.plist` and `scripts/package.sh`**

`scripts/Info.plist` keys: `CFBundleIdentifier` `io.dhdtech.mac-resource-orchestrator`, `CFBundleName` `Resource Orchestrator`, `CFBundleExecutable` `ResourceOrchestrator`, `CFBundlePackageType` `APPL`, `CFBundleShortVersionString` `__VERSION__`, `CFBundleVersion` `__VERSION__`, `LSMinimumSystemVersion` `13.0`, `LSUIElement` `true`, `NSPrincipalClass` `NSApplication`, `CFBundleIconFile` `AppIcon`, `NSHumanReadableCopyright` `© dhdtech`.

`scripts/package.sh`:
```bash
#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${1:-$(cat "$ROOT/VERSION")}"
OUT="${2:-$ROOT/build}"
APP="$OUT/Resource Orchestrator.app"

cd "$ROOT"
swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)/ResourceOrchestrator"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/ResourceOrchestrator"
cp "$ROOT/brand/bouncer/app-icon/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp "$ROOT/brand/bouncer/menubar/bouncer-template-18@2x.png" "$APP/Contents/Resources/"
cp "$ROOT/brand/bouncer/menubar/bouncer-color-18@2x.png" "$APP/Contents/Resources/"
sed "s/__VERSION__/$VERSION/g" "$ROOT/scripts/Info.plist" > "$APP/Contents/Info.plist"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true
echo "Built $APP ($VERSION)"
```
Make executable. Run `./scripts/package.sh 0.1.0` → verify `build/Resource Orchestrator.app` exists and `plutil -lint` passes.

- [ ] **Step 6: `swift build` && commit**

```bash
swift build
git add -A && git commit -m "feat: swift package skeleton, LENS theme tokens and app bundler"
```

---

### Task 3: Models and process sampler (libproc + Mach)

**Files:**
- Create: `Sources/OrchestratorCore/Models.swift`, `Sources/OrchestratorCore/ProcessSampler.swift`
- Test: `Tests/OrchestratorCoreTests/ModelsTests.swift`

**Interfaces:**
- Consumes: Darwin `libproc`, `mach`, `sysctl`.
- Produces:
  - `public struct ProcessSample: Identifiable, Equatable { pid: Int32; ppid: Int32; name: String; cpuPercent: Double; rssBytes: UInt64; uid: uid_t; isFrozen: Bool }` with `rssGB: Double`
  - `public struct MachineSnapshot { processes: [ProcessSample]; cpuPercent: Double; usedMemoryGB: Double; totalMemoryGB: Double; loadAverage: Double; coreCount: Int }`
  - `public final class ProcessSampler { public init(); public func sample() -> MachineSnapshot }`
  - `public enum ProcessRules { public static func isProtected(_ s: ProcessSample) -> Bool }`

- [ ] **Step 1: Write `Models.swift`**

```swift
import Foundation

public struct ProcessSample: Identifiable, Equatable {
    public let pid: Int32
    public let ppid: Int32
    public let name: String
    public let cpuPercent: Double      // whole-machine 0..100
    public let rssBytes: UInt64
    public let uid: uid_t
    public let isFrozen: Bool

    public var id: Int32 { pid }
    public var rssGB: Double { Double(rssBytes) / 1_073_741_824 }

    public init(pid: Int32, ppid: Int32, name: String, cpuPercent: Double,
                rssBytes: UInt64, uid: uid_t, isFrozen: Bool) {
        self.pid = pid; self.ppid = ppid; self.name = name
        self.cpuPercent = cpuPercent; self.rssBytes = rssBytes
        self.uid = uid; self.isFrozen = isFrozen
    }
}

public struct MachineSnapshot {
    public let processes: [ProcessSample]
    public let cpuPercent: Double
    public let usedMemoryGB: Double
    public let totalMemoryGB: Double
    public let loadAverage: Double
    public let coreCount: Int
    public init(processes: [ProcessSample], cpuPercent: Double, usedMemoryGB: Double,
                totalMemoryGB: Double, loadAverage: Double, coreCount: Int) {
        self.processes = processes; self.cpuPercent = cpuPercent
        self.usedMemoryGB = usedMemoryGB; self.totalMemoryGB = totalMemoryGB
        self.loadAverage = loadAverage; self.coreCount = coreCount
    }
}

public enum ProcessRules {
    public static func isProtected(_ s: ProcessSample, currentUID: uid_t = getuid()) -> Bool {
        if s.pid <= 1 { return true }
        if s.uid != currentUID { return true }
        if s.name.lowercased().hasPrefix("kernel") { return true }
        return false
    }
}
```

- [ ] **Step 2: Write `ProcessSampler.swift`** (libproc: `proc_listallpids`, `proc_pidinfo(PROC_PIDTBSDINFO)`, `proc_pid_rusage(RUSAGE_INFO_V4)`; CPU delta over elapsed / (1e9 * cores) * 100; memory via `host_statistics64` + `sysctl hw.memsize`; load via `getloadavg`; frozen via `pbi_status == SSTOP`)

Key implementation:
```swift
import Foundation
import Darwin

public final class ProcessSampler {
    private var prevCPU: [Int32: UInt64] = [:]
    private var prevTime: TimeInterval?
    private let coreCount: Int = Int(ProcessInfo.processInfo.activeProcessorCount)
    private let totalMemoryBytes: UInt64 = ProcessInfo.processInfo.physicalMemory

    public init() {}

    public func sample() -> MachineSnapshot {
        let now = Date().timeIntervalSince1970
        let elapsed = prevTime.map { max(now - $0, 0.001) } ?? 1.0
        let pids = currentPIDs()
        var out: [ProcessSample] = []
        var newCPU: [Int32: UInt64] = [:]

        for pid in pids {
            var bsd = proc_bsdinfo()
            let bsdSize = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, bsdSize) == bsdSize else { continue }
            var usage = rusage_info_current()
            let ru = withUnsafeMutablePointer(to: &usage) { ptr in
                ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rusagePtr in
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, rusagePtr)
                }
            }
            let cpuTimeNs = ru == 0 ? (usage.ri_user_time + usage.ri_system_time) : 0
            let prev = prevCPU[pid] ?? cpuTimeNs
            let delta = cpuTimeNs >= prev ? Double(cpuTimeNs - prev) : 0
            let cpuPct = min(100, (delta / 1e9) / elapsed / Double(coreCount) * 100)
            newCPU[pid] = cpuTimeNs
            let name = withUnsafeBytes(of: bsd.pbi_name) { raw -> String in
                let bytes = raw.prefix { $0 != 0 }
                let s = String(bytes: bytes, encoding: .utf8) ?? ""
                return s.isEmpty ? commName(bsd) : s
            }
            let frozen = bsd.pbi_status == UInt32(SSTOP)
            out.append(ProcessSample(
                pid: pid, ppid: Int32(bsd.pbi_ppid), name: name,
                cpuPercent: cpuPct,
                rssBytes: ru == 0 ? usage.ri_resident_size : 0,
                uid: bsd.pbi_uid, isFrozen: frozen))
        }
        prevCPU = newCPU
        prevTime = now
        let used = usedMemoryGB()
        let load = loadAverage()
        let totalCPU = out.reduce(0) { $0 + $1.cpuPercent }
        return MachineSnapshot(processes: out, cpuPercent: min(100, totalCPU),
                               usedMemoryGB: used, totalMemoryGB: Double(totalMemoryBytes) / 1_073_741_824,
                               loadAverage: load, coreCount: coreCount)
    }

    private func currentPIDs() -> [Int32] {
        let maxCount = 4096
        var pids = [pid_t](repeating: 0, count: maxCount)
        let bytes = proc_listallpids(&pids, Int32(maxCount * MemoryLayout<pid_t>.size))
        let count = Int(bytes) / MemoryLayout<pid_t>.size
        return Array(pids.prefix(max(0, count))).filter { $0 > 0 }
    }

    private func commName(_ bsd: proc_bsdinfo) -> String {
        withUnsafeBytes(of: bsd.pbi_comm) { raw in
            let bytes = raw.prefix { $0 != 0 }
            return String(bytes: bytes, encoding: .utf8) ?? "pid"
        }
    }

    private func usedMemoryGB() -> Double {
        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        let usedPages = UInt64(stats.active_count + stats.wire_count + stats.compressor_page_count)
        return Double(usedPages * UInt64(pageSize)) / 1_073_741_824
    }

    private func loadAverage() -> Double {
        var loads = [Double](repeating: 0, count: 3)
        return getloadavg(&loads, 3) > 0 ? loads[0] : 0
    }
}
```

- [ ] **Step 3: Write `ModelsTests.swift`** covering `ProcessRules.isProtected` (pid 1 protected, other uid protected, kernel protected, normal user process not protected) and `rssGB`.

- [ ] **Step 4: Run `swift test` and a live sanity probe**

`swift test` → PASS. Then add a temporary test or `swift run` probe? Use: `swift test --filter ModelsTests`. Live sampling is validated in Task 12.

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat: process models, safety rules and libproc sampler"
```

---

### Task 4: Grouping by parent/child tree (TDD)

**Files:**
- Create: `Sources/OrchestratorCore/Grouping.swift`
- Test: `Tests/OrchestratorCoreTests/GroupingTests.swift`

**Interfaces:**
- Consumes: `ProcessSample`.
- Produces:
  - `public struct ProcessGroup: Identifiable { id: Int32; name: String; root: ProcessSample; children: [ProcessSample]; cpuPercent: Double; rssBytes: UInt64; rssGB: Double; allPIDs: [Int32] }`
  - `public enum SortKey: String, CaseIterable { case cpu, memory }`
  - `public enum Grouping { static func groups(from: [ProcessSample]) -> [ProcessGroup]; static func sorted(_:by:) -> [ProcessGroup]; static func sortedChildren(_:by:) -> [ProcessSample] }`

- [ ] **Step 1: Write failing tests**

```swift
import XCTest
@testable import OrchestratorCore

final class GroupingTests: XCTestCase {
    private func p(_ pid: Int32, _ ppid: Int32, cpu: Double = 0, rss: UInt64 = 0, name: String = "x") -> ProcessSample {
        ProcessSample(pid: pid, ppid: ppid, name: name, cpuPercent: cpu, rssBytes: rss, uid: 501, isFrozen: false)
    }

    func testGroupsByRootAncestorAndSumsTotals() {
        let samples = [
            p(100, 1, cpu: 10, rss: 100, name: "claude"),
            p(101, 100, cpu: 20, rss: 200, name: "claude"),
            p(102, 101, cpu: 5, rss: 50, name: "claude"),
            p(200, 1, cpu: 1, rss: 10, name: "ls")
        ]
        let groups = Grouping.groups(from: samples)
        XCTAssertEqual(groups.count, 2)
        let claude = groups.first { $0.id == 100 }!
        XCTAssertEqual(claude.children.map(\.pid).sorted(), [101, 102])
        XCTAssertEqual(claude.cpuPercent, 35, accuracy: 0.001)
        XCTAssertEqual(claude.rssBytes, 350)
        XCTAssertEqual(claude.allPIDs.sorted(), [100, 101, 102])
    }

    func testHandlesParentCycleWithoutLooping() {
        // A cycle must terminate; each cycle member lands in its own root bucket.
        let groups = Grouping.groups(from: [p(1, 2), p(2, 1)])
        XCTAssertEqual(groups.count, 2)
    }

    func testSortsGroupsByCPUAndMemory() {
        let samples = [
            p(10, 1, cpu: 5, rss: 900, name: "memory"),
            p(20, 1, cpu: 50, rss: 100, name: "cpu")
        ]
        let groups = Grouping.groups(from: samples)
        XCTAssertEqual(Grouping.sorted(groups, by: .cpu).first?.name, "cpu")
        XCTAssertEqual(Grouping.sorted(groups, by: .memory).first?.name, "memory")
    }

    func testSortsChildrenByKey() {
        let kids = [p(11, 10, cpu: 1, rss: 500), p(12, 10, cpu: 9, rss: 100)]
        XCTAssertEqual(Grouping.sortedChildren(kids, by: .cpu).first?.pid, 12)
        XCTAssertEqual(Grouping.sortedChildren(kids, by: .memory).first?.pid, 11)
    }
}
```
Run `swift test --filter GroupingTests` → FAIL (Grouping not defined).

- [ ] **Step 2: Implement `Grouping.swift`**

```swift
import Foundation

public struct ProcessGroup: Identifiable {
    public let id: Int32
    public let name: String
    public let root: ProcessSample
    public let children: [ProcessSample]
    public var cpuPercent: Double { root.cpuPercent + children.reduce(0) { $0 + $1.cpuPercent } }
    public var rssBytes: UInt64 { root.rssBytes + children.reduce(0) { $0 + $1.rssBytes } }
    public var rssGB: Double { Double(rssBytes) / 1_073_741_824 }
    public var allPIDs: [Int32] { [root.pid] + children.map(\.pid) }
}

public enum SortKey: String, CaseIterable {
    case cpu, memory
}

public enum Grouping {
    public static func groups(from samples: [ProcessSample]) -> [ProcessGroup] {
        let byPid = Dictionary(samples.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        func root(of s: ProcessSample) -> Int32 {
            var cur = s
            var seen = Set<Int32>()
            while let parent = byPid[cur.ppid], !seen.contains(cur.pid) {
                seen.insert(cur.pid)
                cur = parent
            }
            return cur.pid
        }
        var buckets: [Int32: (root: ProcessSample, members: [ProcessSample])] = [:]
        for s in samples {
            let r = root(of: s)
            if let existing = buckets[r] {
                buckets[r] = (existing.root, existing.members + [s])
            } else if let rootSample = byPid[r] {
                buckets[r] = (rootSample, [s])
            }
        }
        return buckets.values.map { entry in
            let root = byPid[entry.root.pid] ?? entry.root
            let kids = entry.members.filter { $0.pid != root.pid }
            return ProcessGroup(id: root.pid, name: root.name, root: root, children: kids)
        }
    }

    public static func sorted(_ groups: [ProcessGroup], by key: SortKey) -> [ProcessGroup] {
        groups.sorted { a, b in
            switch key {
            case .cpu: return a.cpuPercent > b.cpuPercent
            case .memory: return a.rssBytes > b.rssBytes
            }
        }
    }

    public static func sortedChildren(_ children: [ProcessSample], by key: SortKey) -> [ProcessSample] {
        children.sorted { a, b in
            switch key {
            case .cpu: return a.cpuPercent > b.cpuPercent
            case .memory: return a.rssBytes > b.rssBytes
            }
        }
    }
}
```

- [ ] **Step 3: Run tests → PASS, commit**

```bash
swift test --filter GroupingTests
git add -A && git commit -m "feat: group processes by parent-child tree with CPU/memory sorting"
```

---

### Task 5: Process control — kill escalation, freeze, resume

**Files:**
- Create: `Sources/OrchestratorCore/ProcessController.swift`
- Test: `Tests/OrchestratorCoreTests/ProcessControllerTests.swift`

**Interfaces:**
- Consumes: `ProcessSample`, `ProcessRules.isProtected`.
- Produces:
  - `public protocol SignalSending { func send(_ signal: Int32, to pid: Int32) -> Int32 }` (default `DarwinSignalSender`)
  - `public struct KillEscalation { public init(graceSeconds: Double = 2.0, sender: SignalSending = DarwinSignalSender(), scheduler: @escaping (Double, @escaping () -> Void) -> Void = { d, f in DispatchQueue.global().asyncAfter(deadline: .now() + d, execute: f) }); public func kill(_ pids: [Int32], canSignal: @escaping (Int32) -> Bool); public func freeze(_ pids: [Int32], canSignal: @escaping (Int32) -> Bool); public func resume(_ pids: [Int32], canSignal: @escaping (Int32) -> Bool) }`
  - Filter helper `public static func allowed(_ pids: [Int32], samples: [ProcessSample]) -> [Int32]`

- [ ] **Step 1: Write `ProcessControllerTests.swift`** (fake signal sender, immediate scheduler, fake alive table)

```swift
import XCTest
import Darwin
@testable import OrchestratorCore

final class ProcessControllerTests: XCTestCase {
    final class FakeSender: SignalSending {
        var sent: [(Int32, Int32)] = []
        func send(_ signal: Int32, to pid: Int32) -> Int32 { sent.append((signal, pid)); return 0 }
    }

    func testKillSendsTermThenKillsOnlySurvivors() {
        let sender = FakeSender()
        var alive: Set<Int32> = [10, 11]
        var pending: (() -> Void)?
        let control = KillEscalation(graceSeconds: 2.0, sender: sender,
            schedule: { _, work in pending = work }, isAlive: { alive.contains($0) })
        control.kill([10, 11])
        XCTAssertEqual(sender.sent.map(\.0), [SIGTERM, SIGTERM])
        alive.remove(10) // pid 10 exits on SIGTERM
        pending?()
        XCTAssertEqual(sender.sent.last?.0, SIGKILL)
        XCTAssertEqual(sender.sent.last?.1, 11)
        XCTAssertEqual(sender.sent.filter { $0.0 == SIGKILL }.count, 1)
    }

    func testFreezeAndResumeSendStops() {
        let sender = FakeSender()
        let control = KillEscalation(sender: sender, schedule: { _, _ in }, isAlive: { _ in true })
        control.freeze([10, 12])
        control.resume([10])
        XCTAssertEqual(sender.sent.map(\.0), [SIGSTOP, SIGSTOP, SIGCONT])
    }

    func testAllowedFiltersProtectedProcesses() {
        let ok = ProcessSample(pid: 50, ppid: 1, name: "claude", cpuPercent: 1, rssBytes: 0, uid: getuid(), isFrozen: false)
        let root = ProcessSample(pid: 1, ppid: 0, name: "launchd", cpuPercent: 0, rssBytes: 0, uid: 0, isFrozen: false)
        let other = ProcessSample(pid: 60, ppid: 1, name: "x", cpuPercent: 0, rssBytes: 0, uid: getuid() &+ 1, isFrozen: false)
        XCTAssertEqual(ProcessControl.allowed([50, 1, 60], samples: [ok, root, other]), [50])
    }
}
```
Run `swift test --filter ProcessControllerTests` → FAIL.

- [ ] **Step 2: Implement `ProcessController.swift`**

```swift
import Foundation
import Darwin

public protocol SignalSending {
    func send(_ signal: Int32, to pid: Int32) -> Int32
}

public struct DarwinSignalSender: SignalSending {
    public init() {}
    public func send(_ signal: Int32, to pid: Int32) -> Int32 { kill(pid, signal) }
}

public struct ProcessControl {
    public static func allowed(_ pids: [Int32], samples: [ProcessSample]) -> [Int32] {
        let byPid = Dictionary(samples.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
        return pids.filter { pid in
            guard let s = byPid[pid] else { return false }
            return !ProcessRules.isProtected(s)
        }
    }
}

public struct KillEscalation {
    private let graceSeconds: Double
    private let sender: SignalSending
    private let schedule: (Double, @escaping () -> Void) -> Void
    private let isAlive: (Int32) -> Bool

    public init(graceSeconds: Double = 2.0,
                sender: SignalSending = DarwinSignalSender(),
                schedule: @escaping (Double, @escaping () -> Void) -> Void = { d, f in
                    DispatchQueue.global().asyncAfter(deadline: .now() + d, execute: f)
                },
                isAlive: @escaping (Int32) -> Bool = { kill($0, 0) == 0 }) {
        self.graceSeconds = graceSeconds
        self.sender = sender
        self.schedule = schedule
        self.isAlive = isAlive
    }

    public func kill(_ pids: [Int32]) {
        let targets = pids.filter { $0 > 1 }
        guard !targets.isEmpty else { return }
        for pid in targets { _ = sender.send(SIGTERM, to: pid) }
        schedule(graceSeconds) {
            for pid in targets where isAlive(pid) { _ = sender.send(SIGKILL, to: pid) }
        }
    }

    public func freeze(_ pids: [Int32]) {
        for pid in pids where pid > 1 { _ = sender.send(SIGSTOP, to: pid) }
    }

    public func resume(_ pids: [Int32]) {
        for pid in pids where pid > 1 { _ = sender.send(SIGCONT, to: pid) }
    }
}
```

- [ ] **Step 3: `swift test --filter ProcessControllerTests` → PASS; commit**

```bash
git add -A && git commit -m "feat: process control with SIGTERM->SIGKILL escalation, freeze and resume"
```

---

### Task 6: Main popover UI (LENS), pin panel, AppModel

**Files:**
- Create: `Sources/ResourceOrchestrator/AppModel.swift`, `Sources/ResourceOrchestrator/Views/MainPopoverView.swift`, `Sources/ResourceOrchestrator/Views/GaugeView.swift`, `Sources/ResourceOrchestrator/Views/ProcessRowView.swift`, `Sources/ResourceOrchestrator/Views/SettingsView.swift` (shell, filled in Tasks 8–9)
- Modify: `Sources/ResourceOrchestrator/ResourceOrchestratorApp.swift`

**Interfaces:**
- Consumes: `ProcessSampler`, `Grouping`, `KillEscalation`, `ProcessControl`, `Theme`.
- Produces: `@MainActor final class AppModel: ObservableObject` with `@Published var snapshot: MachineSnapshot`, `groups: [ProcessGroup]`, `sortKey: SortKey`, `expanded: Set<Int32>`, `showAllChildren: Set<Int32>`, `toast: String?`, `rules: [Rule]`, `selectedTab` (Rules/General/About), `refresh()`, `kill(pids:)`, `killGroup(_:)`, `freeze(pids:)`, `resume(pids:)`.

- [ ] **Step 1: Write `AppModel.swift`**

```swift
import Foundation
import SwiftUI
import OrchestratorCore

@MainActor
final class AppModel: ObservableObject {
    @Published var snapshot = MachineSnapshot(processes: [], cpuPercent: 0, usedMemoryGB: 0,
                                              totalMemoryGB: 0, loadAverage: 0, coreCount: 1)
    @Published var sortKey: SortKey = .cpu
    @Published var expanded: Set<Int32> = []
    @Published var showAllChildren: Set<Int32> = []
    @Published var toast: String?
    @Published var rules: [Rule] = RulesStore.defaults
    @Published var settings = AppSettings.load()
    @Published var pane: SettingsPane = .rules

    private let sampler = ProcessSampler()
    private let control = KillEscalation()
    private let engine = RulesEngine()
    private let store = RulesStore()
    private var timer: Timer?
    private var toastTask: Task<Void, Never>?

    var groups: [ProcessGroup] { Grouping.sorted(Grouping.groups(from: snapshot.processes), by: sortKey) }

    func start() {
        refresh()
        let interval = settings.sampleIntervalSeconds
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        snapshot = sampler.sample()
        let decisions = engine.evaluate(rules: rules, groups: Grouping.groups(from: snapshot.processes), now: Date().timeIntervalSince1970)
        for d in decisions { perform(d) }
    }

    private func perform(_ d: RuleDecision) {
        switch d.action {
        case .notify: show("Rule \(ruleTitle(d.ruleID)) matched \(d.groupName)")
        case .freeze: control.freeze(d.pids); show("SIGSTOP · \(d.groupName) × \(d.pids.count)")
        case .kill: control.kill(d.pids); show("SIGTERM → \(d.groupName) × \(d.pids.count) · SIGKILL in 2s")
        }
    }

    func ruleTitle(_ id: UUID) -> String { rules.first { $0.id == id }?.title ?? "Rule" }

    func killGroup(_ g: ProcessGroup) {
        let pids = ProcessControl.allowed(g.allPIDs, samples: snapshot.processes)
        control.kill(pids); show("SIGTERM → \(g.name) × \(pids.count) · SIGKILL in 2s")
    }
    func freezeGroup(_ g: ProcessGroup) {
        let pids = ProcessControl.allowed(g.allPIDs, samples: snapshot.processes)
        control.freeze(pids); show("SIGSTOP · \(g.name) × \(pids.count)")
    }
    func kill(_ s: ProcessSample) {
        let pids = ProcessControl.allowed([s.pid], samples: snapshot.processes)
        control.kill(pids); show("SIGTERM → \(s.name) pid \(s.pid)")
    }
    func toggleFreeze(_ s: ProcessSample) {
        guard ProcessControl.allowed([s.pid], samples: snapshot.processes).first != nil else { return }
        if s.isFrozen { control.resume([s.pid]); show("SIGCONT · \(s.name) pid \(s.pid)") }
        else { control.freeze([s.pid]); show("SIGSTOP · \(s.name) pid \(s.pid)") }
    }
    func toggleGroupFreeze(_ g: ProcessGroup) {
        let pids = ProcessControl.allowed(g.allPIDs, samples: snapshot.processes)
        if g.root.isFrozen { control.resume(pids); show("SIGCONT · \(g.name) × \(pids.count)") }
        else { control.freeze(pids); show("SIGSTOP · \(g.name) × \(pids.count)") }
    }
    func show(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { try? await Task.sleep(nanoseconds: 1_900_000_000); if !Task.isCancelled { toast = nil } }
    }
}
```

- [ ] **Step 2: Write `GaugeView.swift`** — ring (Circle trim with gradient), CPU/Mem gauge cards per LENS (48pt ring, value text, SF Mono sub).
- [ ] **Step 3: Write `ProcessRowView.swift`** — shared 4-column geometry (`Grid`/fixed frames: CPU 46, RAM 56, actions 80, gaps 8), tile (colored rounded square by group name hash or first letter), name ellipsis, count badge, share strip, `Kill all` + freeze icon for groups; child rows with 50pt leading indent and connector line; hover/focus states; `.buttonStyle(.plain)`; accessibility labels; "Show N more" button.
- [ ] **Step 4: Write `MainPopoverView.swift`** — fixed panel width 424; header row (brand mark "RO", "Resource Orchestrator", Pin button using `openWindow(id: "panel")`), gauges grid, sort segmented control (`CPU ↓` / `Memory`) + count note, armed-rule strip (first enabled rule summary), scroll list of groups, footer (Rules/General buttons opening settings sheet/window), toast overlay. Window-style popover via MenuBarExtra `.window`.
- [ ] **Step 5: Define `enum SettingsPane: String, CaseIterable { case rules, general, about }` in `SettingsView.swift`. Update `ResourceOrchestratorApp.swift`** with `@StateObject var model = AppModel()`, call `model.start()` on appear, `Window("Orchestrator", id: "panel") { MainPopoverView(model: model) }.windowStyle(.hiddenTitleBar).defaultSize(width: 424, height: 620)` for pinned panel, and Settings scene for the settings window.

- [ ] **Step 6: Build & launch**

```bash
swift build && ./scripts/package.sh 0.1.0 && open "build/Resource Orchestrator.app"
```
Verify: menu bar icon appears (template, light/dark), popover matches `mockups/direction-b-lens.html` light + dark, sorting works, expand/collapse works.

- [ ] **Step 7: Commit**

```bash
git add -A && git commit -m "feat: LENS popover UI, pin panel and live process list"
```

---

### Task 7: Rules engine with ordering and sustained conditions (TDD)

**Files:**
- Create: `Sources/OrchestratorCore/RulesEngine.swift`
- Test: `Tests/OrchestratorCoreTests/RulesEngineTests.swift`

**Interfaces:**
- Consumes: `ProcessGroup`, `ProcessSample`.
- Produces:
  - `public struct Rule: Codable, Identifiable, Equatable { id: UUID; title: String; target: RuleTarget; metric: RuleMetric; threshold: Double; durationSeconds: Int; action: RuleAction; enabled: Bool; iconName: String }`
  - `public enum RuleTarget: Codable, Equatable { case group(String); case any }`
  - `public enum RuleMetric: String, Codable { case cpu, memoryGB }`
  - `public enum RuleAction: String, Codable { case notify, freeze, kill }`
  - `public struct RuleDecision: Equatable { ruleID: UUID; pids: [Int32]; action: RuleAction; groupName: String }`
  - `public final class RulesEngine { init(); func evaluate(rules: [Rule], groups: [ProcessGroup], now: TimeInterval) -> [RuleDecision]; func progress(ruleID: UUID, groupID: Int32, now: TimeInterval) -> (elapsed: TimeInterval, over: Bool) }`

- [ ] **Step 1: Write failing tests**

```swift
import XCTest
@testable import OrchestratorCore

final class RulesEngineTests: XCTestCase {
    private func sample(_ pid: Int32, _ ppid: Int32 = 1, cpu: Double, rssGB: Double = 0, name: String = "claude") -> ProcessSample {
        ProcessSample(pid: pid, ppid: ppid, name: name, cpuPercent: cpu,
                      rssBytes: UInt64(rssGB * 1_073_741_824), uid: 501, isFrozen: false)
    }
    private func rule(_ title: String, target: RuleTarget, threshold: Double, duration: Int,
                      action: RuleAction = .freeze, enabled: Bool = true) -> Rule {
        Rule(id: UUID(), title: title, target: target, metric: .cpu, threshold: threshold,
             durationSeconds: duration, action: action, enabled: enabled, iconName: "claude")
    }

    func testDoesNotFireBeforeDurationThenFires() {
        let engine = RulesEngine()
        let groups = Grouping.groups(from: [sample(10, cpu: 60)])
        let r = rule("pause", target: .group("claude"), threshold: 50, duration: 180)
        XCTAssertTrue(engine.evaluate(rules: [r], groups: groups, now: 0).isEmpty)
        XCTAssertTrue(engine.evaluate(rules: [r], groups: groups, now: 100).isEmpty)
        let decisions = engine.evaluate(rules: [r], groups: groups, now: 180)
        XCTAssertEqual(decisions.count, 1)
        XCTAssertEqual(decisions[0].pids, [10])
        XCTAssertEqual(decisions[0].action, .freeze)
    }

    func testDipResetsSustainedTimer() {
        let engine = RulesEngine()
        let hot = Grouping.groups(from: [sample(10, cpu: 60)])
        let cool = Grouping.groups(from: [sample(10, cpu: 10)])
        let r = rule("pause", target: .group("claude"), threshold: 50, duration: 10)
        _ = engine.evaluate(rules: [r], groups: hot, now: 0)
        _ = engine.evaluate(rules: [r], groups: cool, now: 5)
        _ = engine.evaluate(rules: [r], groups: hot, now: 8)
        XCTAssertTrue(engine.evaluate(rules: [r], groups: hot, now: 17).isEmpty)
        XCTAssertEqual(engine.evaluate(rules: [r], groups: hot, now: 18).count, 1)
    }

    func testFirstMatchWinsAcrossOrderedRules() {
        let engine = RulesEngine()
        let groups = Grouping.groups(from: [sample(10, cpu: 90), sample(11, ppid: 10, cpu: 5), sample(20, cpu: 90, name: "node")])
        let first = rule("freeze claude", target: .group("claude"), threshold: 50, duration: 1, action: .freeze)
        let second = rule("kill any", target: .any, threshold: 50, duration: 1, action: .kill)
        _ = engine.evaluate(rules: [first, second], groups: groups, now: 0)
        let decisions = engine.evaluate(rules: [first, second], groups: groups, now: 5)
        XCTAssertEqual(decisions.map(\.ruleID), [first.id, second.id])
        XCTAssertEqual(Set(decisions[0].pids), [10, 11])
        XCTAssertEqual(decisions[1].pids, [20])
    }

    func testDisabledRuleIgnored() {
        let engine = RulesEngine()
        let groups = Grouping.groups(from: [sample(10, cpu: 99)])
        let r = rule("off", target: .any, threshold: 10, duration: 1, enabled: false)
        _ = engine.evaluate(rules: [r], groups: groups, now: 0)
        XCTAssertTrue(engine.evaluate(rules: [r], groups: groups, now: 10).isEmpty)
    }

    func testMemoryMetricUsesGroupTotalGB() {
        let engine = RulesEngine()
        let groups = Grouping.groups(from: [sample(10, cpu: 1, rssGB: 3), sample(11, ppid: 10, cpu: 1, rssGB: 2)])
        var r = rule("mem", target: .group("claude"), threshold: 4, duration: 1)
        r.metric = .memoryGB
        _ = engine.evaluate(rules: [r], groups: groups, now: 0)
        XCTAssertEqual(engine.evaluate(rules: [r], groups: groups, now: 5).count, 1)
    }
}
```
Run `swift test --filter RulesEngineTests` → FAIL.

- [ ] **Step 2: Implement `RulesEngine.swift`**

```swift
import Foundation

public enum RuleTarget: Codable, Equatable {
    case group(String)
    case any
}
public enum RuleMetric: String, Codable { case cpu, memoryGB }
public enum RuleAction: String, Codable { case notify, freeze, kill }

public struct Rule: Codable, Identifiable, Equatable {
    public var id: UUID
    public var title: String
    public var target: RuleTarget
    public var metric: RuleMetric
    public var threshold: Double
    public var durationSeconds: Int
    public var action: RuleAction
    public var enabled: Bool
    public var iconName: String
    public init(id: UUID = UUID(), title: String, target: RuleTarget, metric: RuleMetric,
                threshold: Double, durationSeconds: Int, action: RuleAction, enabled: Bool, iconName: String) {
        self.id = id; self.title = title; self.target = target; self.metric = metric
        self.threshold = threshold; self.durationSeconds = durationSeconds
        self.action = action; self.enabled = enabled; self.iconName = iconName
    }
}

public struct RuleDecision: Equatable {
    public let ruleID: UUID
    public let pids: [Int32]
    public let action: RuleAction
    public let groupName: String
}

public final class RulesEngine {
    private var overSince: [UUID: [Int32: TimeInterval]] = [:]

    public init() {}

    public func evaluate(rules: [Rule], groups: [ProcessGroup], now: TimeInterval) -> [RuleDecision] {
        var decisions: [RuleDecision] = []
        var claimed = Set<Int32>()
        for rule in rules where rule.enabled {
            for group in groups {
                guard matches(rule.target, group), !group.allPIDs.contains(where: claimed.contains) else { continue }
                let value = metricValue(rule.metric, group)
                if value > rule.threshold {
                    let start = overSince[rule.id]?[group.id] ?? now
                    overSince[rule.id, default: [:]][group.id] = start
                    if now - start >= Double(rule.durationSeconds) {
                        claimed.formUnion(group.allPIDs)
                        decisions.append(RuleDecision(ruleID: rule.id, pids: group.allPIDs,
                                                      action: rule.action, groupName: group.name))
                        overSince[rule.id]?[group.id] = nil
                    }
                } else {
                    overSince[rule.id]?[group.id] = nil
                }
            }
        }
        return decisions
    }

    public func progress(ruleID: UUID, groupID: Int32, now: TimeInterval) -> (elapsed: TimeInterval, over: Bool) {
        guard let start = overSince[ruleID]?[groupID] else { return (0, false) }
        return (max(0, now - start), true)
    }

    private func matches(_ target: RuleTarget, _ group: ProcessGroup) -> Bool {
        switch target {
        case .any: return true
        case .group(let name): return group.name.caseInsensitiveCompare(name) == .orderedSame
        }
    }

    private func metricValue(_ metric: RuleMetric, _ group: ProcessGroup) -> Double {
        switch metric {
        case .cpu: return group.cpuPercent
        case .memoryGB: return group.rssGB
        }
    }
}
```

- [ ] **Step 3: Run tests → PASS; commit**

```bash
swift test --filter RulesEngineTests
git add -A && git commit -m "feat: ordered rule engine with sustained thresholds and first-match-wins"
```

---

### Task 8: Rules persistence, built-in presets, Rules settings UI

**Files:**
- Create: `Sources/OrchestratorCore/RulesStore.swift`, `Sources/ResourceOrchestrator/Views/RulesSettingsView.swift`, `Sources/ResourceOrchestrator/Views/RuleCardView.swift`
- Modify: `Sources/ResourceOrchestrator/AppModel.swift`

**Interfaces:**
- Consumes: `Rule`, `RulesEngine`.
- Produces: `public final class RulesStore { init(directory: URL = defaultDir()); var rules: [Rule] { get }; func load() -> [Rule]; func save(_ rules: [Rule]); static let defaults: [Rule] }`; `RulesSettingsView(model:)`.

- [ ] **Step 1: Write `RulesStore.swift`** — JSON at `~/Library/Application Support/ResourceOrchestrator/rules.json`; `load()` returns file contents or `defaults`; `save` atomic write; `defaults` = the 4 built-in presets from spec §3.4:
  1. "Pause runaway Claude agents" — target `.group("Claude")`, `.cpu`, 50, 180, `.freeze`, enabled true.
  2. "Kill runaway node servers" — target `.group("node")`, `.cpu`, 70, 300, `.kill`, enabled true.
  3. "Flag memory hogs" — target `.any`, `.memoryGB`, 4, 120, `.notify`, enabled false.
  4. "Kill idle browsers" — target `.group("Google Chrome")`, `.cpu`, 30, 600, `.kill`, enabled false.
  (Note: `Rule` is Codable with associated-value enum `RuleTarget` — add `CodingKeys`/custom Codable in `RulesEngine.swift` if needed: encode `.group(name)` as `{"group":"Claude"}` and `.any` as `{"any":{}}`.)

- [ ] **Step 2: Write `RuleCardView.swift`** matching the settings mockup: order handle number + grip icon (drag via `.onDrag`/`.onDrop(of: [.text])` with a UUID payload), ▲▼ buttons (disabled at ends), icon tile, title, status line with live progress (`progress`), enable `Toggle`, builder rows `WHEN [target menu] exceeds [TextField number] [% CPU|GB RAM] for [TextField] min` and `THEN [Notify|Freeze|Kill]` segmented picker, arming rail `GeometryReader` fill = elapsed/duration when armed. Light/dark via Theme. Accessibility labels on all controls.
- [ ] **Step 3: Write `RulesSettingsView.swift`** with header, "Add preset" -> library of 3 templates (Add appends Rule), list of `RuleCardView`, reorder handlers mutating `model.rules` then `store.save`, safety footer.
- [ ] **Step 4: Wire `AppModel`**: load rules from store on init; save on any change (`didSet` or explicit `saveRules()`); call `engine.evaluate` each refresh and execute decisions; notifications via `UNUserNotificationCenter` when action == .notify and settings notify enabled (request authorization once).
- [ ] **Step 5: Build & verify**: `swift build && ./scripts/package.sh 0.1.0` — rules screen matches `mockups/settings-lens.html` in light/dark; reorder drag + ▲▼ persist across relaunch (check `rules.json`).
- [ ] **Step 6: Commit**

```bash
git add -A && git commit -m "feat: rules persistence, presets library and ordered Rules UI"
```

---

### Task 9: General settings, launch at login, menu bar readout, About

**Files:**
- Create: `Sources/OrchestratorCore/AppSettings.swift`, `Sources/OrchestratorCore/LaunchAtLogin.swift`, `Sources/ResourceOrchestrator/Views/GeneralSettingsView.swift`, `Sources/ResourceOrchestrator/Views/AboutView.swift`
- Modify: `Sources/ResourceOrchestrator/Views/SettingsView.swift`, `Sources/ResourceOrchestrator/ResourceOrchestratorApp.swift`

**Interfaces:**
- Consumes: `Theme`.
- Produces: `public struct AppSettings: Codable, Equatable { menuBarReadout: MenuBarReadout; sampleIntervalSeconds: Double; pinOpensPanel: Bool; notifyOnRuleAction: Bool; static func load() -> AppSettings; func save() }`; `public enum LaunchAtLogin { static var isEnabled: Bool { get }; static func set(_ enabled: Bool) throws }` using `SMAppService.mainApp.register()/unregister()`.

- [ ] **Step 1: Write `AppSettings.swift`** — JSON at `~/Library/Application Support/ResourceOrchestrator/settings.json`, defaults: readout `.cpuAndRAM`, interval 2.0, pinOpensPanel true, notifyOnRuleAction true. `MenuBarReadout: String, Codable, CaseIterable { case cpuAndRAM, cpu, ram, iconOnly }`.
- [ ] **Step 2: Write `LaunchAtLogin.swift`**:

```swift
import Foundation
import ServiceManagement

public enum LaunchAtLogin {
    public static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }
    public static func set(_ enabled: Bool) throws {
        if enabled { try SMAppService.mainApp.register() }
        else { try SMAppService.mainApp.unregister() }
    }
}
```
- [ ] **Step 3: Write `GeneralSettingsView.swift`** — rows matching the mockup: Launch at login toggle bound to `LaunchAtLogin`, Menu bar shows picker (CPU + RAM / CPU / RAM / Icon only), Sample interval picker (1s/2s/5s), Pin opens floating panel toggle, Notify when a rule acts toggle; changes saved and applied (restart timer on interval change).
- [ ] **Step 4: Write `AboutView.swift`** — Bouncer mark, name, version from `Bundle.main.infoDictionary["CFBundleShortVersionString"]`, build, note about menu bar app.
- [ ] **Step 5: Write `SettingsView.swift`** — window with 160pt sidebar (Rules / General / About) + content pane, matching mockup layout; traffic-light-free hidden title bar or standard window; persist selected pane.
- [ ] **Step 6: Update menu bar label** in `ResourceOrchestratorApp.swift` to honor `menuBarReadout` and show e.g. `84% · 21.4G`; update every refresh.
- [ ] **Step 7: Build, verify toggling Launch at login registers login item (`sfltool dumpbtm` or System Settings > General > Login Items), commit**

```bash
swift build
git add -A && git commit -m "feat: general settings, launch at login, menu bar readout and about"
```

---

### Task 10: Auto-updater — semver, feed, verification, detached install

**Files:**
- Create: `Sources/OrchestratorCore/Semver.swift`, `Sources/OrchestratorCore/UpdateFeed.swift`, `Sources/OrchestratorCore/UpdateInstaller.swift`, `Sources/OrchestratorCore/UpdateScheduler.swift`
- Test: `Tests/OrchestratorCoreTests/SemverTests.swift`, `Tests/OrchestratorCoreTests/UpdateInstallerTests.swift`
- Modify: `Sources/ResourceOrchestrator/AppModel.swift` (start scheduler)

**Interfaces:**
- Consumes: `URLSession`, `Process`, `crypto` (`CryptoKit.SHA256`), `hdiutil`, `codesign`, `ditto`.
- Produces:
  - `public struct Semver: Comparable { let major, minor, patch: Int; init?(_ raw: String); static func < }`
  - `public struct ReleaseInfo: Equatable { version: Semver; dmgURL: URL; sha256: String; size: Int }`
  - `public struct UpdateFeed { let repo: String; init(repo: String = "dhdtech/mac-resource-orchestrator"); func fetchLatest() async throws -> ReleaseInfo? }`
  - `public enum UpdateVerifier { static func bundleRootFromExecutablePath(_: String) -> String?; static func parseMountPoint(plist: String) -> String?; static func sha256(ofFileAt: URL) throws -> String; static func isNewer(current: Semver, remote: Semver) -> Bool }`
  - `public struct UpdateInstaller { init(...); func install(dmgPath: URL, expectedSHA256: String, version: String) async -> Result<Void, UpdateError> }` plus `public enum UpdateHelper { static let script: String; static func env(pid: Int32, sourceApp: String, targetApp: String, mountPoint: String) -> [String: String] }`
  - `public final class UpdateScheduler { init(appVersion: Semver, onReadyToQuit: @escaping () -> Void); func start(); func checkOnce() async }`

- [ ] **Step 1: Write `SemverTests.swift`** covering: parse `v1.2.3`, `1.2.3`, invalid, pre-release `1.2.3-beta` returns nil; `isNewer`: 1.0.2 > 1.0.1, 1.2.0 > 1.0.1, 2.0.0 > 1.0.1, 1.0.1 not newer than 1.2.0, equal not newer; `parseMountPoint` with plist XML (non-empty wins over empty string); `bundleRootFromExecutablePath("/Applications/X.app/Contents/MacOS/X") == "/Applications/X.app"` and rejects nested paths. Run → FAIL.

- [ ] **Step 2: Implement `Semver.swift`**

```swift
import Foundation

public struct Semver: Comparable, Equatable, CustomStringConvertible {
    public let major: Int, minor: Int, patch: Int
    public init?(_ raw: String) {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") { s.removeFirst() }
        if s.contains("-") || s.contains("+") { return nil }
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let ma = Int(parts[0]), let mi = Int(parts[1]), let pa = Int(parts[2]),
              ma >= 0, mi >= 0, pa >= 0 else { return nil }
        major = ma; minor = mi; patch = pa
    }
    public init(major: Int, minor: Int, patch: Int) { self.major = major; self.minor = minor; self.patch = patch }
    public static func < (l: Semver, r: Semver) -> Bool {
        (l.major, l.minor, l.patch) < (r.major, r.minor, r.patch)
    }
    public var description: String { "\(major).\(minor).\(patch)" }
}
```

- [ ] **Step 3: Implement `UpdateFeed.swift`** — `fetchLatest()` GETs the latest-release API with `Accept: application/vnd.github+json` and `User-Agent: ResourceOrchestrator`; decodes `tag_name` and `assets`; prefers `latest.json` asset (decode `version`, `url`, `sha256`, `size`); falls back to tag version + first `.dmg` asset (sha256 empty -> reject in installer). Returns nil when `Semver(tag)` is nil (pre-release) or remote ≤ current (checked by scheduler).

- [ ] **Step 4: Implement `UpdateInstaller.swift`** — pure helpers + verifier + installer:
  - `sha256` with `CryptoKit.SHA256` streaming file.
  - `parseMountPoint(plist:)` regex over `<key>mount-point</key>` picking first non-empty string (port of `parseMountPoint` from `dhdtech.io-desktop-app/src/main/app-updater.ts`).
  - `bundleRootFromExecutablePath`: last `.app` segment, require `Contents/MacOS/<exe>` directly beneath.
  - Install sequence: guard not translocated, target parent writable, target is directory; attach `hdiutil attach -nobrowse -readonly -plist`; parse mount point; require exactly one `.app`; `codesign --verify --deep --strict <app>`; compare `codesign -dv --verbose=4` TeamIdentifier against running app's TeamIdentifier (`SecCodeCopySigningInformation` or parse output `TeamIdentifier=`); compare `CFBundleIdentifier` via plist parse; write helper script to temp with mode 0700 using `O_CREAT|O_EXCL` (no overwrite); spawn detached `/bin/sh` with `Process` env vars `UPDATE_WAIT_PID`, `UPDATE_SOURCE_APP`, `UPDATE_TARGET_APP`, `UPDATE_MOUNT_POINT`; return success so app can terminate.
  - `UpdateHelper.script` = the POSIX script from `app-updater.ts` (`helperScript()` lines 125–170 of that file — wait bounded loop 0.2s × up to 3000, `ditto` to `<target>.updating`, `rm -rf` target, `mv` staging, `hdiutil detach`, `open` target; on copy failure remove staging, detach, reopen old app, exit 1).
  - Any failure: detach and return `.failure(reason)`.

- [ ] **Step 5: Implement `UpdateScheduler.swift`** — on `start()`: Timer fires after 30 s, then every 6 h; skips if an update already in progress; calls `fetchLatest()`; if `Semver` remote > current and `latest.json` valid, download DMG to temp via `URLSession.download`, verify `sha256`, call `installer.install`, on `.success` call `onReadyToQuit()` (which does `NSApp.terminate(nil)`); on failure log and retry next cycle. Ignore HTTP errors silently (retry next cycle). Test seam: injectable clock/fetcher/installer closures.

- [ ] **Step 6: Run tests (`--filter SemverTests`, `--filter UpdateInstallerTests`) → PASS; wire scheduler into `AppModel.start()`; commit**

```bash
git add -A && git commit -m "feat: silent GitHub Releases auto-updater with fail-closed verification"
```

---

### Task 11: Release CI, public repo creation, first release

**Files:**
- Create: `.github/workflows/release.yml`, `scripts/release-notes.md`
- Modify: `README.md` (badges/install link)

**Interfaces:**
- Consumes: `scripts/package.sh`, `VERSION`, secrets (`APPLE_CERTIFICATE_P12`, `APPLE_CERTIFICATE_PASSWORD`, `APPLE_TEAM_ID`, `APPLE_ID`, `APPLE_APP_PASSWORD`), `GITHUB_TOKEN`.
- Produces: signed, notarized DMG + `latest.json` attached to GitHub Release `v<version>` on every push to `main`.

- [ ] **Step 1: Write `.github/workflows/release.yml`** (mirror `dhdtech.io-desktop-app/.github/workflows/release.yml` adapted to Swift):
  - `on: push: branches: [main]` + `workflow_dispatch`; `permissions: contents: write`; `concurrency: group release-main, cancel-in-progress: false`; `runs-on: macos-latest`.
  - Step "Compute and stamp release version": exact version algorithm — newest `v*` tag sorted `sort -V`; `TAG_NEXT = tag + 1 patch` (or `VERSION` + 1 patch when no tag); `VERSION = max(VERSION file, TAG_NEXT)` with `printf '%s\n%s\n' | sort -V | tail -1`; if `refs/tags/v$VERSION` exists, bump one more patch; write `$VERSION` to `VERSION` and to `GITHUB_OUTPUT`.
  - Step "Import Developer ID certificate": same script as existing repo (base64 decode `APPLE_CERTIFICATE_P12`, create temp keychain, import with `-T /usr/bin/codesign -T /usr/bin/productsign`, `set-key-partition-list`, list identities).
  - Step "Build app": `./scripts/package.sh "$VERSION" build` with `CODESIGN_IDENTITY="Developer ID Application"` — extend `package.sh` to accept `CODESIGN_IDENTITY`/`DEVELOPMENT_TEAM` env and sign with `--options runtime --timestamp --entitlements` (no sandbox entitlement); then sign bundled app inner-to-outer or `codesign --force --deep --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$APP"`.
  - Step "Create DMG": `hdiutil create -volname "Resource Orchestrator" -srcfolder staging -ov -format UDZO "dist/ResourceOrchestrator-$VERSION-arm64.dmg"`; compute SHA-256 and size (`shasum -a 256`, `stat -f%z`).
  - Step "Notarize DMG" + "Staple": `xcrun notarytool submit "$DMG" --apple-id "$APPLE_ID" --password "$APPLE_APP_PASSWORD" --team-id "$APPLE_TEAM_ID" --wait`; `xcrun stapler staple` + `validate`.
  - Step "Write latest.json": `{ "version": "$VERSION", "tag": "v$VERSION", "url": "https://github.com/$GITHUB_REPOSITORY/releases/download/v$VERSION/ResourceOrchestrator-$VERSION-arm64.dmg", "sha256": "$SHA256", "size": $SIZE, "releasedAt": "$RELEASED_AT", "minOS": "13.0" }`.
  - Step "Create GitHub Release": skip if tag exists; `gh release create "v$VERSION" "$DMG" latest.json --title "Resource Orchestrator v$VERSION" --notes-file scripts/release-notes.md --target main --repo "$GITHUB_REPOSITORY"`.
  - Step "Cleanup keychain" `if: always()`.

- [ ] **Step 2: Create public repo and push initial commit — ONLY after user confirms**

```bash
gh repo create dhdtech/mac-resource-orchestrator --public --source . --remote origin --push
```
Confirm before running (pushing publishes CI output). Then set the 5 secrets from values exported by the user (never commit them):

```bash
gh secret set APPLE_CERTIFICATE_P12 --repo dhdtech/mac-resource-orchestrator < cert.b64
gh secret set APPLE_CERTIFICATE_PASSWORD --repo dhdtech/mac-resource-orchestrator
gh secret set APPLE_TEAM_ID --repo dhdtech/mac-resource-orchestrator
gh secret set APPLE_ID --repo dhdtech/mac-resource-orchestrator
gh secret set APPLE_APP_PASSWORD --repo dhdtech/mac-resource-orchestrator
```

- [ ] **Step 3: Verify first release**: push to `main` → workflow green → `gh release view --repo dhdtech/mac-resource-orchestrator` shows DMG + `latest.json`; download DMG, mount, verify `spctl -a -vv` accepts app and version equals `v$VERSION`.

- [ ] **Step 4: Commit CI files (if not already pushed) and confirm.**

---

### Task 12: End-to-end verification

**Files:** none (verification only; fix findings in the owning task and commit).

- [ ] **Step 1: Automated tests** — `swift test` all green.
- [ ] **Step 2: App on real machine** — install release DMG into `/Applications`, launch:
  - Menu bar template icon tints correctly in light + dark; popover matches `mockups/direction-b-lens.html`; zero overflow (long names ellipsize; `100%`, `12.8GB`, 3-digit counts fit).
  - Sort CPU/Memory reorders groups and children; expand/collapse; "Show N more".
  - Kill a test process (`sleep 300`): SIGTERM → gone; unkillable test (traps TERM) → killed after 2 s. Freeze/resume works and shows frozen state.
  - Protected processes (PID 1, other-user) cannot be acted on.
  - Rules screen matches `mockups/settings-lens.html`; reorder via drag and ▲▼; order persists; first-match-wins verified with two overlapping test rules; sustained timer resets on dip; setting a low-threshold test rule fires Freeze and notification.
  - General: launch at login registers/unregisters; menu bar readout switch works; sample interval change applies.
- [ ] **Step 3: Update flow** — bump `VERSION` (e.g. `0.1.1` or `1.2.0`), push to `main`, let CI release; on the installed previous version confirm the app detects the release within a launch check, downloads, verifies, swaps, relaunches at the new version — including a multi-level jump test (install v0.1.0 locally, release v1.2.0, verify one-shot upgrade).
- [ ] **Step 4: Final commit + report.**

```bash
git add -A && git commit -m "docs: verification notes" || true
```
