import Testing
import Foundation
@testable import OrchestratorCore

private func sample(id: String, name: String, cpu: Double, mem: UInt64,
                    project: String? = nil, state: String = "running",
                    startedAt: Date? = nil, finishedAt: Date? = nil,
                    imageID: String = "") -> ContainerSample {
    ContainerSample(id: id, name: name, image: "img", command: "cmd",
                    cpuPercent: cpu, memBytes: mem, memLimitBytes: 2 * mem,
                    isPaused: state == "paused", startedAt: startedAt,
                    finishedAt: finishedAt, state: state, imageID: imageID,
                    project: project)
}

// MARK: - Grouping

@Test func groupingOrdersProjectsByAggregateResources() {
    let containers = [
        sample(id: "a1", name: "a-one", cpu: 10, mem: 100, project: "alpha"),
        sample(id: "a2", name: "a-two", cpu: 5, mem: 200, project: "alpha"),
        sample(id: "b1", name: "b-one", cpu: 20, mem: 50, project: "beta"),
        sample(id: "c1", name: "c-one", cpu: 15, mem: 100, project: "gamma"),
        sample(id: "u1", name: "u-one", cpu: 90, mem: 900, project: nil)
    ]
    let groups = ContainerGrouping.groups(from: containers)
    // No project 90% ranks first; beta 20% > alpha 15%/300B > gamma 15%/100B.
    #expect(groups.map(\.title) == ["No project", "beta", "alpha", "gamma"])
    #expect(groups[0].isUngrouped == true)
    let alpha = groups[2]
    #expect(alpha.cpuPercent == 15)
    #expect(alpha.memBytes == 300)
    #expect(alpha.memGB == 300.0 / 1_073_741_824)
    #expect(alpha.containers.map(\.name) == ["a-one", "a-two"])
}

@Test func groupingUngroupedCompetesOnResourcesAndTieBreaks() {
    let containers = [
        sample(id: "a1", name: "a", cpu: 10, mem: 100, project: "alpha"),
        sample(id: "u1", name: "u", cpu: 10, mem: 100, project: nil)
    ]
    let groups = ContainerGrouping.groups(from: containers)
    // Equal CPU and memory: name tie-break puts "alpha" before "No project".
    #expect(groups.map(\.title) == ["alpha", "No project"])
    let low = ContainerGrouping.groups(from: [
        sample(id: "a1", name: "a", cpu: 10, mem: 100, project: "alpha"),
        sample(id: "u1", name: "u", cpu: 11, mem: 1, project: nil)
    ])
    #expect(low.map(\.title) == ["No project", "alpha"])
}

@Test func groupingTieBreaksByMemoryThenProjectName() {
    let containers = [
        sample(id: "1", name: "x", cpu: 10, mem: 500, project: "zeta"),
        sample(id: "2", name: "y", cpu: 10, mem: 500, project: "delta"),
        sample(id: "3", name: "z", cpu: 10, mem: 100, project: "omega")
    ]
    let groups = ContainerGrouping.groups(from: containers)
    #expect(groups.map(\.title) == ["delta", "zeta", "omega"])
}

@Test func groupingTrimsLabelsAndCollapsesMissingIntoUngrouped() {
    let containers = [
        sample(id: "1", name: "p", cpu: 1, mem: 1, project: "  proj  "),
        sample(id: "2", name: "blank", cpu: 2, mem: 2, project: "   "),
        sample(id: "3", name: "nil", cpu: 3, mem: 3, project: nil),
        sample(id: "4", name: "empty", cpu: 4, mem: 4, project: "")
    ]
    let groups = ContainerGrouping.groups(from: containers)
    #expect(groups.count == 2)
    // Ungrouped sums to 9% CPU vs proj's 1%, so it ranks first.
    #expect(groups[0].title == "No project")
    #expect(groups[0].containers.map(\.name) == ["empty", "nil", "blank"])
    #expect(groups[1].title == "proj")
    #expect(groups[1].containers.map(\.name) == ["p"])
}

@Test func groupingSortsContainersByCPUThenName() {
    let containers = [
        sample(id: "1", name: "beta", cpu: 5, mem: 1, project: "p"),
        sample(id: "2", name: "alpha", cpu: 5, mem: 1, project: "p"),
        sample(id: "3", name: "gamma", cpu: 12, mem: 1, project: "p")
    ]
    let groups = ContainerGrouping.groups(from: containers)
    #expect(groups[0].containers.map(\.name) == ["gamma", "alpha", "beta"])
}

