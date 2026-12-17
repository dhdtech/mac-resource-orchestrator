import Testing
import Foundation
@testable import OrchestratorCore

private let mib: UInt64 = 1_048_576
private let gib: UInt64 = 1_073_741_824

// MARK: - Size and percent parsing

@Test func parseBytesHandlesDockerUnits() {
    #expect(ContainerParsing.parseBytes("390.5MiB") == 409_468_928)
    #expect(ContainerParsing.parseBytes("512MiB") == 512 * mib)
    #expect(ContainerParsing.parseBytes("5GiB") == 5 * gib)
    #expect(ContainerParsing.parseBytes("7.582MiB") == 7_950_303)
    #expect(ContainerParsing.parseBytes("128MiB") == 128 * mib)
    #expect(ContainerParsing.parseBytes("64KiB") == 65_536)
    #expect(ContainerParsing.parseBytes("0B") == 0)
    #expect(ContainerParsing.parseBytes("124MB") == 124_000_000)
    #expect(ContainerParsing.parseBytes("20.3kB") == 20_300)
}

@Test func parseBytesHandlesTopSuffixStyle() {
    // No suffix is KiB (ps RSS default).
    #expect(ContainerParsing.parseBytes("1380") == 1380 * 1_024)
    #expect(ContainerParsing.parseBytes("402m") == 402 * mib)
    #expect(ContainerParsing.parseBytes("1.2g") == UInt64((1.2 * Double(gib)).rounded()))
    #expect(ContainerParsing.parseBytes("54m") == 54 * mib)
    #expect(ContainerParsing.parseBytes("464") == 464 * 1_024)
}

@Test func parseBytesRejectsMessyInput() {
    #expect(ContainerParsing.parseBytes("") == 0)
    #expect(ContainerParsing.parseBytes("   ") == 0)
    #expect(ContainerParsing.parseBytes("MiB") == 0)
    #expect(ContainerParsing.parseBytes("abc") == 0)
    #expect(ContainerParsing.parseBytes("12XB") == 0)
    #expect(ContainerParsing.parseBytes(".") == 0)
}

@Test func parsePercentHandlesValues() {
    #expect(ContainerParsing.parsePercent("12.34%") == 12.34)
    #expect(ContainerParsing.parsePercent("0.00%") == 0)
    #expect(ContainerParsing.parsePercent(" 2.33 % ") == 2.33)
    #expect(ContainerParsing.parsePercent("") == 0)
    #expect(ContainerParsing.parsePercent("garbage") == 0)
    #expect(ContainerParsing.parsePercent("-5%") == 0)
}

@Test func parseMemoryUsageSplitsUsedAndLimit() {
    let full = ContainerParsing.parseMemoryUsage("390.5MiB / 512MiB")
    #expect(full.used == 409_468_928)
    #expect(full.limit == 512 * mib)

    let zero = ContainerParsing.parseMemoryUsage("0B / 0B")
    #expect(zero.used == 0)
    #expect(zero.limit == 0)

    let short = ContainerParsing.parseMemoryUsage("12MiB")
    #expect(short.used == 12 * mib)
    #expect(short.limit == 0)

    let empty = ContainerParsing.parseMemoryUsage("")
    #expect(empty.used == 0)
    #expect(empty.limit == 0)
}

// MARK: - docker stats

@Test func parseStatsParsesJSONLines() {
    let output = """
    {"BlockIO":"124MB / 0B","CPUPerc":"0.88%","Container":"f4d6843fd2ee","ID":"f4d6843fd2ee8bd58e4e2922acca40bffd61be3d47c0b7b3849d75d90f4db729","MemPerc":"76.71%","MemUsage":"392.7MiB / 512MiB","Name":"demo-mcp","NetIO":"20.3kB / 7.62kB","PIDs":"8"}
    {"BlockIO":"1.13GB / 0B","CPUPerc":"5.00%","Container":"978184b9d6dc","ID":"978184b9d6dc75421d17bffeb4dc5c530ec9b0757e36f007c14f156c2216bcf4","MemPerc":"15.03%","MemUsage":"769.4MiB / 5GiB","Name":"demo-api","NetIO":"6.35MB / 3.01MB","PIDs":"8"}
    """
    let stats = ContainerParsing.parseStats(output)
    #expect(stats.count == 2)
    #expect(stats[0].id == "f4d6843fd2ee8bd58e4e2922acca40bffd61be3d47c0b7b3849d75d90f4db729")
    #expect(stats[0].name == "demo-mcp")
    #expect(stats[0].cpuPercent == 0.88)
    #expect(stats[0].memBytes == 411_775_795)
    #expect(stats[0].memLimitBytes == 512 * mib)
    #expect(stats[1].name == "demo-api")
    #expect(stats[1].cpuPercent == 5.0)
    #expect(stats[1].memLimitBytes == 5 * gib)
}

