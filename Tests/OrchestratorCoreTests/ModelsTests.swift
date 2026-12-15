import Testing
import Darwin
@testable import OrchestratorCore

private func sample(
    pid: Int32 = 100,
    ppid: Int32 = 1,
    name: String = "Safari",
    cpuPercent: Double = 0,
    rssBytes: UInt64 = 0,
    uid: uid_t = 501,
    isFrozen: Bool = false
) -> ProcessSample {
    ProcessSample(pid: pid, ppid: ppid, name: name, cpuPercent: cpuPercent,
                  rssBytes: rssBytes, uid: uid, isFrozen: isFrozen)
}

@Test func protectsPIDZeroAndOne() {
    #expect(ProcessRules.isProtected(sample(pid: 0), currentUID: 501))
    #expect(ProcessRules.isProtected(sample(pid: 1), currentUID: 501))
}

@Test func protectsOtherUID() {
    #expect(ProcessRules.isProtected(sample(uid: 0), currentUID: 501))
    #expect(ProcessRules.isProtected(sample(uid: 502), currentUID: 501))
}

@Test func protectsKernelProcesses() {
    #expect(ProcessRules.isProtected(sample(name: "kernel_task"), currentUID: 501))
    #expect(ProcessRules.isProtected(sample(name: "KernelEventAgent"), currentUID: 501))
}

@Test func allowsNormalUserProcess() {
    #expect(!ProcessRules.isProtected(sample(pid: 4242, name: "Safari", uid: 501), currentUID: 501))
}

@Test func defaultsToCurrentProcessUID() {
    let mine = sample(pid: 4242, name: "Safari", uid: getuid())
    #expect(!ProcessRules.isProtected(mine))
    let other = sample(pid: 4242, name: "Safari", uid: getuid() &+ 1)
    #expect(ProcessRules.isProtected(other))
}

@Test func rssGBConvertsBytesToGibibytes() {
    #expect(sample(rssBytes: 0).rssGB == 0)
    #expect(sample(rssBytes: 1_073_741_824).rssGB == 1.0)
    #expect(sample(rssBytes: 536_870_912).rssGB == 0.5)
    #expect(sample(rssBytes: 3_221_225_472).rssGB == 3.0)
}

@Test func idEqualsPID() {
    let s = sample(pid: 1234)
    #expect(s.id == 1234)
}
