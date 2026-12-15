import Testing
import Darwin
@testable import OrchestratorCore

private final class FakeSender: SignalSending {
    var sent: [(Int32, Int32)] = []
    func send(_ signal: Int32, to pid: Int32) -> Int32 {
        sent.append((signal, pid))
        return 0
    }
}

@Test func killSendsTermThenKillsOnlySurvivors() {
    let sender = FakeSender()
    var alive: Set<Int32> = [10, 11]
    var pending: (() -> Void)?
    let control = KillEscalation(graceSeconds: 2.0, sender: sender,
        schedule: { _, work in pending = work }, isAlive: { alive.contains($0) })
    control.kill([10, 11])
    #expect(sender.sent.map(\.0) == [SIGTERM, SIGTERM])
    alive.remove(10)
    pending?()
    #expect(sender.sent.last?.0 == SIGKILL)
    #expect(sender.sent.last?.1 == 11)
    #expect(sender.sent.filter { $0.0 == SIGKILL }.count == 1)
}

@Test func freezeAndResumeSendStops() {
    let sender = FakeSender()
    let control = KillEscalation(sender: sender, schedule: { _, _ in }, isAlive: { _ in true })
    control.freeze([10, 12])
    control.resume([10])
    #expect(sender.sent.map(\.0) == [SIGSTOP, SIGSTOP, SIGCONT])
}

@Test func allowedFiltersProtectedProcesses() {
    let ok = ProcessSample(pid: 50, ppid: 1, name: "claude", cpuPercent: 1, rssBytes: 0, uid: getuid(), isFrozen: false)
    let root = ProcessSample(pid: 1, ppid: 0, name: "launchd", cpuPercent: 0, rssBytes: 0, uid: 0, isFrozen: false)
    let other = ProcessSample(pid: 60, ppid: 1, name: "x", cpuPercent: 0, rssBytes: 0, uid: getuid() &+ 1, isFrozen: false)
    #expect(ProcessControl.allowed([50, 1, 60], samples: [ok, root, other]) == [50])
}
