import Foundation
import Darwin

public enum ContainerAction: String, Equatable, Sendable {
    case kill
    case pause
    case unpause
}

public enum ContainerActions {
    /// Pure command builder: returns the docker arguments for an action against a container id.
    public static func commandArguments(for action: ContainerAction, id: String) -> [String] {
        [action.rawValue, id]
    }

    public static func kill(_ id: String) async {
        await run(action: .kill, id: id)
    }

    public static func pause(_ id: String) async {
        await run(action: .pause, id: id)
    }

    public static func unpause(_ id: String) async {
        await run(action: .unpause, id: id)
    }

    private static func run(action: ContainerAction, id: String) async {
        let args = commandArguments(for: action, id: id)
        await Task.detached(priority: .utility) {
            _ = DockerProcess.run(args, timeout: 5)
        }.value
    }
}

/// Runs the docker CLI through `/usr/bin/env docker` so PATH lookup works and a
/// missing binary or stopped daemon simply yields a non-zero result.
enum DockerProcess {
    private final class DataBox: @unchecked Sendable {
        var data = Data()
    }

    static func run(_ arguments: [String], timeout: TimeInterval) -> (output: String, status: Int32)? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["docker"] + arguments
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        process.standardInput = FileHandle.nullDevice

        let semaphore = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in semaphore.signal() }

        do {
            try process.run()
        } catch {
            return nil
        }

        let box = DataBox()
        let readGroup = DispatchGroup()
        readGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            box.data = outPipe.fileHandleForReading.readDataToEndOfFile()
            _ = errPipe.fileHandleForReading.readDataToEndOfFile()
            readGroup.leave()
        }

        if semaphore.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            if semaphore.wait(timeout: .now() + 0.5) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                _ = semaphore.wait(timeout: .now() + 0.5)
            }
            readGroup.wait()
            return nil
        }
        readGroup.wait()
        let output = String(data: box.data, encoding: .utf8) ?? ""
        return (output, process.terminationStatus)
    }
}

public final class ContainerSampler: @unchecked Sendable {
    public static let defaultTopLimit = 8
    private let topLimit: Int

    public init(topLimit: Int = ContainerSampler.defaultTopLimit) {
        self.topLimit = max(0, topLimit)
    }

    /// Returns the current containers, or `[]` when docker is missing/unavailable or no
    /// containers are running.
    public func sample() async -> [ContainerSample] {
        await sampleResult() ?? []
    }

    /// Like `sample()`, but `nil` distinguishes a failed sample (docker missing, daemon
    /// stopped, timeout) from a successful sample with zero containers (`[]`).
    public func sampleResult() async -> [ContainerSample]? {
        await Task.detached(priority: .utility) { [self] in
            self.sampleBlocking()
        }.value
    }

    private func sampleBlocking() -> [ContainerSample]? {
        guard let statsRun = DockerProcess.run(
            ["stats", "--no-stream", "--no-trunc", "--format", "{{json .}}"], timeout: 3),
            statsRun.status == 0 else { return nil }
        guard let psRun = DockerProcess.run(
            ["ps", "--no-trunc", "--format", "{{json .}}"], timeout: 3),
            psRun.status == 0 else { return nil }

        let stats = ContainerParsing.parseStats(statsRun.output)
        let infos = ContainerParsing.parsePS(psRun.output)
        let merged = ContainerParsing.join(stats: stats, infos: infos)
        guard !merged.isEmpty else { return [] }

        var result: [ContainerSample] = []
        for (index, base) in merged.enumerated() {
            var processes: [ContainerProcess] = []
            if index < topLimit {
                if let topRun = DockerProcess.run(
                    ["top", base.id, "-eo", "pid,rss,comm,args"], timeout: 2),
                    topRun.status == 0 {
                    processes = ContainerParsing.parseTop(topRun.output)
                }
            }
            result.append(ContainerSample(id: base.id,
                                          name: base.name,
                                          image: base.image,
                                          command: base.command,
                                          cpuPercent: base.cpuPercent,
                                          memBytes: base.memBytes,
                                          memLimitBytes: base.memLimitBytes,
                                          processes: processes,
                                          isPaused: base.isPaused,
                                          startedAt: base.startedAt))
        }
        return result
    }
}
