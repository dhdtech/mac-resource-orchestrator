import Foundation

/// Walks the parent chain for a pid using a snapshot of sampled processes.
public enum ProcessChain {
    /// Returns the process itself followed by its ancestors, excluding pid 1.
    /// Cycle-safe; stops on a missing parent or pid <= 1.
    public static func chain(for pid: Int32,
                             in samples: [ProcessSample]) -> [(pid: Int32, name: String)] {
        let byPid = Dictionary(samples.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        var result: [(pid: Int32, name: String)] = []
        var seen = Set<Int32>()
        var current: Int32? = pid
        while let p = current, p > 1, !seen.contains(p) {
            seen.insert(p)
            guard let sample = byPid[p] else { break }
            result.append((sample.pid, sample.name))
            current = sample.ppid
        }
        return result
    }
}
