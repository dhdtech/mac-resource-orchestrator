import Foundation

public struct ContainerProcess: Identifiable, Equatable, Sendable {
    public let pid: Int32
    public let rssBytes: UInt64
    public let command: String

    public var id: Int32 { pid }

    public init(pid: Int32, rssBytes: UInt64, command: String) {
        self.pid = pid
        self.rssBytes = rssBytes
        self.command = command
    }
}

public struct ContainerSample: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let image: String
    public let command: String
    public let cpuPercent: Double
    public let memBytes: UInt64
    public let memLimitBytes: UInt64
    public let processes: [ContainerProcess]
    public let isPaused: Bool
    public let startedAt: Date?
    public let finishedAt: Date?
    public let state: String
    public let imageID: String
    public let project: String?

    public var memGB: Double { Double(memBytes) / 1_073_741_824 }
    public var memLimitGB: Double { Double(memLimitBytes) / 1_073_741_824 }

    /// True for running containers (paused containers are still alive).
    /// Empty state is treated as running for callers constructing samples directly.
    public var isRunning: Bool {
        switch state {
        case "running", "paused", "restarting": return true
        case "": return true
        default: return false
        }
    }

    public func uptime(at now: Date = Date()) -> TimeInterval? {
        guard let startedAt else { return nil }
        return max(0, now.timeIntervalSince(startedAt))
    }

    /// Elapsed runtime: time since start while running; finished - started once
    /// stopped when both timestamps are known; otherwise uptime.
    public func elapsed(at now: Date = Date()) -> TimeInterval? {
        if !isRunning, let startedAt, let finishedAt {
            return max(0, finishedAt.timeIntervalSince(startedAt))
        }
        return uptime(at: now)
    }

    public func stoppedFor(at now: Date = Date()) -> TimeInterval? {
        guard let finishedAt else { return nil }
        return max(0, now.timeIntervalSince(finishedAt))
    }

    public init(id: String, name: String, image: String, command: String,
                cpuPercent: Double, memBytes: UInt64, memLimitBytes: UInt64,
                processes: [ContainerProcess] = [], isPaused: Bool = false,
                startedAt: Date? = nil, finishedAt: Date? = nil,
                state: String = "", imageID: String = "", project: String? = nil) {
        self.id = id
        self.name = name
        self.image = image
        self.command = command
        self.cpuPercent = cpuPercent
        self.memBytes = memBytes
        self.memLimitBytes = memLimitBytes
        self.processes = processes
        self.isPaused = isPaused
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.state = state
        self.imageID = imageID
        self.project = project
    }
}

public struct ContainerGroup: Identifiable, Equatable, Sendable {
    /// Compose project name, or `nil` for containers without a project label.
    public let project: String?
    public let containers: [ContainerSample]

    public var id: String { project ?? ContainerGrouping.ungroupedKey }
    public var title: String { project ?? ContainerGrouping.ungroupedTitle }
    public var isUngrouped: Bool { project == nil }
    public var cpuPercent: Double { containers.reduce(0) { $0 + $1.cpuPercent } }
    public var memBytes: UInt64 { containers.reduce(0) { $0 + $1.memBytes } }
    public var memGB: Double { Double(memBytes) / 1_073_741_824 }

    /// Elapsed runtime of the oldest (longest-running) container in the group.
    public func elapsed(at now: Date = Date()) -> TimeInterval? {
        containers.compactMap { $0.elapsed(at: now) }.max()
    }

    public init(project: String?, containers: [ContainerSample]) {
        self.project = project
        self.containers = containers
    }
}

public enum ContainerGrouping {
    public static let ungroupedTitle = "No project"
    public static let ungroupedKey = "__no_project__"

    /// Groups containers by `com.docker.compose.project`. All groups, including
    /// the ungrouped "No project" group, are ordered by the active sort key:
    /// CPU descending then memory descending for `.cpu`/`.memory`; for `.time`
    /// the group's oldest container (max elapsed), tie-broken by summed CPU
    /// descending then name. Containers within each group follow the same key
    /// (oldest first for `.time`, by default).
    public static func groups(from containers: [ContainerSample],
                              sortedBy key: SortKey = .cpu,
                              ascending: Bool = false,
                              now: Date = Date()) -> [ContainerGroup] {
        var byProject: [String: [ContainerSample]] = [:]
        var ungrouped: [ContainerSample] = []
        for container in containers {
            let name = container.project?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if name.isEmpty {
                ungrouped.append(container)
            } else {
                byProject[name, default: []].append(container)
            }
        }
        func sortedContainers(_ list: [ContainerSample]) -> [ContainerSample] {
            list.sorted { a, b in
                switch key {
                case .cpu:
                    if a.cpuPercent != b.cpuPercent {
                        return ascending ? a.cpuPercent < b.cpuPercent : a.cpuPercent > b.cpuPercent
                    }
                case .memory:
                    if a.memBytes != b.memBytes {
                        return ascending ? a.memBytes < b.memBytes : a.memBytes > b.memBytes
                    }
                case .time:
                    let ta = a.elapsed(at: now) ?? 0, tb = b.elapsed(at: now) ?? 0
                    if ta != tb { return ascending ? ta < tb : ta > tb }
                }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
        }
        var groups = byProject.keys.map { key in
            ContainerGroup(project: key, containers: sortedContainers(byProject[key] ?? []))
        }
        if !ungrouped.isEmpty {
            groups.append(ContainerGroup(project: nil, containers: sortedContainers(ungrouped)))
        }
        return groups.sorted { lhs, rhs in
            switch key {
            case .cpu:
                if lhs.cpuPercent != rhs.cpuPercent {
                    return ascending ? lhs.cpuPercent < rhs.cpuPercent : lhs.cpuPercent > rhs.cpuPercent
                }
                if lhs.memBytes != rhs.memBytes {
                    return ascending ? lhs.memBytes < rhs.memBytes : lhs.memBytes > rhs.memBytes
                }
            case .memory:
                if lhs.memBytes != rhs.memBytes {
                    return ascending ? lhs.memBytes < rhs.memBytes : lhs.memBytes > rhs.memBytes
                }
                if lhs.cpuPercent != rhs.cpuPercent {
                    return ascending ? lhs.cpuPercent < rhs.cpuPercent : lhs.cpuPercent > rhs.cpuPercent
                }
            case .time:
                let ta = lhs.elapsed(at: now) ?? 0, tb = rhs.elapsed(at: now) ?? 0
                if ta != tb { return ascending ? ta < tb : ta > tb }
                if lhs.cpuPercent != rhs.cpuPercent { return lhs.cpuPercent > rhs.cpuPercent }
            }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }
}