@Test func groupingHandlesEmptyInput() {
    #expect(ContainerGrouping.groups(from: []).isEmpty)
}

@Test func groupingSortsProjectsByOldestTimeWithCPUTieBreak() {
    let now = Date(timeIntervalSince1970: 100_000)
    let containers = [
        sample(id: "a1", name: "a-old", cpu: 1, mem: 10, project: "alpha",
               startedAt: now.addingTimeInterval(-5_000)),
        sample(id: "a2", name: "a-new", cpu: 9, mem: 10, project: "alpha",
               startedAt: now.addingTimeInterval(-100)),
        sample(id: "b1", name: "b", cpu: 100, mem: 999, project: "beta",
               startedAt: now.addingTimeInterval(-2_000)),
        sample(id: "c1", name: "c", cpu: 50, mem: 1, project: "gamma",
               startedAt: now.addingTimeInterval(-5_000)),
        sample(id: "d1", name: "d", cpu: 50, mem: 1, project: "delta",
               startedAt: now.addingTimeInterval(-5_000))
    ]
    let groups = ContainerGrouping.groups(from: containers, sortedBy: .time, now: now)
    // Oldest elapsed first; alpha/gamma/delta tie at 5000s, gamma & delta tie
    // on CPU 50, name puts delta before gamma, alpha (CPU 10) last of the tie.
    #expect(groups.map(\.title) == ["delta", "gamma", "alpha", "beta"])
    #expect(groups.first { $0.title == "alpha" }?.containers.map(\.name) == ["a-old", "a-new"])
    #expect(groups.first { $0.title == "alpha" }?.elapsed(at: now) == 5_000)
}

@Test func containerElapsedUsesFinishedAtWhenStopped() {
    let now = Date(timeIntervalSince1970: 10_000)
    let started = now.addingTimeInterval(-1_000)
    let finished = now.addingTimeInterval(-400)
    let stopped = sample(id: "s", name: "stopped", cpu: 0, mem: 0, state: "exited",
                         startedAt: started, finishedAt: finished)
    #expect(stopped.elapsed(at: now) == 600)
    let running = sample(id: "r", name: "running", cpu: 0, mem: 0, state: "running",
                         startedAt: started)
    #expect(running.elapsed(at: now) == 1_000)
}

// MARK: - Inspect / startedAt parsing

@Test func parseInspectReadsComposeProjectAndTimestamps() {
    let output = """
    378b|sha256:aaa|running|2026-12-17T13:20:59.079112443Z|0001-01-01T00:00:00Z|alpha
    928b|sha256:bbb|exited|2026-12-14T20:32:04.321634007Z|2026-12-15T11:22:36.314629209Z|<no value>
    bad-line|only
    """
    let records = ContainerParsing.parseInspect(output)
    #expect(records.count == 2)
    #expect(records[0].id == "378b")
    #expect(records[0].imageID == "sha256:aaa")
    #expect(records[0].state == "running")
    #expect(records[0].project == "alpha")
    #expect(records[0].startedAt != nil)
    #expect(records[0].finishedAt == nil)
    #expect(records[1].state == "exited")
    #expect(records[1].project == nil)
    #expect(records[1].startedAt != nil)
    #expect(records[1].finishedAt != nil)
    #expect(records[1].finishedAt! > records[1].startedAt!)
}

@Test func parseDockerTimeRejectsZeroAndGarbage() {
    #expect(ContainerParsing.parseDockerTime("0001-01-01T00:00:00Z") == nil)
    #expect(ContainerParsing.parseDockerTime("") == nil)
    #expect(ContainerParsing.parseDockerTime("not a time") == nil)
    #expect(ContainerParsing.parseDockerTime("2026-12-17T13:20:59Z") != nil)
}

