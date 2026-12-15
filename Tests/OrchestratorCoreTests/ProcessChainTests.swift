import Testing
@testable import OrchestratorCore

private func p(_ pid: Int32, _ ppid: Int32, _ name: String) -> ProcessSample {
    ProcessSample(pid: pid, ppid: ppid, name: name, cpuPercent: 0,
                  rssBytes: 0, uid: 501, isFrozen: false)
}

@Test func chainWalksChildToParentToShellStoppingBeforePID1() {
    let samples = [
        p(1, 0, "launchd"),
        p(300, 1, "zsh"),
        p(310, 300, "tmux"),
        p(320, 310, "claude")
    ]
    let chain = ProcessChain.chain(for: 320, in: samples)
    #expect(chain.map(\.pid) == [320, 310, 300])
    #expect(chain.map(\.name) == ["claude", "tmux", "zsh"])
}

@Test func chainForPID1IsEmpty() {
    let chain = ProcessChain.chain(for: 1, in: [p(1, 0, "launchd")])
    #expect(chain.isEmpty)
}

@Test func chainIsCycleSafe() {
    let samples = [p(10, 11, "a"), p(11, 12, "b"), p(12, 11, "c")]
    let chain = ProcessChain.chain(for: 10, in: samples)
    #expect(chain.map(\.pid) == [10, 11, 12])
}

@Test func chainStopsAtMissingParent() {
    let samples = [p(50, 49, "orphan")]
    let chain = ProcessChain.chain(for: 50, in: samples)
    #expect(chain.map(\.pid) == [50])
    #expect(ProcessChain.chain(for: 999, in: samples).isEmpty)
}
