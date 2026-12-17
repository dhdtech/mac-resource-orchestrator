import Foundation
import Testing
@testable import OrchestratorCore

private let current = Semver("1.0.0")!

@Test func schedulerReportsUpToDateAndFinishes() async {
    let stamp = Date(timeIntervalSince1970: 1_700_000_000)
    let release = ReleaseInfo(version: Semver("1.0.0")!,
                              dmgURL: URL(string: "https://example.com/a.dmg")!,
                              sha256: "", size: 0)
    let scheduler = UpdateScheduler(appVersion: current,
                                    onReadyToQuit: {},
                                    fetcher: { release },
                                    downloader: { _ in fatalError() },
                                    installer: { _, _, _ in fatalError() },
                                    now: { stamp })
    var states: [UpdateCheckState] = []
    var finished: [Date] = []
    scheduler.onStateChange = { states.append($0) }
    scheduler.onCheckFinished = { finished.append($0) }
    await scheduler.checkOnce()
    #expect(states == [.checking, .upToDate])
    #expect(finished == [stamp])
}

@Test func schedulerReportsFailure() async {
    struct Boom: Error {}
    let scheduler = UpdateScheduler(appVersion: current,
                                    onReadyToQuit: {},
                                    fetcher: { throw Boom() },
                                    downloader: { _ in fatalError() },
                                    installer: { _, _, _ in fatalError() })
    var states: [UpdateCheckState] = []
    var finished = 0
    scheduler.onStateChange = { states.append($0) }
    scheduler.onCheckFinished = { _ in finished += 1 }
    await scheduler.checkOnce()
    #expect(states == [.checking, .failed])
    #expect(finished == 1)
}

@Test func schedulerDropsConcurrentCheck() async {
    let counter = Counter()
    let scheduler = UpdateScheduler(appVersion: current,
                                    onReadyToQuit: {},
                                    fetcher: {
                                        counter.increment()
                                        try? await Task.sleep(nanoseconds: 200_000_000)
                                        return nil
                                    },
                                    downloader: { _ in fatalError() },
                                    installer: { _, _, _ in fatalError() })
    var finished = 0
    scheduler.onCheckFinished = { _ in finished += 1 }
    let first = Task { await scheduler.checkOnce() }
    try? await Task.sleep(nanoseconds: 50_000_000)
    await scheduler.checkOnce()
    await first.value
    #expect(counter.value == 1)
    #expect(finished == 1)
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func increment() {
        lock.lock()
        count += 1
        lock.unlock()
    }

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }
}