@Test func joinUsesInspectStartedAtAndIncludesStoppedContainers() {
    let created = Date(timeIntervalSince1970: 1_000_000)
    let started = Date(timeIntervalSince1970: 1_002_000)
    let finished = Date(timeIntervalSince1970: 1_003_600)
    let stats = [ContainerStat(id: "run1", name: "api", cpuPercent: 4,
                               memBytes: 100, memLimitBytes: 200)]
    let infos = [
        ContainerInfo(id: "run1", name: "api", image: "api:dev", command: "run",
                      isPaused: false, startedAt: created, state: "running"),
        ContainerInfo(id: "stop1", name: "worker", image: "worker:dev", command: "work",
                      isPaused: false, startedAt: created, state: "exited")
    ]
    let inspects = [
        "run1": ContainerInspectInfo(id: "run1", imageID: "sha256:1", state: "running",
                                     startedAt: started, finishedAt: nil, project: "demo"),
        "stop1": ContainerInspectInfo(id: "stop1", imageID: "sha256:2", state: "exited",
                                      startedAt: started, finishedAt: finished, project: "demo")
    ]
    let joined = ContainerParsing.join(stats: stats, infos: infos, inspects: inspects)
    #expect(joined.count == 2)
    #expect(joined[0].name == "api")
    #expect(joined[0].startedAt == started)
    #expect(joined[0].project == "demo")
    #expect(joined[0].imageID == "sha256:1")
    #expect(joined[0].isRunning == true)
    let stopped = joined.first { $0.id == "stop1" }
    #expect(stopped != nil)
    #expect(stopped?.cpuPercent == 0)
    #expect(stopped?.state == "exited")
    #expect(stopped?.isRunning == false)
    #expect(stopped?.startedAt == started)
    #expect(stopped?.finishedAt == finished)
    #expect(stopped?.project == "demo")
}

// MARK: - Project prune eligibility

@Test func pruneEligibilityKeepsSharedImages() {
    let split = ContainerPrunePlanner.exclusiveImages(
        projectImageIDs: ["sha256:a", "sha256:shared", " "],
        otherContainerImageIDs: ["sha256:shared", "sha256:other"]
    )
    #expect(split.exclusive == ["sha256:a"])
    #expect(split.shared == ["sha256:shared"])
}

@Test func pruneEligibilitySameImageInsideProjectIsNotShared() {
    let split = ContainerPrunePlanner.exclusiveImages(
        projectImageIDs: ["sha256:a"],
        otherContainerImageIDs: []
    )
    #expect(split.exclusive == ["sha256:a"])
    #expect(split.shared.isEmpty)
}

@Test func prunePlanCountsStoppedAndUngroupedContainersAsOutsideProject() {
    let inspects = [
        ContainerInspectInfo(id: "c1", imageID: "sha256:a", state: "running", project: "alpha"),
        ContainerInspectInfo(id: "c2", imageID: "sha256:b", state: "exited", project: "alpha"),
        ContainerInspectInfo(id: "c3", imageID: "sha256:b", state: "exited", project: "beta"),
        ContainerInspectInfo(id: "c4", imageID: "sha256:a", state: "running", project: nil),
        ContainerInspectInfo(id: "c5", imageID: "sha256:c", state: "running", project: "beta")
    ]
    let plan = ContainerPrunePlanner.plan(inspects: inspects, project: "alpha")
    #expect(plan.containerIDs == ["c1", "c2"])
    // sha256:b used by beta's stopped container; sha256:a used by ungrouped container.
    #expect(plan.sharedImageIDs == ["sha256:a", "sha256:b"])
    #expect(plan.exclusiveImageIDs.isEmpty)

    let unique = ContainerPrunePlanner.plan(inspects: [
        ContainerInspectInfo(id: "x", imageID: "sha256:only", state: "running", project: "alpha"),
        ContainerInspectInfo(id: "y", imageID: "sha256:other", state: "running", project: "beta")
    ], project: "alpha")
    #expect(unique.exclusiveImageIDs == ["sha256:only"])
    #expect(unique.sharedImageIDs.isEmpty)
}

@Test func prunePlanRejectsEmptyOrMissingProject() {
    let inspects = [
        ContainerInspectInfo(id: "c1", imageID: "sha256:a", state: "running", project: "alpha")
    ]
    let empty = ContainerPrunePlanner.plan(inspects: inspects, project: "  ")
    #expect(empty.containerIDs.isEmpty)
    #expect(empty.exclusiveImageIDs.isEmpty)
    let missing = ContainerPrunePlanner.plan(inspects: inspects, project: "nope")
    #expect(missing.containerIDs.isEmpty)
    #expect(missing.exclusiveImageIDs.isEmpty)
}

@Test func containerStoppedForUsesFinishedAt() {
    let finished = Date(timeIntervalSince1970: 1_000)
    let now = Date(timeIntervalSince1970: 1_000 + 5 * 60)
    let stopped = sample(id: "s", name: "stopped", cpu: 0, mem: 0, state: "exited",
                         finishedAt: finished)
    #expect(stopped.isRunning == false)
    #expect(stopped.stoppedFor(at: now) == 300)
    #expect(DurationFormat.short(stopped.stoppedFor(at: now) ?? 0) == "5m")
}