@Test func parseStatsSkipsMessyAndEmptyInput() {
    #expect(ContainerParsing.parseStats("").isEmpty)
    #expect(ContainerParsing.parseStats("\n\n   \n").isEmpty)
    #expect(ContainerParsing.parseStats("not json").isEmpty)
    #expect(ContainerParsing.parseStats("[1,2,3]").isEmpty)
    let mixed = """
    garbage
    {"CPUPerc":"1.50%","ID":"abc","Name":"ok","MemUsage":"1MiB / 2MiB"}

    {"CPUPerc":"oops","ID":"def","Name":"partial"}
    {"Foo":"bar"}
    """
    let stats = ContainerParsing.parseStats(mixed)
    #expect(stats.count == 2)
    #expect(stats[0].id == "abc")
    #expect(stats[0].cpuPercent == 1.5)
    #expect(stats[0].memBytes == mib)
    #expect(stats[1].id == "def")
    #expect(stats[1].cpuPercent == 0)
    #expect(stats[1].memBytes == 0)
    #expect(stats[1].memLimitBytes == 0)
}

// MARK: - docker ps

@Test func parsePSParsesJSONLines() {
    let output = """
    {"ID":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","Names":"demo-mcp","Image":"demo-mcp","Command":"\\"sh -c 'python manage.py run_mcp_server'\\"","State":"running"}
    {"ID":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","Names":"/primary,alias","Image":"redis:alpine","Command":"docker-entrypoint.sh redis-server","State":"paused"}
    """
    let infos = ContainerParsing.parsePS(output)
    #expect(infos.count == 2)
    #expect(infos[0].name == "demo-mcp")
    #expect(infos[0].image == "demo-mcp")
    #expect(infos[0].command == "sh -c 'python manage.py run_mcp_server'")
    #expect(infos[0].isPaused == false)
    #expect(infos[1].name == "primary")
    #expect(infos[1].image == "redis:alpine")
    #expect(infos[1].command == "docker-entrypoint.sh redis-server")
    #expect(infos[1].isPaused == true)
}

@Test func parsePSCreatedAtAbsoluteAndRelative() {
    let output = """
    {"ID":"a","Names":"abs","Image":"img","Command":"run","State":"running","CreatedAt":"2026-12-13 18:22:41 +0000 UTC"}
    {"ID":"b","Names":"rel","Image":"img","Command":"run","State":"running","CreatedAt":"4 days ago"}
    {"ID":"c","Names":"bad","Image":"img","Command":"run","State":"running","CreatedAt":"not a date"}
    """
    let infos = ContainerParsing.parsePS(output)
    #expect(infos.count == 3)
    let expected = Date(timeIntervalSince1970: 1_797_186_161) // 2026-12-13 18:22:41 UTC
    #expect(infos[0].startedAt == expected)
    #expect(infos[1].startedAt != nil)
    #expect(infos[2].startedAt == nil)
}

@Test func parseCreatedAtHonorsNowForRelativeFormats() {
    let now = Date(timeIntervalSince1970: 1_000_000)
    #expect(ContainerParsing.parseCreatedAt("4 days ago", now: now)
        == now.addingTimeInterval(-4 * 86_400))
    #expect(ContainerParsing.parseCreatedAt("2 hours ago", now: now)
        == now.addingTimeInterval(-2 * 3_600))
    #expect(ContainerParsing.parseCreatedAt("1 minute ago", now: now)
        == now.addingTimeInterval(-60))
    #expect(ContainerParsing.parseCreatedAt("30 seconds ago", now: now)
        == now.addingTimeInterval(-30))
    #expect(ContainerParsing.parseCreatedAt("2026-12-13 18:22:41 +0000 UTC", now: now)
        == Date(timeIntervalSince1970: 1_797_186_161))
    #expect(ContainerParsing.parseCreatedAt("", now: now) == nil)
    #expect(ContainerParsing.parseCreatedAt("garbage", now: now) == nil)
}

