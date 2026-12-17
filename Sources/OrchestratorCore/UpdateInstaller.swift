import Foundation
import CryptoKit
import Darwin

public struct UpdateError: Error, Equatable, CustomStringConvertible {
    public let reason: String

    public init(_ reason: String) {
        self.reason = reason
    }

    public var description: String { reason }
}

public enum UpdateVerifier {
    /// `/Applications/X.app/Contents/MacOS/X` → `/Applications/X.app`; anything else → nil.
    public static func bundleRootFromExecutablePath(_ path: String) -> String? {
        guard path.hasPrefix("/") else { return nil }
        let segs = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard let appIndex = segs.lastIndex(where: { $0.hasSuffix(".app") }), appIndex > 0 else { return nil }
        // The executable must sit DIRECTLY under Contents/MacOS — never deeper, never elsewhere.
        guard segs.count == appIndex + 4 else { return nil }
        guard segs[appIndex + 1] == "Contents",
              segs[appIndex + 2] == "MacOS",
              !segs[appIndex + 3].isEmpty else { return nil }
        return segs[0...appIndex].joined(separator: "/")
    }

    /// A mount point out of `hdiutil attach -plist`. The first NON-EMPTY one wins: a license
    /// image can carry an empty `<string/>` and the data volume is the one with a path.
    public static func parseMountPoint(plist: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: "<key>mount-point</key>\\s*<(?:string>([^<]*)</string|string\\s*\\/)>"
        ) else { return nil }
        let ns = plist as NSString
        let matches = regex.matches(in: plist, range: NSRange(location: 0, length: ns.length))
        for match in matches {
            let range = match.range(at: 1)
            guard range.location != NSNotFound else { continue }
            let decoded = decodeXml(ns.substring(with: range))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !decoded.isEmpty { return decoded }
        }
        return nil
    }

    /// The whole-disk device (`/dev/diskN`) an attach created, for detaching an image that
    /// produced no mount point. Nil when the plist carries none.
    public static func parseAttachedDevice(plist: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: "<key>dev-entry</key>\\s*<string>([^<]*)</string>"
        ) else { return nil }
        let ns = plist as NSString
        for match in regex.matches(in: plist, range: NSRange(location: 0, length: ns.length)) {
            let range = match.range(at: 1)
            guard range.location != NSNotFound else { continue }
            let device = decodeXml(ns.substring(with: range))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if device.range(of: "^/dev/disk[0-9]+$", options: .regularExpression) != nil {
                return device
            }
        }
        return nil
    }

    public static func sha256(ofFileAt url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 1024 * 1024) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    public static func isNewer(current: Semver, remote: Semver) -> Bool {
        current < remote
    }

    /// Parses `TeamIdentifier=...` out of `codesign -dv --verbose=4` output. An absent,
    /// empty or `not set` value is nil: an ad-hoc signed app has no team to pin against.
    public static func teamIdentifier(fromCodesignOutput output: String) -> String? {
        for line in output.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("TeamIdentifier=") else { continue }
            let value = String(trimmed.dropFirst("TeamIdentifier=".count))
                .trimmingCharacters(in: .whitespaces)
            if value.isEmpty || value == "not set" { return nil }
            return value
        }
        return nil
    }

    public static func bundleIdentifier(atAppRoot root: String) -> String? {
        let infoPath = root + "/Contents/Info.plist"
        guard let data = FileManager.default.contents(atPath: infoPath),
              let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = object as? [String: Any],
              let identifier = dict["CFBundleIdentifier"] as? String,
              !identifier.isEmpty else { return nil }
        return identifier
    }

    static func decodeXml(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "&(lt|gt|amp|quot|apos|#x?[0-9a-fA-F]+);") else {
            return text
        }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return text }
        var result = ""
        var cursor = 0
        for match in matches {
            let range = match.range
            if range.location > cursor {
                result += ns.substring(with: NSRange(location: cursor, length: range.location - cursor))
            }
            let entity = ns.substring(with: match.range(at: 1))
            switch entity {
            case "lt": result += "<"
            case "gt": result += ">"
            case "amp": result += "&"
            case "quot": result += "\""
            case "apos": result += "'"
            default:
                let body = entity.dropFirst()
                let code: UInt32?
                if body.hasPrefix("x") || body.hasPrefix("X") {
                    code = UInt32(body.dropFirst(), radix: 16)
                } else {
                    code = UInt32(body, radix: 10)
                }
                if let code, let scalar = Unicode.Scalar(code) {
                    result.unicodeScalars.append(scalar)
                } else {
                    result += ns.substring(with: range)
                }
            }
            cursor = range.location + range.length
        }
        if cursor < ns.length {
            result += ns.substring(with: NSRange(location: cursor, length: ns.length - cursor))
        }
        return result
    }
}

