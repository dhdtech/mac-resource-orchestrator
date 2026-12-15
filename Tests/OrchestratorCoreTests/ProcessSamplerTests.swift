import Testing
import Darwin
@testable import OrchestratorCore

@Test func samplerCachesOnDemandDetails() {
    let sampler = ProcessSampler()
    let me = getpid()
    let details = sampler.details(for: me)
    #expect(details != nil)
    #expect(details?.path.isEmpty == false)

    // Cached details survive the next sample even when the pid is not in the
    // top-N detail fetch set.
    let snapshot = sampler.sample()
    let row = snapshot.processes.first { $0.pid == me }
    #expect(row != nil)
    #expect(row?.path == details?.path)
    #expect(row?.commandLine == details?.commandLine)
    #expect(row?.startedAt != nil)
    let uptime = row?.uptime() ?? 0
    #expect(uptime >= 0)
    #expect(uptime < 86_400)
}

@Test func samplerRejectsInvalidPIDForDetails() {
    let sampler = ProcessSampler()
    #expect(sampler.details(for: 0) == nil)
    #expect(sampler.details(for: -1) == nil)
}
