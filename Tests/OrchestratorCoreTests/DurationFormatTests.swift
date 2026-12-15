import Testing
import Foundation
import Darwin
@testable import OrchestratorCore

@Test func durationFormatUnderOneMinute() {
    #expect(DurationFormat.short(0) == "0s")
    #expect(DurationFormat.short(1) == "1s")
    #expect(DurationFormat.short(45) == "45s")
    #expect(DurationFormat.short(59.9) == "59s")
    #expect(DurationFormat.short(-5) == "0s")
}

@Test func durationFormatMinutesAndHours() {
    #expect(DurationFormat.short(60) == "1m")
    #expect(DurationFormat.short(12 * 60) == "12m")
    #expect(DurationFormat.short(59 * 60 + 59) == "59m")
    #expect(DurationFormat.short(3600) == "1h")
    #expect(DurationFormat.short(3 * 3600 + 20 * 60) == "3h 20m")
    #expect(DurationFormat.short(23 * 3600 + 59 * 60) == "23h 59m")
}

@Test func durationFormatDays() {
    #expect(DurationFormat.short(24 * 3600) == "1d")
    #expect(DurationFormat.short(4 * 86400 + 2 * 3600) == "4d 2h")
    #expect(DurationFormat.short(12 * 86400) == "12d")
    #expect(DurationFormat.short(Double.nan) == "0s")
}

@Test func processSampleStartedAtAndUptime() {
    let started = Date(timeIntervalSince1970: 1_000)
    let now = Date(timeIntervalSince1970: 1_000 + 3 * 3600 + 20 * 60)
    let process = ProcessSample(pid: 42, ppid: 1, name: "node", cpuPercent: 0,
                                rssBytes: 0, uid: getuid(), isFrozen: false,
                                path: "/usr/bin/node", commandLine: "node /tmp/p93.mjs",
                                startedAt: started)
    #expect(process.startedAt == started)
    #expect(process.uptime(at: now)! == 3 * 3600 + 20 * 60)
    #expect(DurationFormat.short(process.uptime(at: now) ?? 0) == "3h 20m")

    let legacy = ProcessSample(pid: 43, ppid: 1, name: "x", cpuPercent: 0,
                               rssBytes: 0, uid: getuid(), isFrozen: false)
    #expect(legacy.startedAt == nil)
    #expect(legacy.uptime(at: now) == nil)
}