public enum UpdateHelper {
    /// The helper's source. NOTHING is interpolated into it: every path arrives through the
    /// environment, so a bundle or DMG whose name carries spaces, quotes or `$(…)` is still
    /// just a string. The copy goes to a staging path first, so a failed copy leaves the
    /// installed app untouched instead of deleting it.
    public static let script: String = [
        "#!/bin/sh",
        "# Generated by the app updater. Paths arrive only through the environment.",
        "set -u",
        "",
        "[ -n \"${UPDATE_WAIT_PID:-}\" ] || exit 1",
        "[ -n \"${UPDATE_SOURCE_APP:-}\" ] || exit 1",
        "[ -n \"${UPDATE_TARGET_APP:-}\" ] || exit 1",
        "[ -n \"${UPDATE_MOUNT_POINT:-}\" ] || exit 1",
        "",
        "# Only ever replace something that is itself an .app bundle.",
        "case \"$UPDATE_TARGET_APP\" in",
        "  *.app) ;;",
        "  *) exit 1 ;;",
        "esac",
        "",
        "# Wait for the app to exit: its bundle cannot be replaced while it is executing.",
        "# Bounded, so a quit that never happens leaves the old app alone instead of copying",
        "# under a live process.",
        "WAITED=0",
        "while /bin/kill -0 \"$UPDATE_WAIT_PID\" 2>/dev/null; do",
        "  /bin/sleep 0.2",
        "  WAITED=$((WAITED + 1))",
        "  if [ \"$WAITED\" -ge 3000 ]; then",
        "    /usr/bin/hdiutil detach \"$UPDATE_MOUNT_POINT\" -force >/dev/null 2>&1 || true",
        "    exit 1",
        "  fi",
        "done",
        "",
        "STAGING=\"${UPDATE_TARGET_APP}.updating\"",
        "/bin/rm -rf \"$STAGING\"",
        "if /usr/bin/ditto \"$UPDATE_SOURCE_APP\" \"$STAGING\"; then",
        "  /bin/rm -rf \"$UPDATE_TARGET_APP\"",
        "  /bin/mv \"$STAGING\" \"$UPDATE_TARGET_APP\"",
        "  /usr/bin/hdiutil detach \"$UPDATE_MOUNT_POINT\" -force >/dev/null 2>&1 || true",
        "  /usr/bin/open \"$UPDATE_TARGET_APP\"",
        "else",
        "  /bin/rm -rf \"$STAGING\"",
        "  /usr/bin/hdiutil detach \"$UPDATE_MOUNT_POINT\" -force >/dev/null 2>&1 || true",
        "  # The copy failed: reopen the OLD app rather than leave the user with nothing.",
        "  [ -d \"$UPDATE_TARGET_APP\" ] && /usr/bin/open \"$UPDATE_TARGET_APP\"",
        "  exit 1",
        "fi"
    ].joined(separator: "\n") + "\n"

    public static func env(pid: Int32, sourceApp: String, targetApp: String, mountPoint: String) -> [String: String] {
        [
            "UPDATE_WAIT_PID": String(pid),
            "UPDATE_SOURCE_APP": sourceApp,
            "UPDATE_TARGET_APP": targetApp,
            "UPDATE_MOUNT_POINT": mountPoint
        ]
    }
}

public struct UpdateInstaller {
    public struct CommandResult: Equatable {
        public let code: Int32
        public let stdout: String
        public let stderr: String

        public init(code: Int32, stdout: String, stderr: String) {
            self.code = code
            self.stdout = stdout
            self.stderr = stderr
        }
    }

    public typealias Runner = (_ path: String, _ args: [String]) async -> CommandResult
    public typealias ScriptWriter = (_ path: String, _ body: String) throws -> Void
    public typealias Spawner = (_ path: String, _ args: [String], _ env: [String: String]) throws -> Void

    private let executablePath: String
    private let appBundlePath: String
    private let tmpDir: String
    private let run: Runner
    private let writeScript: ScriptWriter
    private let spawnDetached: Spawner
    private let log: (String) -> Void

