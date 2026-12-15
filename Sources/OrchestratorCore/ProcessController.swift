import Foundation
import Darwin

public protocol SignalSending {
    func send(_ signal: Int32, to pid: Int32) -> Int32
}

public struct DarwinSignalSender: SignalSending {
    public init() {}
    public func send(_ signal: Int32, to pid: Int32) -> Int32 { Darwin.kill(pid, signal) }
}

public struct ProcessControl {
    public static func allowed(_ pids: [Int32], samples: [ProcessSample]) -> [Int32] {
        let byPid = Dictionary(samples.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
        return pids.filter { pid in
            guard let s = byPid[pid] else { return false }
            return !ProcessRules.isProtected(s)
        }
    }
}

public struct KillEscalation {
    private let graceSeconds: Double
    private let sender: SignalSending
    private let schedule: (Double, @escaping () -> Void) -> Void
    private let isAlive: (Int32) -> Bool

    public init(graceSeconds: Double = 2.0,
                sender: SignalSending = DarwinSignalSender(),
                schedule: @escaping (Double, @escaping () -> Void) -> Void = { d, f in
                    DispatchQueue.global().asyncAfter(deadline: .now() + d, execute: f)
                },
                isAlive: @escaping (Int32) -> Bool = { Darwin.kill($0, 0) == 0 }) {
        self.graceSeconds = graceSeconds
        self.sender = sender
        self.schedule = schedule
        self.isAlive = isAlive
    }

    public func kill(_ pids: [Int32]) {
        let targets = pids.filter { $0 > 1 }
        guard !targets.isEmpty else { return }
        for pid in targets { _ = sender.send(SIGTERM, to: pid) }
        schedule(graceSeconds) {
            for pid in targets where isAlive(pid) { _ = sender.send(SIGKILL, to: pid) }
        }
    }

    public func freeze(_ pids: [Int32]) {
        for pid in pids where pid > 1 { _ = sender.send(SIGSTOP, to: pid) }
    }

    public func resume(_ pids: [Int32]) {
        for pid in pids where pid > 1 { _ = sender.send(SIGCONT, to: pid) }
    }
}