@Test func containerSampleUptimeFromStartedAt() {
    let now = Date(timeIntervalSince1970: 1_000_000)
    let started = now.addingTimeInterval(-(2 * 86_400 + 4 * 3_600))
    let sample = ContainerSample(id: "c1", name: "demo", image: "img", command: "run",
                                 cpuPercent: 2.5, memBytes: gib, memLimitBytes: 2 * gib,
                                 startedAt: started)
    #expect(sample.startedAt == started)
    #expect(sample.uptime(at: now)! == 2 * 86_400 + 4 * 3_600)
    let noStart = ContainerSample(id: "c2", name: "demo", image: "img", command: "run",
                                  cpuPercent: 0, memBytes: 0, memLimitBytes: 0)
    #expect(noStart.startedAt == nil)
    #expect(noStart.uptime(at: now) == nil)
}

@Test func statsFailureFailsSampleWhenAnyContainerIsRunning() {
    let running = [ContainerInfo(id: "a", name: "a", image: "img", command: "run", state: "running")]
    #expect(ContainerSampler.statsFailureMustFailSample(infos: running))
    let paused = [ContainerInfo(id: "b", name: "b", image: "img", command: "run", state: "paused")]
    #expect(ContainerSampler.statsFailureMustFailSample(infos: paused))
}

@Test func statsFailureToleratedWhenNothingIsRunning() {
    #expect(!ContainerSampler.statsFailureMustFailSample(infos: []))
    let stopped = [ContainerInfo(id: "a", name: "a", image: "img", command: "run", state: "exited")]
    #expect(!ContainerSampler.statsFailureMustFailSample(infos: stopped))
}

@Test func parsePSSkipsMalformedAndEmpty() {
    #expect(ContainerParsing.parsePS("").isEmpty)
    #expect(ContainerParsing.parsePS("nope").isEmpty)
    #expect(ContainerParsing.parsePS("{\"Foo\":1}").isEmpty)
    let infos = ContainerParsing.parsePS("""
    {"ID":"abc","Names":""}
    {"ID":"","Names":"solo"}
    """)
    #expect(infos.count == 2)
    #expect(infos[0].name == "")
    #expect(infos[1].id == "")
    #expect(infos[1].name == "solo")
}

// MARK: - docker top

@Test func parseTopParsesHeaderAndRows() {
    let output = """
    PID                 RSS                 COMMAND             COMMAND
    671478              1380                sh                  sh -c python manage.py wait_for_db && python manage.py run_mcp_server
    674688              402m                python              python -m pytest -q tests/
    """
    let procs = ContainerParsing.parseTop(output)
    #expect(procs.count == 2)
    #expect(procs[0].pid == 671_478)
    #expect(procs[0].rssBytes == 1380 * 1_024)
    #expect(procs[0].command == "sh -c python manage.py wait_for_db && python manage.py run_mcp_server")
    #expect(procs[1].pid == 674_688)
    #expect(procs[1].rssBytes == 402 * mib)
    #expect(procs[1].command == "python -m pytest -q tests/")
}

@Test func parseTopPreservesSpacesInCommand() {
    let output = """
    PID RSS COMMAND COMMAND
    671853 700m MainThread {MainThread} node /app/node_modules/.bin/vite --host 0.0.0.0
    876468 464 sh sh -c cd /app && npx vitest run --testTimeout=60000 src/foo.test.tsx 2>&1 | tail -25
    """
    let procs = ContainerParsing.parseTop(output)
    #expect(procs.count == 2)
    #expect(procs[0].pid == 671_853)
    #expect(procs[0].command == "{MainThread} node /app/node_modules/.bin/vite --host 0.0.0.0")
    #expect(procs[1].pid == 876_468)
    #expect(procs[1].command == "sh -c cd /app && npx vitest run --testTimeout=60000 src/foo.test.tsx 2>&1 | tail -25")
}