    public init(
        executablePath: String = Bundle.main.executablePath ?? CommandLine.arguments.first ?? "",
        appBundlePath: String = Bundle.main.bundlePath,
        tmpDir: String = NSTemporaryDirectory(),
        run: @escaping Runner = UpdateInstaller.runCommand,
        writeScript: @escaping ScriptWriter = UpdateInstaller.writeScriptExclusive,
        spawnDetached: @escaping Spawner = UpdateInstaller.spawnDetachedProcess,
        log: @escaping (String) -> Void = { _ in }
    ) {
        self.executablePath = executablePath
        self.appBundlePath = appBundlePath
        self.tmpDir = tmpDir
        self.run = run
        self.writeScript = writeScript
        self.spawnDetached = spawnDetached
        self.log = log
    }

    public func install(dmgPath: URL, expectedSHA256: String, version: String) async -> Result<Void, UpdateError> {
        func failure(_ reason: String) -> Result<Void, UpdateError> {
            log("update v\(version): self-install blocked — \(reason)")
            return .failure(UpdateError(reason))
        }

        // 1. Which bundle are we running, and is this process the one that owns it?
        guard let target = UpdateVerifier.bundleRootFromExecutablePath(executablePath) else {
            return failure("not-an-app-bundle: \(executablePath)")
        }
        guard appBundlePath.hasSuffix(".app"), appBundlePath == target else {
            return failure("bundle-mismatch: process=\(appBundlePath) exe=\(target)")
        }
        // macOS runs a quarantined app from a read-only translocated copy; replacing that copy
        // is not an install and would be thrown away by the next launch.
        if target.contains("AppTranslocation") {
            return failure("bundle-translocated: \(target)")
        }

        // 2. The target must be a real bundle in a directory we may write to.
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: target, isDirectory: &isDirectory) else {
            return failure("target-missing: \(target)")
        }
        guard isDirectory.boolValue else { return failure("target-not-a-directory: \(target)") }
        let parent = (target as NSString).deletingLastPathComponent
        guard access(parent, W_OK) == 0 else { return failure("target-not-writable: \(parent)") }

        // 3. The downloaded image must hash to the checksum the feed published.
        let expected = expectedSHA256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !expected.isEmpty else { return failure("sha256-missing") }
        let actual: String
        do {
            actual = try UpdateVerifier.sha256(ofFileAt: dmgPath)
        } catch {
            return failure("dmg-unreadable: \(error.localizedDescription)")
        }
        guard actual == expected else {
            return failure("sha256-mismatch: expected=\(expected) actual=\(actual)")
        }

        // 4. Attach the image read-only, and get the mount point from the plist.
        log("update v\(version): attaching \(dmgPath.path)")
        let attach = await run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-plist", dmgPath.path])
        guard attach.code == 0 else {
            return failure("attach-failed: \(firstLine(attach.stderr.isEmpty ? attach.stdout : attach.stderr))")
        }
        guard let mountPoint = UpdateVerifier.parseMountPoint(plist: attach.stdout) else {
            // No mount point still means a device may be attached (a licence image does this).
            // Detach it; leaving an image attached is a leak the next tick would stack on.
            if let device = UpdateVerifier.parseAttachedDevice(plist: attach.stdout) {
                let refused = await run("/usr/bin/hdiutil", ["detach", device, "-force"])
                if refused.code != 0 {
                    log("update v\(version): detach \(device) failed — \(firstLine(refused.stderr))")
                }
            }
            return failure("mount-point-missing")
        }
        func detach() async {
            let result = await run("/usr/bin/hdiutil", ["detach", mountPoint, "-force"])
            if result.code != 0 {
                log("update v\(version): detach failed — \(firstLine(result.stderr))")
            }
        }

        // 5. Exactly one .app inside the image, or we do not know what we would install.
        let entries: [String]
        do {
            entries = try FileManager.default.contentsOfDirectory(atPath: mountPoint)
        } catch {
            await detach()
            return failure("mount-unreadable: \(mountPoint) (\(error.localizedDescription))")
        }
        let candidates = entries.filter { $0.hasSuffix(".app") }
        guard candidates.count == 1 else {
            await detach()
            return failure("app-count-mismatch: \(candidates.count) .app entries in \(mountPoint)")
        }
        let sourceApp = (mountPoint as NSString).appendingPathComponent(candidates[0])

