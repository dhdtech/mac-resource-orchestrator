// swift-tools-version: 5.9
import Foundation
import PackageDescription

// Command Line Tools ships Swift Testing but not XCTest. When XCTest is absent
// and the CLT Testing framework is present, point the test target at it so
// `swift test` works without extra command-line flags.
let cltFrameworks = "/Library/Developer/CommandLineTools/Library/Developer/Frameworks"
let cltInterop = "/Library/Developer/CommandLineTools/Library/Developer/usr/lib"
let needsCLTTesting = FileManager.default.fileExists(atPath: "\(cltFrameworks)/Testing.framework")
    && !FileManager.default.fileExists(atPath: "\(cltFrameworks)/XCTest.framework")
    && !FileManager.default.fileExists(atPath: "/Applications/Xcode.app")

let testSwiftSettings: [SwiftSetting] = needsCLTTesting
    ? [.unsafeFlags(["-F", cltFrameworks])]
    : []
let testLinkerSettings: [LinkerSetting] = needsCLTTesting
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
