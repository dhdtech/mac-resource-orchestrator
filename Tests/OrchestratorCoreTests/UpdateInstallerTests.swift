import Foundation
import Testing
@testable import OrchestratorCore

@Test func helperEnvCarriesAllFourPaths() {
    let env = UpdateHelper.env(
        pid: 4242,
        sourceApp: "/Volumes/Update/Resource Orchestrator.app",
        targetApp: "/Applications/Resource Orchestrator.app",
        mountPoint: "/Volumes/Update"
    )
    #expect(env == [
        "UPDATE_WAIT_PID": "4242",
        "UPDATE_SOURCE_APP": "/Volumes/Update/Resource Orchestrator.app",
        "UPDATE_TARGET_APP": "/Applications/Resource Orchestrator.app",
        "UPDATE_MOUNT_POINT": "/Volumes/Update"
    ])
}

@Test func helperScriptIsPosixAndReadsPathsFromEnvOnly() {
    let script = UpdateHelper.script
    #expect(script.hasPrefix("#!/bin/sh\n"))
    #expect(script.hasSuffix("\n"))
    #expect(script.contains("set -u"))
    #expect(script.contains("${UPDATE_WAIT_PID:-}"))
    #expect(script.contains("${UPDATE_SOURCE_APP:-}"))
    #expect(script.contains("${UPDATE_TARGET_APP:-}"))
    #expect(script.contains("${UPDATE_MOUNT_POINT:-}"))
    #expect(script.contains("*.app) ;;"))
    #expect(script.contains("/bin/sleep 0.2"))
    #expect(script.contains("-ge 3000"))
    #expect(script.contains("STAGING=\"${UPDATE_TARGET_APP}.updating\""))
    #expect(script.contains("/usr/bin/ditto \"$UPDATE_SOURCE_APP\" \"$STAGING\""))
    #expect(script.contains("/bin/rm -rf \"$UPDATE_TARGET_APP\""))
    #expect(script.contains("/bin/mv \"$STAGING\" \"$UPDATE_TARGET_APP\""))
    #expect(script.contains("/usr/bin/hdiutil detach \"$UPDATE_MOUNT_POINT\" -force"))
    #expect(script.contains("/usr/bin/open \"$UPDATE_TARGET_APP\""))
    #expect(script.contains("[ -d \"$UPDATE_TARGET_APP\" ] && /usr/bin/open \"$UPDATE_TARGET_APP\""))
    #expect(script.contains("exit 1"))
}

@Test func sha256HashesFileContents() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("orch-sha-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let hello = dir.appendingPathComponent("hello.txt")
    try Data("hello".utf8).write(to: hello)
    let hash = try UpdateVerifier.sha256(ofFileAt: hello)
    #expect(hash == "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824")

    let empty = dir.appendingPathComponent("empty.txt")
    try Data().write(to: empty)
    let emptyHash = try UpdateVerifier.sha256(ofFileAt: empty)
    #expect(emptyHash == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
}

@Test func writeScriptExclusiveCreates0700AndRefusesOverwrite() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("orch-script-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let path = dir.appendingPathComponent("helper.sh").path
    try UpdateInstaller.writeScriptExclusive(path, "first")
    let attrs = try FileManager.default.attributesOfItem(atPath: path)
    let permissions = (attrs[.posixPermissions] as? NSNumber)?.intValue
    #expect(permissions == 0o700)
    let content = try String(contentsOfFile: path, encoding: .utf8)
    #expect(content == "first")

    var threw = false
    do {
        try UpdateInstaller.writeScriptExclusive(path, "second")
    } catch {
        threw = true
    }
    #expect(threw)
    let unchanged = try String(contentsOfFile: path, encoding: .utf8)
    #expect(unchanged == "first")
}

@Test func teamIdentifierParsesCodesignOutput() {
    let output = """
    Executable=/Applications/X.app/Contents/MacOS/X
    Identifier=io.dhdtech.mac-resource-orchestrator
    Format=app bundle with Mach-O thin (arm64)
    TeamIdentifier=ABCDE12345
    """
    #expect(UpdateVerifier.teamIdentifier(fromCodesignOutput: output) == "ABCDE12345")
    #expect(UpdateVerifier.teamIdentifier(fromCodesignOutput: "TeamIdentifier=not set\n") == nil)
    #expect(UpdateVerifier.teamIdentifier(fromCodesignOutput: "TeamIdentifier=\n") == nil)
    #expect(UpdateVerifier.teamIdentifier(fromCodesignOutput: "") == nil)
}

