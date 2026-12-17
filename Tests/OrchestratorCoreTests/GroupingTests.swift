import Testing
import Foundation
@testable import OrchestratorCore

private func p(_ pid: Int32, _ ppid: Int32, cpu: Double = 0, rss: UInt64 = 0,
               name: String = "x", startedAt: Date? = nil) -> ProcessSample {
    ProcessSample(pid: pid, ppid: ppid, name: name, cpuPercent: cpu, rssBytes: rss,
                  uid: 501, isFrozen: false, startedAt: startedAt)
}

@Test func groupsByRootAncestorAndSumsTotals() {
    let samples = [
        p(100, 1, cpu: 10, rss: 100, name: "claude"),
        p(101, 100, cpu: 20, rss: 200, name: "claude"),
        p(102, 101, cpu: 5, rss: 50, name: "claude"),
        p(200, 1, cpu: 1, rss: 10, name: "ls")
    ]
    let groups = Grouping.groups(from: samples)
    #expect(groups.count == 2)
    let claude = groups.first { $0.id == 100 }!
    #expect(claude.children.map(\.pid).sorted() == [101, 102])
    #expect(abs(claude.cpuPercent - 35) < 0.001)
    #expect(claude.rssBytes == 350)
    #expect(claude.allPIDs.sorted() == [100, 101, 102])
}

@Test func handlesParentCycleWithoutLooping() {
    // A cycle must terminate; same-name members land in one bucket.
    let groups = Grouping.groups(from: [p(1, 2), p(2, 1)])
    #expect(groups.count == 1)
    #expect(groups[0].allPIDs.sorted() == [1, 2])
}

@Test func groupsSameExecutableNameAcrossDifferentShells() {
    let samples = [
        p(300, 1, cpu: 3, rss: 100, name: "zsh"),
        p(400, 1, cpu: 4, rss: 100, name: "zsh"),
        p(301, 300, cpu: 10, rss: 500, name: "claude.exe"),
        p(401, 400, cpu: 20, rss: 700, name: "claude.exe")
    ]
    let groups = Grouping.groups(from: samples)
    let claude = groups.first { $0.name == "claude.exe" }!
    #expect(claude.allPIDs.sorted() == [301, 401])
    #expect(abs(claude.cpuPercent - 30) < 0.001)
    #expect(claude.rssBytes == 1200)
}

@Test func sortsGroupsByCPUAndMemory() {
    let samples = [
        p(10, 1, cpu: 5, rss: 900, name: "memory"),
        p(20, 1, cpu: 50, rss: 100, name: "cpu")
    ]
    let groups = Grouping.groups(from: samples)
    #expect(Grouping.sorted(groups, by: .cpu).first?.name == "cpu")
    #expect(Grouping.sorted(groups, by: .memory).first?.name == "memory")
}

@Test func sortsChildrenByKey() {
    let kids = [p(11, 10, cpu: 1, rss: 500), p(12, 10, cpu: 9, rss: 100)]
    #expect(Grouping.sortedChildren(kids, by: .cpu).first?.pid == 12)
    #expect(Grouping.sortedChildren(kids, by: .memory).first?.pid == 11)
}

@Test func sortsGroupsByOldestTime() {
    let now = Date(timeIntervalSince1970: 100_000)
    let samples = [
        p(10, 1, cpu: 90, rss: 900, name: "new",
          startedAt: now.addingTimeInterval(-100)),
        p(20, 1, cpu: 1, rss: 10, name: "old",
          startedAt: now.addingTimeInterval(-9_000)),
        p(21, 20, cpu: 1, rss: 10, name: "old",
          startedAt: now.addingTimeInterval(-500))
    ]
    let groups = Grouping.groups(from: samples)
    #expect(Grouping.sorted(groups, by: .time, now: now).first?.name == "old")
    #expect(Grouping.sorted(groups, by: .time, ascending: true, now: now).first?.name == "new")
    let old = groups.first { $0.name == "old" }!
    #expect(old.oldestElapsed(at: now) == 9_000)
    let kids = Grouping.sortedChildren(old.children, by: .time, now: now)
    #expect(kids.first?.pid == 21)
}
