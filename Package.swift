// swift-tools-version: 5.9
import Foundation
import PackageDescription

// Command Line Tools ships Swift Testing but not XCTest. When running on a
// CLT-only toolchain, point the test target at the CLT Testing framework so
// tests compile. Use ./scripts/test.sh to execute them (it also supplies -F to
// SwiftPM's generated test runner, which plain `swift test` does not do).
let cltRoot = "/Library/Developer/CommandLineTools"
let cltFrameworks = "\(cltRoot)/Library/Developer/Frameworks"
let cltInterop = "\(cltRoot)/Library/Developer/usr/lib"
let cltOnly = FileManager.default.fileExists(atPath: "\(cltFrameworks)/Testing.framework")
    && !FileManager.default.fileExists(atPath: "\(cltRoot)/Platforms")

let testSwiftSettings: [SwiftSetting] = cltOnly
    ? [.unsafeFlags(["-F", cltFrameworks])]
    : []
let testLinkerSettings: [LinkerSetting] = cltOnly
    ? [.unsafeFlags([
        "-F", cltFrameworks,
        "-Xlinker", "-rpath", "-Xlinker", cltFrameworks,
        "-Xlinker", "-rpath", "-Xlinker", cltInterop,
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
