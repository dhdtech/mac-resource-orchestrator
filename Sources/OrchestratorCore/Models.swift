import Foundation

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

    public var id: Int32 { pid }
    public var rssGB: Double { Double(rssBytes) / 1_073_741_824 }

    public init(pid: Int32, ppid: Int32, name: String, cpuPercent: Double,
                rssBytes: UInt64, uid: uid_t, isFrozen: Bool,
                path: String = "", commandLine: String = "") {
        self.pid = pid; self.ppid = ppid; self.name = name
        self.cpuPercent = cpuPercent; self.rssBytes = rssBytes
        self.uid = uid; self.isFrozen = isFrozen
        self.path = path; self.commandLine = commandLine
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
