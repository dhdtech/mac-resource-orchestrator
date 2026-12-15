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

    public init(id: Int32, name: String, root: ProcessSample, children: [ProcessSample]) {
        self.id = id
        self.name = name
        self.root = root
        self.children = children
    }
}

public enum SortKey: String, CaseIterable {
    case cpu, memory
}

public enum Grouping {
    public static func groups(from samples: [ProcessSample]) -> [ProcessGroup] {
        let byPid = Dictionary(samples.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        func root(of s: ProcessSample) -> Int32 {
            var cur = s
            var seen = Set<Int32>()
            while let parent = byPid[cur.ppid], !seen.contains(cur.pid) {
                seen.insert(cur.pid)
                cur = parent
            }
            return cur.pid
        }
        var buckets: [Int32: (root: ProcessSample, members: [ProcessSample])] = [:]
        for s in samples {
            let r = root(of: s)
            if let existing = buckets[r] {
                buckets[r] = (existing.root, existing.members + [s])
            } else if let rootSample = byPid[r] {
                buckets[r] = (rootSample, [s])
            }
        }
        return buckets.values.map { entry in
            let root = byPid[entry.root.pid] ?? entry.root
            let kids = entry.members.filter { $0.pid != root.pid }
            return ProcessGroup(id: root.pid, name: root.name, root: root, children: kids)
        }
    }

    public static func sorted(_ groups: [ProcessGroup], by key: SortKey) -> [ProcessGroup] {
        groups.sorted { a, b in
            switch key {
            case .cpu: return a.cpuPercent > b.cpuPercent
            case .memory: return a.rssBytes > b.rssBytes
            }
        }
    }

    public static func sortedChildren(_ children: [ProcessSample], by key: SortKey) -> [ProcessSample] {
        children.sorted { a, b in
            switch key {
            case .cpu: return a.cpuPercent > b.cpuPercent
            case .memory: return a.rssBytes > b.rssBytes
            }
        }
    }
}