@Test func parseTopHandlesEmptyErrorAndPartialLines() {
    #expect(ContainerParsing.parseTop("").isEmpty)
    #expect(ContainerParsing.parseTop("Error: no such container: nope\n").isEmpty)
    #expect(ContainerParsing.parseTop("PID RSS COMMAND COMMAND\n").isEmpty)
    let partial = """
    PID RSS COMMAND COMMAND
    123
    999 10m onlycomm
    bad 12m comm args here
    42 1.2g comm comm -flag value
    """
    let procs = ContainerParsing.parseTop(partial)
    #expect(procs.count == 2)
    #expect(procs[0].pid == 999)
    #expect(procs[0].command == "onlycomm")
    #expect(procs[1].pid == 42)
    #expect(procs[1].rssBytes == UInt64((1.2 * Double(gib)).rounded()))
    #expect(procs[1].command == "comm -flag value")
}

// MARK: - join and models

@Test func joinMatchesByIDThenNameAndSortsByCPU() {
    let stats = [
        ContainerStat(id: "id-low", name: "low", cpuPercent: 1, memBytes: 10, memLimitBytes: 20),
        ContainerStat(id: "id-high", name: "high", cpuPercent: 50, memBytes: 30, memLimitBytes: 40),
        ContainerStat(id: "missing", name: "by-name", cpuPercent: 5, memBytes: 0, memLimitBytes: 0)
    ]
    let infos = [
        ContainerInfo(id: "id-high", name: "high-actual", image: "img-high", command: "cmd high"),
        ContainerInfo(id: "other-id", name: "by-name", image: "img-name", command: "cmd name", isPaused: true),
        ContainerInfo(id: "id-low", name: "low", image: "img-low", command: "")
    ]
    let joined = ContainerParsing.join(stats: stats, infos: infos)
    #expect(joined.map(\.name) == ["high", "by-name", "low"])
    #expect(joined[0].image == "img-high")
    #expect(joined[0].command == "cmd high")
    #expect(joined[0].cpuPercent == 50)
    #expect(joined[1].image == "img-name")
    #expect(joined[1].isPaused == true)
    #expect(joined[2].command == "")
    #expect(joined[2].processes.isEmpty)
}

@Test func joinHandlesEmptyInputs() {
    #expect(ContainerParsing.join(stats: [], infos: []).isEmpty)
    let stats = [ContainerStat(id: "only", name: "", cpuPercent: 0, memBytes: 0, memLimitBytes: 0)]
    let joined = ContainerParsing.join(stats: stats, infos: [])
    #expect(joined.count == 1)
    #expect(joined[0].name == "only")
}

@Test func containerSampleMemGBConversions() {
    let sample = ContainerSample(id: "c1", name: "demo", image: "img", command: "run",
                                 cpuPercent: 2.5, memBytes: gib, memLimitBytes: 2 * gib)
    #expect(sample.memGB == 1.0)
    #expect(sample.memLimitGB == 2.0)
    #expect(sample.processes.isEmpty)
    #expect(sample.isPaused == false)
}

@Test func containerProcessIdentity() {
    let p = ContainerProcess(pid: 674_688, rssBytes: 402 * mib,
                             command: "python -m pytest -q tests/")
    #expect(p.id == 674_688)
    #expect(p.command == "python -m pytest -q tests/")
}

// MARK: - command builder

@Test func containerActionCommandBuilder() {
    #expect(ContainerActions.commandArguments(for: .kill, id: "abc123") == ["kill", "abc123"])
    #expect(ContainerActions.commandArguments(for: .pause, id: "abc123") == ["pause", "abc123"])
    #expect(ContainerActions.commandArguments(for: .unpause, id: "abc123") == ["unpause", "abc123"])
    #expect(ContainerAction.kill.rawValue == "kill")
    #expect(ContainerAction.pause.rawValue == "pause")
    #expect(ContainerAction.unpause.rawValue == "unpause")
}
