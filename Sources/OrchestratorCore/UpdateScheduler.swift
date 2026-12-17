import Foundation

public enum UpdateCheckState: Equatable, Sendable {
    case idle
    case checking
    case upToDate
    case installing
    case failed
}

public final class UpdateScheduler {
    public typealias Fetcher = () async throws -> ReleaseInfo?
    public typealias Downloader = (_ url: URL) async throws -> URL
    public typealias Installer = (_ dmgPath: URL, _ expectedSHA256: String, _ version: String) async -> Result<Void, UpdateError>

    private let appVersion: Semver
    private let onReadyToQuit: () -> Void
    private let initialDelay: TimeInterval
    private let interval: TimeInterval
    private let fetcher: Fetcher
    private let downloader: Downloader
    private let installer: Installer
    private let log: (String) -> Void
    private let now: () -> Date
    private var timer: Timer?
    private let lock = NSLock()
    private var checking = false

    /// Called whenever a check changes phase. May arrive off the main thread.
    public var onStateChange: ((UpdateCheckState) -> Void)?
    /// Called once when a check attempt finishes, with the timestamp it completed.
    public var onCheckFinished: ((Date) -> Void)?

    public init(
        appVersion: Semver,
        onReadyToQuit: @escaping () -> Void,
        feed: UpdateFeed = UpdateFeed(),
        initialDelay: TimeInterval = 30,
        interval: TimeInterval = 6 * 60 * 60,
        fetcher: Fetcher? = nil,
        downloader: Downloader? = nil,
        installer: Installer? = nil,
        log: @escaping (String) -> Void = { _ in },
        now: @escaping () -> Date = Date.init
    ) {
        self.appVersion = appVersion
        self.onReadyToQuit = onReadyToQuit
        self.initialDelay = initialDelay
        self.interval = interval
        self.fetcher = fetcher ?? { try await feed.fetchLatest() }
        self.downloader = downloader ?? UpdateScheduler.defaultDownload
        self.installer = installer ?? { dmgPath, expectedSHA256, version in
            await UpdateInstaller().install(dmgPath: dmgPath, expectedSHA256: expectedSHA256, version: version)
        }
        self.log = log
        self.now = now
    }

    /// Fires once after `initialDelay` (~30 s), then every `interval` (6 h).
    public func start() {
        lock.lock()
        defer { lock.unlock() }
        guard timer == nil else { return }
        let t = Timer(fire: now().addingTimeInterval(initialDelay), interval: interval, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { await self.checkOnce() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    public func stop() {
        lock.lock()
        timer?.invalidate()
        timer = nil
        lock.unlock()
    }

    public func checkOnce() async {
        guard beginCheck() else { return }
        onStateChange?(.checking)
        defer { endCheck() }
        let state = await performCheck()
        onCheckFinished?(now())
        onStateChange?(state)
    }

    private func performCheck() async -> UpdateCheckState {
        do {
            guard let release = try await fetcher() else { return .upToDate }
            guard UpdateVerifier.isNewer(current: appVersion, remote: release.version) else { return .upToDate }
            let expected = release.sha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !expected.isEmpty else {
                log("update v\(release.version): missing sha256 in feed")
                return .failed
            }
            onStateChange?(.installing)
            let dmg = try await downloader(release.dmgURL)
            let actual: String
            do {
                actual = try UpdateVerifier.sha256(ofFileAt: dmg)
            } catch {
                log("update v\(release.version): cannot hash download — \(error.localizedDescription)")
                try? FileManager.default.removeItem(at: dmg)
                return .failed
            }
            guard actual == expected else {
                log("update v\(release.version): sha256 mismatch")
                try? FileManager.default.removeItem(at: dmg)
                return .failed
            }
            let result = await installer(dmg, expected, release.version.description)
            switch result {
            case .success:
                log("update v\(release.version): verified, quitting to relaunch")
                onReadyToQuit()
                return .installing
            case .failure(let error):
                log("update v\(release.version): install failed — \(error.reason)")
                try? FileManager.default.removeItem(at: dmg)
                return .failed
            }
        } catch {
            log("update check failed: \(error.localizedDescription)")
            return .failed
        }
    }

    private func beginCheck() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if checking { return false }
        checking = true
        return true
    }

    private func endCheck() {
        lock.lock()
        checking = false
        lock.unlock()
    }

    static func defaultDownload(_ url: URL) async throws -> URL {
        let (temporary, response) = try await URLSession.shared.download(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw UpdateFeedError.httpStatus(http.statusCode)
        }
        let destination = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("orchestrator-update-\(UUID().uuidString).dmg")
        try FileManager.default.moveItem(at: temporary, to: destination)
        return destination
    }
}
