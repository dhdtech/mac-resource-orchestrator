import Testing
import Foundation
@testable import OrchestratorCore

private func payload(argc: Int32, execPath: String, padding: Int = 2, args: [String]) -> Data {
    var data = Data()
    var count = argc
    withUnsafeBytes(of: &count) { data.append(contentsOf: $0) }
    data.append(contentsOf: execPath.utf8)
    data.append(0)
    data.append(contentsOf: [UInt8](repeating: 0, count: padding))
    for arg in args {
        data.append(contentsOf: arg.utf8)
        data.append(0)
    }
    return data
}

@Test func parsesValidPayloadWithMultipleArgs() {
    let data = payload(argc: 3, execPath: "/usr/bin/env",
                       args: ["python3", "-m", "http.server"])
    #expect(ProcArgsParser.parse(data) == ["python3", "-m", "http.server"])
}

@Test func parsesTruncatedPayloadWithoutTrapping() {
    var data = payload(argc: 3, execPath: "/bin/zsh",
                       args: ["zsh", "-c", "echo hi"])
    // Drop the tail of the last argument so it is unterminated.
    data.removeLast(4)
    #expect(ProcArgsParser.parse(data) == ["zsh", "-c"])
}

@Test func parsesZeroArgcAsEmpty() {
    let data = payload(argc: 0, execPath: "/bin/ls", args: [])
    #expect(ProcArgsParser.parse(data).isEmpty)
}

@Test func parsesShortOrMalformedDataSafely() {
    #expect(ProcArgsParser.parse(Data()).isEmpty)
    #expect(ProcArgsParser.parse(Data([0x01, 0x02])).isEmpty)
    // argc larger than the data available.
    let data = payload(argc: 10, execPath: "/bin/sh", args: ["sh"])
    #expect(ProcArgsParser.parse(data) == ["sh"])
    // Negative argc must not trap or loop.
    let negative = payload(argc: -5, execPath: "/bin/sh", args: ["sh"])
    #expect(ProcArgsParser.parse(negative).isEmpty)
}

@Test func processSampleDefaultsPathAndCommandLine() {
    let s = ProcessSample(pid: 10, ppid: 1, name: "x", cpuPercent: 0,
                          rssBytes: 0, uid: 501, isFrozen: false)
    #expect(s.path == "")
    #expect(s.commandLine == "")
}
