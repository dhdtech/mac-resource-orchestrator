import Foundation

/// Compact human-readable durations for process and container uptimes.
public enum DurationFormat {
    /// Examples: "45s", "12m", "3h 20m", "4d 2h", "12d".
    public static func short(_ interval: TimeInterval) -> String {
        guard interval.isFinite, interval > 0 else { return "0s" }
        let totalSeconds = Int(interval.rounded(.down))
        if totalSeconds < 60 { return "\(totalSeconds)s" }
        let totalMinutes = totalSeconds / 60
        if totalMinutes < 60 { return "\(totalMinutes)m" }
        let totalHours = totalMinutes / 60
        if totalHours < 24 {
            let minutes = totalMinutes % 60
            return minutes == 0 ? "\(totalHours)h" : "\(totalHours)h \(minutes)m"
        }
        let days = totalHours / 24
        let hours = totalHours % 24
        return hours == 0 ? "\(days)d" : "\(days)d \(hours)h"
    }
}

public struct ProcessSample: Identifiable, Equatable {
    public let pid: Int32
    public let ppid: Int32
    public let name: String
    public let cpuPercent: Double      // whole-machine 0..100
    public let rssBytes: UInt64
    public let uid: uid_t
    public let isFrozen: Bool
    public let path: String            // executable path, "" when unavailable
    public let commandLine: String     // argv joined with spaces, "" when unavailable
    public let startedAt: Date?        // process start time, nil when unavailable

    public var id: Int32 { pid }
    public var rssGB: Double { Double(rssBytes) / 1_073_741_824 }

    public func uptime(at now: Date = Date()) -> TimeInterval? {
        guard let startedAt else { return nil }
        return max(0, now.timeIntervalSince(startedAt))
    }

    public init(pid: Int32, ppid: Int32, name: String, cpuPercent: Double,
                rssBytes: UInt64, uid: uid_t, isFrozen: Bool,
                path: String = "", commandLine: String = "",
                startedAt: Date? = nil) {
        self.pid = pid; self.ppid = ppid; self.name = name
        self.cpuPercent = cpuPercent; self.rssBytes = rssBytes
        self.uid = uid; self.isFrozen = isFrozen
        self.path = path; self.commandLine = commandLine
        self.startedAt = startedAt
    }
}

public struct MachineSnapshot: Equatable {
    public let processes: [ProcessSample]
    public let cpuPercent: Double
    public let usedMemoryGB: Double
    public let totalMemoryGB: Double
    public let loadAverage: Double
    public let coreCount: Int
    public init(processes: [ProcessSample], cpuPercent: Double, usedMemoryGB: Double,
                totalMemoryGB: Double, loadAverage: Double, coreCount: Int) {
        self.processes = processes; self.cpuPercent = cpuPercent
        self.usedMemoryGB = usedMemoryGB; self.totalMemoryGB = totalMemoryGB
        self.loadAverage = loadAverage; self.coreCount = coreCount
    }
}

public enum ProcessRules {
    public static func isProtected(_ s: ProcessSample, currentUID: uid_t = getuid()) -> Bool {
        if s.pid <= 1 { return true }
        if s.uid != currentUID { return true }
        if s.name.lowercased().hasPrefix("kernel") { return true }
        return false
    }
}