private func makeFakeApp(root: URL, bundleID: String) throws {
    let contents = root.appendingPathComponent("Contents")
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    let plist: [String: Any] = ["CFBundleIdentifier": bundleID]
    let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    try data.write(to: contents.appendingPathComponent("Info.plist"))
}

private func runInstall(
    runningTeam: String?,
    candidateTeam: String?
) async throws -> Result<Void, UpdateError> {
    let fm = FileManager.default
    let base = fm.temporaryDirectory.appendingPathComponent("orch-install-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: base) }
    try fm.createDirectory(at: base, withIntermediateDirectories: true)

    let targetApp = base.appendingPathComponent("Target.app")
    let mountPoint = base.appendingPathComponent("Volumes/Update")
    let sourceApp = mountPoint.appendingPathComponent("Candidate.app")
    try makeFakeApp(root: targetApp, bundleID: "io.example.app")
    try makeFakeApp(root: sourceApp, bundleID: "io.example.app")

    let dmg = base.appendingPathComponent("update.dmg")
    try Data("dmg".utf8).write(to: dmg)
    let sha = try UpdateVerifier.sha256(ofFileAt: dmg)

    let mountPlist = "<key>mount-point</key><string>\(mountPoint.path)</string>"
    let appPath = targetApp.path
    let sourcePath = sourceApp.path

    let result = await UpdateInstaller(
        executablePath: appPath + "/Contents/MacOS/X",
        appBundlePath: appPath,
        tmpDir: base.path,
        run: { path, args in
            switch (path, args.first) {
            case ("/usr/bin/hdiutil", "attach"):
                return .init(code: 0, stdout: mountPlist, stderr: "")
            case ("/usr/bin/hdiutil", "detach"):
                return .init(code: 0, stdout: "", stderr: "")
            case ("/usr/bin/codesign", "--verify"):
                return .init(code: 0, stdout: "", stderr: "")
            case ("/usr/bin/codesign", "-dv"):
                let app = args.last ?? ""
                let team = app == appPath ? runningTeam : (app == sourcePath ? candidateTeam : nil)
                return .init(code: 0, stdout: "", stderr: "TeamIdentifier=\(team ?? "not set")\n")
            default:
                return .init(code: 1, stdout: "", stderr: "unexpected command \(path) \(args)")
            }
        },
        writeScript: { _, _ in },
        spawnDetached: { _, _, _ in }
    ).install(dmgPath: dmg, expectedSHA256: sha, version: "9.9.9")
    return result
}

@Test func adHocRunningAppAllowsDeveloperIDCandidate() async throws {
    let result = try await runInstall(runningTeam: nil, candidateTeam: "ABCDE12345")
    if case .failure(let error) = result {
        Issue.record("expected success, got \(error.reason)")
    }
}

@Test func developerIDRunningAppRejectsMismatchedCandidateTeam() async throws {
    let result = try await runInstall(runningTeam: "ABCDE12345", candidateTeam: "ZZZZZ99999")
    guard case .failure(let error) = result else {
        Issue.record("expected failure")
        return
    }
    #expect(error.reason.hasPrefix("team-id-mismatch:"))
}

@Test func bundleIdentifierReadsInfoPlistAtAppRoot() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("orch-plist-\(UUID().uuidString)")
    let contents = dir.appendingPathComponent("X.app/Contents")
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let plist: [String: Any] = ["CFBundleIdentifier": "io.dhdtech.mac-resource-orchestrator"]
    let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    try data.write(to: contents.appendingPathComponent("Info.plist"))

    let root = dir.appendingPathComponent("X.app").path
    #expect(UpdateVerifier.bundleIdentifier(atAppRoot: root) == "io.dhdtech.mac-resource-orchestrator")
    #expect(UpdateVerifier.bundleIdentifier(atAppRoot: dir.appendingPathComponent("Missing.app").path) == nil)
}
