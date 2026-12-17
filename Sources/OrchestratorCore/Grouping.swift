import Foundation

public struct ProcessGroup: Identifiable {
    public let id: Int32
    public let name: String
    public let root: ProcessSample
    public let children: [ProcessSample]
    public var cpuPercent: Double { root.cpuPercent + children.reduce(0) { $0 + $1.cpuPercent } }
    public var rssBytes: UInt64 { root.rssBytes + children.reduce(0) { $0 + $1.rssBytes } }
    public var rssGB: Double { Double(rssBytes) / 1_073_741_824 }
    public var allPIDs: [Int32] { [root.pid] + children.map(\.pid) }

    /// Elapsed runtime of the longest-running (oldest) member of the group.
    public func oldestElapsed(at now: Date = Date()) -> TimeInterval {
        ([root] + children).map { $0.uptime(at: now) ?? 0 }.max() ?? 0
    }

    public init(id: Int32, name: String, root: ProcessSample, children: [ProcessSample]) {
        self.id = id
        self.name = name
        self.root = root
        self.children = children
    }
}

public enum SortKey: String, CaseIterable {
    case cpu, memory, time
}

public enum Grouping {
    /// Groups processes by executable name so similar tasks (e.g. 39 claudes spawned by
    /// different shells) appear in one group. Within a group the root is the member that is
    /// an ancestor of other members when ancestry exists, otherwise the heaviest member.
    public static func groups(from samples: [ProcessSample]) -> [ProcessGroup] {
        let byPid = Dictionary(samples.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        func ancestors(of s: ProcessSample) -> [Int32] {
            var out: [Int32] = []
            var cur = s
            var seen = Set<Int32>([cur.pid])
            while let parent = byPid[cur.ppid], !seen.contains(parent.pid) {
                seen.insert(parent.pid)
                out.append(parent.pid)
                cur = parent
            }
            return out
        }
        var buckets: [String: [ProcessSample]] = [:]
        for s in samples {
            buckets[s.name, default: []].append(s)
        }
        return buckets.values.map { members in
            let memberPids = Set(members.map(\.pid))
            // Pick the topmost member: fewest same-name ancestors inside the group.
            var bestRoot = members[0]
            var bestAncestors = Int.max
            for m in members {
                let count = ancestors(of: m).filter { memberPids.contains($0) }.count
                if count < bestAncestors ||
                    (count == bestAncestors && (m.cpuPercent > bestRoot.cpuPercent)) {
                    bestAncestors = count
                    bestRoot = m
                }
            }
            let kids = members.filter { $0.pid != bestRoot.pid }
            return ProcessGroup(id: bestRoot.pid, name: bestRoot.name, root: bestRoot, children: kids)
        }
    }

    public static func sorted(_ groups: [ProcessGroup], by key: SortKey,
                              ascending: Bool = false, now: Date = Date()) -> [ProcessGroup] {
        groups.sorted { a, b in
            switch key {
            case .cpu:
                if a.cpuPercent != b.cpuPercent {
                    return ascending ? a.cpuPercent < b.cpuPercent : a.cpuPercent > b.cpuPercent
                }
            case .memory:
                if a.rssBytes != b.rssBytes {
                    return ascending ? a.rssBytes < b.rssBytes : a.rssBytes > b.rssBytes
                }
            case .time:
                let ta = a.oldestElapsed(at: now), tb = b.oldestElapsed(at: now)
                if ta != tb { return ascending ? ta < tb : ta > tb }
                if a.cpuPercent != b.cpuPercent { return a.cpuPercent > b.cpuPercent }
            }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    public static func sortedChildren(_ children: [ProcessSample], by key: SortKey,
                                      ascending: Bool = false, now: Date = Date()) -> [ProcessSample] {
        children.sorted { a, b in
            switch key {
            case .cpu:
                if a.cpuPercent != b.cpuPercent {
                    return ascending ? a.cpuPercent < b.cpuPercent : a.cpuPercent > b.cpuPercent
                }
            case .memory:
                if a.rssBytes != b.rssBytes {
                    return ascending ? a.rssBytes < b.rssBytes : a.rssBytes > b.rssBytes
                }
            case .time:
                let ta = a.uptime(at: now) ?? 0, tb = b.uptime(at: now) ?? 0
                if ta != tb { return ascending ? ta < tb : ta > tb }
            }
            return a.pid < b.pid
        }
    }
}
