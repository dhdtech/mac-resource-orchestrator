// swift-tools-version: 5.9
import Foundation
import PackageDescription

// Command Line Tools ships Swift Testing but not XCTest. Detect the active
// developer directory the same way scripts/test.sh does (DEVELOPER_DIR, then
// xcode-select -p). On a standalone-CLT toolchain point the test target at the
// CLT Testing framework so tests compile; use ./scripts/test.sh to execute
// them (it also supplies -F to SwiftPM's generated test runner, which plain
// `swift test` does not do).
func activeDeveloperDir() -> String {
    if let override = ProcessInfo.processInfo.environment["DEVELOPER_DIR"], !override.isEmpty {
        return override
    }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/xcode-select")
    process.arguments = ["-p"]
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    do {
        try process.run()
        process.waitUntilExit()
    } catch {
        return ""
    }
    guard process.terminationStatus == 0,
          let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)
    else { return "" }
    return output.trimmingCharacters(in: .whitespacesAndNewlines)
}

let developerDir = activeDeveloperDir()
let testingFrameworks = "\(developerDir)/Library/Developer/Frameworks"
let testingInterop = "\(developerDir)/Library/Developer/usr/lib"
let cltOnly = !developerDir.isEmpty
    && FileManager.default.fileExists(atPath: "\(testingFrameworks)/Testing.framework")
    && !FileManager.default.fileExists(atPath: "\(developerDir)/Platforms")

let testSwiftSettings: [SwiftSetting] = cltOnly
    ? [.unsafeFlags(["-F", testingFrameworks])]
    : []
let testLinkerSettings: [LinkerSetting] = cltOnly
    ? [.unsafeFlags([
        "-F", testingFrameworks,
        "-Xlinker", "-rpath", "-Xlinker", testingFrameworks,
        "-Xlinker", "-rpath", "-Xlinker", testingInterop,
        "-Xlinker", "-w"
    ])]
    : []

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
            path: "Tests/OrchestratorCoreTests",
            swiftSettings: testSwiftSettings,
            linkerSettings: testLinkerSettings
        )
    ]
)
