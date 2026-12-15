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

    public var memGB: Double { Double(memBytes) / 1_073_741_824 }
    public var memLimitGB: Double { Double(memLimitBytes) / 1_073_741_824 }

    public init(id: String, name: String, image: String, command: String,
                cpuPercent: Double, memBytes: UInt64, memLimitBytes: UInt64,
                processes: [ContainerProcess] = [], isPaused: Bool = false) {
        self.id = id
        self.name = name
        self.image = image
        self.command = command
        self.cpuPercent = cpuPercent
        self.memBytes = memBytes
        self.memLimitBytes = memLimitBytes
        self.processes = processes
        self.isPaused = isPaused
    }
}
