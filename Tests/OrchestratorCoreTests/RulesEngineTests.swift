import Testing
import Foundation
@testable import OrchestratorCore

private func sample(_ pid: Int32, _ ppid: Int32 = 1, cpu: Double,
                    rssGB: Double = 0, name: String = "claude") -> ProcessSample {
    ProcessSample(pid: pid, ppid: ppid, name: name, cpuPercent: cpu,
                  rssBytes: UInt64(rssGB * 1_073_741_824), uid: 501, isFrozen: false)
}

private func rule(_ title: String, target: RuleTarget, threshold: Double, duration: Int,
                  action: RuleAction = .freeze, enabled: Bool = true) -> Rule {
    Rule(id: UUID(), title: title, target: target, metric: .cpu, threshold: threshold,
         durationSeconds: duration, action: action, enabled: enabled, iconName: "claude")
}

@Test func doesNotFireBeforeDurationThenFires() {
    let engine = RulesEngine()
    let groups = Grouping.groups(from: [sample(10, cpu: 60)])
    let r = rule("pause", target: .group("claude"), threshold: 50, duration: 180)
    #expect(engine.evaluate(rules: [r], groups: groups, now: 0).isEmpty)
    #expect(engine.evaluate(rules: [r], groups: groups, now: 100).isEmpty)
    let decisions = engine.evaluate(rules: [r], groups: groups, now: 180)
    #expect(decisions.count == 1)
    #expect(decisions[0].pids == [10])
    #expect(decisions[0].action == .freeze)
    #expect(decisions[0].ruleID == r.id)
    #expect(decisions[0].groupName == "claude")
}

@Test func dipResetsSustainedTimer() {
    let engine = RulesEngine()
    let hot = Grouping.groups(from: [sample(10, cpu: 60)])
    let cool = Grouping.groups(from: [sample(10, cpu: 10)])
    let r = rule("pause", target: .group("claude"), threshold: 50, duration: 10)
    _ = engine.evaluate(rules: [r], groups: hot, now: 0)
    _ = engine.evaluate(rules: [r], groups: cool, now: 5)
    _ = engine.evaluate(rules: [r], groups: hot, now: 8)
    #expect(engine.evaluate(rules: [r], groups: hot, now: 17).isEmpty)
    #expect(engine.evaluate(rules: [r], groups: hot, now: 18).count == 1)
}

@Test func firstMatchWinsAcrossOrderedRules() {
    let engine = RulesEngine()
    let groups = Grouping.groups(from: [
        sample(10, cpu: 90),
        sample(11, ppid: 10, cpu: 5),
        sample(20, cpu: 90, name: "node")
    ])
    let first = rule("freeze claude", target: .group("claude"), threshold: 50, duration: 1, action: .freeze)
    let second = rule("kill any", target: .any, threshold: 50, duration: 1, action: .kill)
    _ = engine.evaluate(rules: [first, second], groups: groups, now: 0)
    let decisions = engine.evaluate(rules: [first, second], groups: groups, now: 5)
    #expect(decisions.map(\.ruleID) == [first.id, second.id])
    #expect(Set(decisions[0].pids) == [10, 11])
    #expect(decisions[1].pids == [20])
    #expect(decisions[0].action == .freeze)
    #expect(decisions[1].action == .kill)
}

@Test func disabledRuleIgnored() {
    let engine = RulesEngine()
    let groups = Grouping.groups(from: [sample(10, cpu: 99)])
    let r = rule("off", target: .any, threshold: 10, duration: 1, enabled: false)
    _ = engine.evaluate(rules: [r], groups: groups, now: 0)
    #expect(engine.evaluate(rules: [r], groups: groups, now: 10).isEmpty)
}

@Test func memoryMetricUsesGroupTotalGB() {
    let engine = RulesEngine()
    let groups = Grouping.groups(from: [
        sample(10, cpu: 1, rssGB: 3),
        sample(11, ppid: 10, cpu: 1, rssGB: 2)
    ])
    var r = rule("mem", target: .group("claude"), threshold: 4, duration: 1)
    r.metric = .memoryGB
    _ = engine.evaluate(rules: [r], groups: groups, now: 0)
    #expect(engine.evaluate(rules: [r], groups: groups, now: 5).count == 1)
}

@Test func progressReportsElapsedAndOverState() {
    let engine = RulesEngine()
    let groups = Grouping.groups(from: [sample(10, cpu: 60)])
    let cool = Grouping.groups(from: [sample(10, cpu: 10)])
    let r = rule("pause", target: .group("claude"), threshold: 50, duration: 100)
    _ = engine.evaluate(rules: [r], groups: groups, now: 10)
    let mid = engine.progress(ruleID: r.id, groupID: 10, now: 40)
    #expect(mid.over)
    #expect(mid.elapsed == 30)
    _ = engine.evaluate(rules: [r], groups: cool, now: 50)
    let after = engine.progress(ruleID: r.id, groupID: 10, now: 55)
    #expect(!after.over)
    #expect(after.elapsed == 0)
}

@Test func targetCodableUsesTaggedObjectShape() throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]

    let groupData = try encoder.encode(RuleTarget.group("Claude"))
    #expect(String(data: groupData, encoding: .utf8) == #"{"group":"Claude"}"#)

    let anyData = try encoder.encode(RuleTarget.any)
    #expect(String(data: anyData, encoding: .utf8) == #"{"any":{}}"#)

    let decoder = JSONDecoder()
    #expect(try decoder.decode(RuleTarget.self, from: groupData) == .group("Claude"))
    #expect(try decoder.decode(RuleTarget.self, from: anyData) == .any)
}

@Test func ruleRoundTripsThroughJSON() throws {
    let original = Rule(id: UUID(), title: "freeze", target: .group("Claude"), metric: .memoryGB,
                        threshold: 4.5, durationSeconds: 30, action: .freeze, enabled: true,
                        iconName: "claude")
    let data = try JSONEncoder().encode(original)
    let decoded = try JSONDecoder().decode(Rule.self, from: data)
    #expect(decoded == original)
}