        // 6. Verify BEFORE anything is swapped. A failed check detaches and installs nothing.
        log("update v\(version): verifying \(sourceApp)")
        let verify = await run("/usr/bin/codesign", ["--verify", "--deep", "--strict", sourceApp])
        guard verify.code == 0 else {
            await detach()
            return failure("codesign-verify-failed: \(firstLine(verify.stderr.isEmpty ? verify.stdout : verify.stderr))")
        }
        let runningTeam = await teamIdentifier(ofApp: target)
        let candidateTeam = await teamIdentifier(ofApp: sourceApp)
        if let rt = runningTeam {
            guard let ct = candidateTeam else {
                await detach()
                return failure("team-id-unreadable: running=\(rt) candidate=(none)")
            }
            guard rt == ct else {
                await detach()
                return failure("team-id-mismatch: running=\(rt) candidate=\(ct)")
            }
        } else {
            log("update v\(version): running app is ad-hoc signed; skipping team-id match")
        }
        let runningID = UpdateVerifier.bundleIdentifier(atAppRoot: target)
        let candidateID = UpdateVerifier.bundleIdentifier(atAppRoot: sourceApp)
        guard let ri = runningID, let ci = candidateID else {
            await detach()
            return failure("bundle-id-unreadable: running=\(runningID ?? "(none)") candidate=\(candidateID ?? "(none)")")
        }
        guard ri == ci else {
            await detach()
            return failure("bundle-id-mismatch: running=\(ri) candidate=\(ci)")
        }

        // 7. Hand the swap to the detached helper; the caller quits after this returns.
        let stamp = Int(Date().timeIntervalSince1970 * 1000)
        let scriptPath = (tmpDir as NSString).appendingPathComponent("app-update-\(getpid())-\(stamp).sh")
        let helperEnv = UpdateHelper.env(pid: getpid(), sourceApp: sourceApp, targetApp: target, mountPoint: mountPoint)
        do {
            try writeScript(scriptPath, UpdateHelper.script)
            var env = ProcessInfo.processInfo.environment
            for (key, value) in helperEnv { env[key] = value }
            try spawnDetached("/bin/sh", [scriptPath], env)
        } catch {
            await detach()
            return failure("helper-spawn-failed: \(error.localizedDescription)")
        }
        log("update v\(version): helper spawned, waiting for pid \(getpid()) to exit")
        return .success(())
    }

    private func teamIdentifier(ofApp app: String) async -> String? {
        let result = await run("/usr/bin/codesign", ["-dv", "--verbose=4", app])
        return UpdateVerifier.teamIdentifier(fromCodesignOutput: result.stderr + "\n" + result.stdout)
    }

    private func firstLine(_ text: String) -> String {
        for line in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { return trimmed }
        }
        return ""
    }

    public static func runCommand(_ path: String, _ args: [String]) async -> CommandResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: path)
                process.arguments = args
                process.standardInput = FileHandle.nullDevice
                let outPipe = Pipe()
                let errPipe = Pipe()
                process.standardOutput = outPipe
                process.standardError = errPipe
                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: CommandResult(code: 1, stdout: "", stderr: error.localizedDescription))
                    return
                }
                let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                continuation.resume(returning: CommandResult(
                    code: process.terminationStatus,
                    stdout: String(decoding: outData, as: UTF8.self),
                    stderr: String(decoding: errData, as: UTF8.self)
                ))
            }
        }
    }

    public static func writeScriptExclusive(_ path: String, _ body: String) throws {
        // O_CREAT | O_EXCL — fail if the path already exists, so a file (or symlink) planted at
        // the predictable name cannot be written through.
        let fd = open(path, O_WRONLY | O_CREAT | O_EXCL, 0o700)
        guard fd >= 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        var writeError: Int32 = 0
        let data = Data(body.utf8)
        data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            var offset = 0
            while offset < raw.count {
                let n = write(fd, base.advanced(by: offset), raw.count - offset)
                if n < 0 {
                    if errno == EINTR { continue }
                    writeError = errno
                    break
                }
                offset += n
            }
        }
        _ = fchmod(fd, 0o700)
        close(fd)
        if writeError != 0 {
            throw POSIXError(POSIXErrorCode(rawValue: writeError) ?? .EIO)
        }
    }

    public static func spawnDetachedProcess(_ path: String, _ args: [String], _ env: [String: String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        process.environment = env
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }
}
